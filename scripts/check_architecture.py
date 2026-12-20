#!/usr/bin/env python3
"""校验五层单向依赖、子进程超时、检查半径闭合分区、单一物理目录 Schema 与 ADR 基线。"""
from __future__ import annotations

import argparse
import ast
import json
import math
import os
from pathlib import Path, PurePosixPath
import re
import subprocess
import sys
from typing import Any

AXES = ("layers", "subprocess", "radius", "schema", "adr")
STATIC_UNCHECKED_ALLOWLIST = frozenset({".editorconfig", ".gitattributes", ".gitignore", "CHANGELOG.md", "LICENSE"})
REQUIRED_ADR_COUNT = 5
SCHEMA_VERSION = 2
CONSTRAINT_KINDS = (
    "ball_socket", "hinge", "prismatic", "cylindrical", "spring", "torsion_spring", "universal",
    "rope", "rod", "plane", "weld", "rigid", "no_collision",
)
CLASS_NAME_RE = re.compile(r"^\s*class_name\s+([A-Za-z_][A-Za-z0-9_]*)\b", re.MULTILINE)
RES_PATH_RE = re.compile(r"res://([A-Za-z0-9_./-]+)")
IDENT_RE = re.compile(r"\b([A-Z][A-Za-z0-9_]*)\b")


def repo_root(explicit: str | None = None) -> Path:
    if explicit:
        return Path(explicit).resolve()
    override = os.environ.get("SLIDE_DUEL_REPO_ROOT")
    return Path(override).resolve() if override else Path(__file__).resolve().parents[1]


def classify_gd_layer(rel_game_path: str) -> int | None:
    p = PurePosixPath(rel_game_path)
    if not p.parts:
        return None
    top = p.parts[0]
    if top in {"addons", "tests", "reports", ".godot", "assets", "web"}:
        return None
    if top == "shared":
        return 0
    if top == "entities":
        return 1
    if top == "systems" and len(p.parts) >= 2:
        sub = p.parts[1]
        if sub == "physics":
            return 1
        if sub in {"duel", "ai"}:
            return 2
        if sub in {"presentation", "audio", "input"}:
            return 3
    if top == "levels":
        return 3
    if top in {"scenes", "playtests", "tools"}:
        return 4
    return None


def strip_gd_comments(source: str) -> str:
    lines: list[str] = []
    for raw_line in source.splitlines():
        in_str: str | None = None
        escaped = False
        out: list[str] = []
        for ch in raw_line:
            if escaped:
                out.append(ch)
                escaped = False
                continue
            if ch == "\\" and in_str is not None:
                out.append(ch)
                escaped = True
                continue
            if ch in {'"', "'"}:
                if in_str is None:
                    in_str = ch
                elif in_str == ch:
                    in_str = None
                out.append(ch)
                continue
            if ch == "#" and in_str is None:
                break
            out.append(ch)
        lines.append("".join(out))
    return "\n".join(lines)


def _game_files(game_dir: Path, suffixes: set[str]) -> list[Path]:
    result: list[Path] = []
    for base, dirs, files in os.walk(game_dir):
        dirs[:] = [d for d in dirs if d not in {".godot", "addons", "reports"}]
        for name in files:
            path = Path(base) / name
            if path.suffix in suffixes:
                result.append(path)
    return sorted(result)


def _inline_sources(path: Path) -> list[tuple[int, str]]:
    result: list[tuple[int, str]] = []
    in_gdscript = False
    for lineno, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if line.startswith("[sub_resource"):
            in_gdscript = 'type="GDScript"' in line
            continue
        if line.startswith("[") and not line.startswith("[sub_resource"):
            in_gdscript = False
        if in_gdscript and "source_code" in line and "=" in line:
            raw = line.split("=", 1)[1].strip()
            try:
                source = json.loads(raw)
            except json.JSONDecodeError:
                source = raw.strip('"')
            if isinstance(source, str):
                result.append((lineno, source))
    return result


def _check_layer_source(violations: list[str], rel_repo: str, rel_game: str, layer: int, source: str, line_offset: int = 0, class_to_layer: dict[str, tuple[int, str]] | None = None) -> None:
    cleaned = strip_gd_comments(source)
    class_to_layer = class_to_layer or {}
    for lineno, line in enumerate(cleaned.splitlines(), line_offset + 1):
        declaration = re.sub(r"\bclass_name\s+[A-Za-z_][A-Za-z0-9_]*\b", "", line)
        for match in RES_PATH_RE.finditer(declaration):
            target = match.group(1)
            target_layer = classify_gd_layer(target)
            if target_layer is not None and target_layer > layer:
                violations.append(f"{rel_repo}:{lineno}: Layer {layer} 反向引用 Layer {target_layer} 路径 res://{target}")
            if target_layer is None and target.startswith(("systems/", "shared/", "entities/", "levels/", "scenes/", "playtests/", "tools/")) and Path(target).suffix in {".gd", ".tscn", ".tres"}:
                violations.append(f"{rel_repo}:{lineno}: 引用了未分类资源 res://{target}")
        for match in IDENT_RE.finditer(declaration):
            ident = match.group(1)
            if ident not in class_to_layer:
                continue
            target_layer, target_repo = class_to_layer[ident]
            if target_repo == rel_repo:
                continue
            if target_layer > layer:
                violations.append(f"{rel_repo}:{lineno}: Layer {layer} 反向引用 Layer {target_layer} 类 {ident} ({target_repo})")
            elif layer == 2 and rel_game.startswith("systems/ai/") and target_repo.startswith("game/systems/duel/") and ident == "DuelMatch":
                violations.append(f"{rel_repo}:{lineno}: systems/ai 不得反向依赖 DuelMatch ({target_repo})")


def check_layers(root: Path) -> list[str]:
    violations: list[str] = []
    game_dir = root / "game"
    if not game_dir.is_dir():
        return ["缺少 game/ 目录"]
    class_to_layer: dict[str, tuple[int, str]] = {}
    gd_files: list[tuple[Path, str, int, str]] = []
    for gd_path in _game_files(game_dir, {".gd"}):
        rel_game = gd_path.relative_to(game_dir).as_posix()
        if rel_game.startswith(("tests/", "assets/", "web/")):
            continue
        layer = classify_gd_layer(rel_game)
        rel_repo = gd_path.relative_to(root).as_posix()
        text = gd_path.read_text(encoding="utf-8")
        if layer is None:
            violations.append(f"{rel_repo}: 未分类到五层架构，请登记 classify_gd_layer 或 ADR")
            continue
        cleaned = strip_gd_comments(text)
        match = CLASS_NAME_RE.search(cleaned)
        if match:
            class_to_layer[match.group(1)] = (layer, rel_repo)
        gd_files.append((gd_path, rel_repo, layer, cleaned))
    for path in _game_files(game_dir, {".tscn", ".tres"}):
        rel_game = path.relative_to(game_dir).as_posix()
        if rel_game.startswith(("tests/", "assets/", "web/")):
            continue
        layer = classify_gd_layer(rel_game)
        rel_repo = path.relative_to(root).as_posix()
        if layer is None:
            violations.append(f"{rel_repo}: 未分类到五层架构，请登记 classify_gd_layer 或 ADR")
            continue
        text = path.read_text(encoding="utf-8")
        for lineno, line in enumerate(text.splitlines(), 1):
            if not line.lstrip().startswith("[ext_resource"):
                continue
            _check_layer_source(violations, rel_repo, rel_game, layer, line, lineno - 1, class_to_layer)
        for lineno, source in _inline_sources(path):
            _check_layer_source(violations, rel_repo, rel_game, layer, source, lineno - 1, class_to_layer)
    for path, rel_repo, layer, cleaned in gd_files:
        _check_layer_source(violations, rel_repo, path.relative_to(game_dir).as_posix(), layer, cleaned, 0, class_to_layer)
        if rel_repo == "game/systems/physics/duel_race.gd" and re.search(r"^\s*func\s+mount_model\b", cleaned, re.MULTILINE):
            violations.append(f"{rel_repo}: 无头物理系统 DuelRace 不得承载视觉挂载方法 mount_model")
        if layer == 0 and re.search(r"^\s*const\s+(TIMBRES|CUES|SFX)\b", cleaned, re.MULTILINE):
            violations.append(f"{rel_repo}: Layer 0 (game/shared/) 不得内嵌对局专属音色或音效表")
    levels_dir = game_dir / "levels"
    if levels_dir.is_dir():
        for sub in sorted(p for p in levels_dir.iterdir() if p.is_dir()):
            if any(sub.glob("*.gd")) and not any(sub.glob("*.tscn")):
                violations.append(f"{sub.relative_to(root).as_posix()}: 关卡目录包含脚本但缺少同名关卡 .tscn 场景")
    return sorted(dict.fromkeys(violations))


def _positive_timeout(node: ast.Call) -> bool:
    kw = next((item for item in node.keywords if item.arg == "timeout"), None)
    if kw is None or isinstance(kw.value, ast.Constant) and kw.value.value is None:
        return False
    if isinstance(kw.value, ast.Constant) and isinstance(kw.value.value, (int, float)) and not isinstance(kw.value.value, bool):
        return math.isfinite(float(kw.value.value)) and kw.value.value > 0
    return True


def check_subprocess(root: Path) -> list[str]:
    violations: list[str] = []
    subprocess_attrs = {"run", "call", "check_call", "check_output", "Popen"}
    os_attrs = {"system", "popen"}
    for base in (root / "scripts", root / "just", root / ".agents/skills"):
        if not base.is_dir():
            continue
        for py_path in sorted(base.rglob("*.py")):
            rel = py_path.relative_to(root).as_posix()
            if rel.startswith("scripts/tests/"):
                continue
            tree = ast.parse(py_path.read_text(encoding="utf-8"), filename=rel)
            subprocess_names: set[str] = {"subprocess"}
            os_names: set[str] = {"os"}
            imported_calls: dict[str, str] = {}
            for node in ast.walk(tree):
                if isinstance(node, ast.Import):
                    for alias in node.names:
                        if alias.name == "subprocess": subprocess_names.add(alias.asname or "subprocess")
                        if alias.name == "os": os_names.add(alias.asname or "os")
                elif isinstance(node, ast.ImportFrom):
                    if node.module == "subprocess":
                        for alias in node.names:
                            if alias.name in subprocess_attrs: imported_calls[alias.asname or alias.name] = f"subprocess.{alias.name}"
                    if node.module == "os":
                        for alias in node.names:
                            if alias.name == "system" or alias.name == "popen" or alias.name.startswith("spawn"):
                                imported_calls[alias.asname or alias.name] = f"os.{alias.name}"
            source_lines = py_path.read_text(encoding="utf-8").splitlines()
            for node in ast.walk(tree):
                if not isinstance(node, ast.Call): continue
                name = None
                if isinstance(node.func, ast.Name): name = imported_calls.get(node.func.id)
                elif isinstance(node.func, ast.Attribute) and isinstance(node.func.value, ast.Name):
                    if node.func.value.id in subprocess_names and node.func.attr in subprocess_attrs: name = f"subprocess.{node.func.attr}"
                    elif node.func.value.id in os_names and (node.func.attr in os_attrs or node.func.attr.startswith("spawn")): name = f"os.{node.func.attr}"
                if name is None: continue
                line = source_lines[node.lineno - 1] if node.lineno <= len(source_lines) else ""
                allowed = "# arch: allow-background-popen" in line or "# arch: allow-background-popen" in "\n".join(source_lines[max(0, node.lineno - 4):node.lineno])
                if name == "subprocess.Popen":
                    if not allowed: violations.append(f"{rel}:{node.lineno}: subprocess.Popen() 必须显式标注 # arch: allow-background-popen")
                elif name.startswith("subprocess."):
                    if not _positive_timeout(node): violations.append(f"{rel}:{node.lineno}: {name}() 缺少显式正 timeout（或未走 scripts/_lib/proc.py）")
                else:
                    violations.append(f"{rel}:{node.lineno}: {name}() 禁止使用，请改用受控进程入口")
    return sorted(violations)


def _glob_pathspec(pattern: str) -> str:
    flags = "top,glob,exclude" if pattern.startswith("!") else "top,glob"
    clean = pattern.removeprefix("!")
    if clean.endswith("/"): clean += "**"
    return f":({flags}){clean}"


def check_radius(root: Path) -> list[str]:
    violations: list[str] = []
    cfg_path = root / "check-radius.json"
    if not cfg_path.is_file(): return ["缺少 check-radius.json"]
    rules = json.loads(cfg_path.read_text(encoding="utf-8"))
    if not isinstance(rules, list) or not rules: return ["check-radius.json 顶层必须是非空规则数组"]
    tracked = {os.fsdecode(p) for p in subprocess.check_output(["git", "--no-optional-locks", "ls-files", "-z"], cwd=root, timeout=15).split(b"\0") if p}
    matched: set[str] = set()
    for idx, rule in enumerate(rules, 1):
        checks, files = rule.get("checks", []), rule.get("files", [])
        if checks != sorted(checks): violations.append(f"check-radius.json#rule{idx}: checks 未按字典序升序排列")
        if files != sorted(files): violations.append(f"check-radius.json#rule{idx} ({checks}): files 未按字典序升序排列")
        if files:
            out = subprocess.check_output(["git", "--no-optional-locks", "ls-files", "-z", "--", *(_glob_pathspec(p) for p in files)], cwd=root, timeout=15)
            matched.update(os.fsdecode(p) for p in out.split(b"\0") if p)
    for path in sorted(tracked - matched):
        if path in STATIC_UNCHECKED_ALLOWLIST or path.endswith("/.gitkeep"): continue
        violations.append(f"check-radius.json: 受跟踪文件未命中任何检查规则且不在静态豁免白名单内 -> {path}")
    return violations


def check_schema(root: Path) -> list[str]:
    violations: list[str] = []
    schema_path = root / "game/entities/items/physics_catalog.schema.json"
    catalog_path = root / "game/entities/items/physics_catalog.json"
    try:
        schema = json.loads(schema_path.read_text(encoding="utf-8"))
        catalog = json.loads(catalog_path.read_text(encoding="utf-8"))
    except FileNotFoundError as error:
        return [f"缺少物理目录文件：{error.filename}"]
    if schema.get("schema_version") != SCHEMA_VERSION:
        violations.append(f"physics_catalog.schema.json: schema_version 必须是 {SCHEMA_VERSION}")
    supported_versions = schema.get("supported_schema_versions", [])
    if not isinstance(supported_versions, list) or 1 not in supported_versions or 2 not in supported_versions:
        violations.append("physics_catalog.schema.json: supported_schema_versions 必须包含 1 和 2")
    if isinstance(catalog, dict) and catalog.get("schema_version") not in {1, 2}:
        violations.append("physics_catalog.json: schema_version 必须为 1 或 2")
    if schema.get("constraint_kinds") != list(CONSTRAINT_KINDS):
        violations.append("physics_catalog.schema.json: constraint_kinds 必须精确包含 13 种机械约束")
    kind_fields = schema.get("constraint_kind_fields")
    if not isinstance(kind_fields, dict) or set(kind_fields) != set(CONSTRAINT_KINDS):
        violations.append("physics_catalog.schema.json: constraint_kind_fields 必须覆盖全部 13 种约束")
    for gd_path in _game_files(root / "game", {".gd"}):
        rel = gd_path.relative_to(root).as_posix()
        if rel == "game/systems/physics/duel_joint_bridge.gd":
            continue
        text = strip_gd_comments(gd_path.read_text(encoding="utf-8"))
        if re.search(r"\b(?:PinJoint3D|HingeJoint3D|SliderJoint3D|ConeTwistJoint3D|Generic6DOFJoint3D)\.new\s*\(", text):
            violations.append(f"{rel}: Joint3D 只能在 duel_joint_bridge.gd 中实例化")
    for item_id, item_entry in (catalog.get("items", {}) if isinstance(catalog, dict) else {}).items():
        if not isinstance(item_entry, dict):
            continue
        for constraint in item_entry.get("constraints", []):
            if not isinstance(constraint, dict):
                violations.append(f"items.{item_id}.constraints: 每项必须是对象")
                continue
            if constraint.get("kind") not in CONSTRAINT_KINDS:
                violations.append(f"items.{item_id}.constraints.kind: 不是 13 种约束之一")
    for key in ("track_fields", "material_fields", "part_fields", "membrane_fields"):
        if not isinstance(schema.get(key), list) or not schema[key]:
            violations.append(f"physics_catalog.schema.json: {key} 必须是非空字段列表")
    required = schema.get("required_track_surfaces")
    tracks = catalog.get("track_surfaces") if isinstance(catalog, dict) else None
    if not isinstance(required, list) or not required: violations.append("physics_catalog.schema.json: required_track_surfaces 必须是非空列表")
    elif not isinstance(tracks, dict) or set(required) != set(tracks): violations.append("physics_catalog.schema.json: required_track_surfaces 必须与 catalog.track_surfaces 键集合一致")
    try:
        if str(root) not in sys.path:
            sys.path.insert(0, str(root))
        from scripts.physics_solidify import validate_catalog
        violations.extend(f"physics_catalog.json: {item}" for item in validate_catalog(catalog))
    except (ImportError, OSError, json.JSONDecodeError) as error:
        violations.append(f"physics_catalog.json: 无法调用目录校验器：{error}")
    solidify_path = root / "scripts/physics_solidify.py"
    if solidify_path.is_file():
        tree = ast.parse(solidify_path.read_text(encoding="utf-8"), filename=str(solidify_path))
        if not any(isinstance(n, ast.Constant) and n.value == "game/entities/items/physics_catalog.schema.json" for n in ast.walk(tree)):
            violations.append("scripts/physics_solidify.py: 未真实引用 physics_catalog.schema.json")
    return sorted(dict.fromkeys(violations))


def check_adr(root: Path) -> list[str]:
    violations: list[str] = []
    adr_dir = root / "docs/adr"
    adrs = sorted(p for p in adr_dir.glob("*.md")) if adr_dir.is_dir() else []
    if len(adrs) < REQUIRED_ADR_COUNT: violations.append(f"docs/adr/: 当前仅有 {len(adrs)} 篇 ADR，要求至少 {REQUIRED_ADR_COUNT} 篇基础架构决策")
    index_text = (root / "docs/index.md").read_text(encoding="utf-8") if (root / "docs/index.md").is_file() else ""
    for adr in adrs:
        if f"adr/{adr.name}" not in index_text: violations.append(f"docs/index.md: 未索引架构决策文档 adr/{adr.name}")
    return violations


def evaluate(root: Path, selected_axes: tuple[str, ...] = AXES) -> dict[str, Any]:
    handlers = {"layers": check_layers, "subprocess": check_subprocess, "radius": check_radius, "schema": check_schema, "adr": check_adr}
    by_axis = {axis: handlers[axis](root) for axis in selected_axes}
    return {"axes": list(selected_axes), "total_violations": sum(map(len, by_axis.values())), "counts": {axis: len(items) for axis, items in by_axis.items()}, "violations": by_axis}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--report", action="store_true", help="输出违规统计与明细并以 0 退出。")
    mode.add_argument("--strict", action="store_true", help="存在任何所选维度的违规时以 1 退出（默认模式）。")
    parser.add_argument("--only", default="", help="以逗号分隔要检查的维度子集（layers,subprocess,radius,schema,adr）。")
    parser.add_argument("--json-out", default="", help="可选：将完整 JSON 报告写入指定路径。")
    parser.add_argument("--root", default="", help="可选：覆盖要检查的仓库根目录。")
    args = parser.parse_args(argv)
    try:
        selected = AXES
        if args.only.strip():
            parts = tuple(p.strip() for p in args.only.split(",") if p.strip())
            unknown = [p for p in parts if p not in AXES]
            if unknown:
                print(f"未知的检查维度：{', '.join(unknown)}", file=sys.stderr)
                return 2
            selected = parts
        root = repo_root(args.root or None)
        report = evaluate(root, selected)
        if args.json_out:
            out_path = Path(args.json_out)
            out_path.parent.mkdir(parents=True, exist_ok=True)
            out_path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        summary = ", ".join(f"{k}={v}" for k, v in report["counts"].items())
        print(f"架构门禁统计：total={report['total_violations']} ({summary})")
        for axis in selected:
            for item in report["violations"][axis]: print(f"  [{axis}] {item}")
        return 0 if args.report else (1 if report["total_violations"] else 0)
    except (json.JSONDecodeError, OSError, subprocess.SubprocessError) as error:
        print(f"架构门禁执行失败：{error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
