#!/usr/bin/env python3
"""校验五层单向依赖、子进程超时、检查半径闭合分区、单一物理目录 Schema 与 ADR 基线。"""

from __future__ import annotations

import argparse
import ast
import json
import os
from pathlib import Path, PurePosixPath
import re
import subprocess
import sys
from typing import Any


AXES = ("layers", "subprocess", "radius", "schema", "adr")

STATIC_UNCHECKED_ALLOWLIST = frozenset(
    {
        ".editorconfig",
        ".gitattributes",
        ".gitignore",
        "CHANGELOG.md",
        "LICENSE",
    }
)

REQUIRED_ADR_COUNT = 4

CLASS_NAME_RE = re.compile(r"^\s*class_name\s+([A-Za-z_][A-Za-z0-9_]*)\b", re.MULTILINE)
RES_PATH_RE = re.compile(r"res://([A-Za-z0-9_./-]+)")
IDENT_RE = re.compile(r"\b([A-Z][A-Za-z0-9_]*)\b")


def repo_root(explicit: str | None = None) -> Path:
    if explicit:
        return Path(explicit).resolve()
    override = os.environ.get("SLIDE_DUEL_REPO_ROOT")
    if override:
        return Path(override).resolve()
    return Path(__file__).resolve().parents[1]


def classify_gd_layer(rel_game_path: str) -> int | None:
    p = PurePosixPath(rel_game_path)
    if not p.parts:
        return None
    top = p.parts[0]
    if top in {"addons", "tests", "reports", ".godot"}:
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


def check_layers(root: Path) -> list[str]:
    violations: list[str] = []
    game_dir = root / "game"
    if not game_dir.is_dir():
        return ["缺少 game/ 目录"]

    class_to_layer: dict[str, tuple[int, str]] = {}
    gd_files: list[tuple[Path, str, int, str]] = []

    for gd_path in sorted(game_dir.rglob("*.gd")):
        rel_game = gd_path.relative_to(game_dir).as_posix()
        layer = classify_gd_layer(rel_game)
        if layer is None:
            continue
        rel_repo = gd_path.relative_to(root).as_posix()
        text = gd_path.read_text(encoding="utf-8")
        cleaned = strip_gd_comments(text)
        match = CLASS_NAME_RE.search(cleaned)
        if match:
            class_to_layer[match.group(1)] = (layer, rel_repo)
        gd_files.append((gd_path, rel_repo, layer, cleaned))

    for gd_path, rel_repo, layer, cleaned in gd_files:
        rel_game = gd_path.relative_to(game_dir).as_posix()
        for lineno, line in enumerate(cleaned.splitlines(), start=1):
            if line.lstrip().startswith("class_name "):
                continue
            for res_match in RES_PATH_RE.finditer(line):
                target_rel = res_match.group(1)
                target_layer = classify_gd_layer(target_rel)
                if target_layer is not None and target_layer > layer:
                    violations.append(
                        f"{rel_repo}:{lineno}: Layer {layer} 反向引用 Layer {target_layer} 路径 res://{target_rel}"
                    )
            for ident_match in IDENT_RE.finditer(line):
                ident = ident_match.group(1)
                if ident not in class_to_layer:
                    continue
                target_layer, target_repo = class_to_layer[ident]
                if target_repo == rel_repo:
                    continue
                if target_layer > layer:
                    violations.append(
                        f"{rel_repo}:{lineno}: Layer {layer} 反向引用 Layer {target_layer} 类 {ident} ({target_repo})"
                    )
                elif (
                    layer == 2
                    and rel_game.startswith("systems/ai/")
                    and target_repo.startswith("game/systems/duel/")
                    and ident == "DuelMatch"
                ):
                    violations.append(
                        f"{rel_repo}:{lineno}: systems/ai 不得反向依赖 DuelMatch ({target_repo})"
                    )

        if rel_game == "systems/physics/duel_race.gd" and re.search(
            r"^\s*func\s+mount_model\b", cleaned, re.MULTILINE
        ):
            violations.append(f"{rel_repo}: 无头物理系统 DuelRace 不得承载视觉挂载方法 mount_model")

        if layer == 0 and re.search(r"^\s*const\s+(TIMBRES|CUES|SFX)\b", cleaned, re.MULTILINE):
            violations.append(f"{rel_repo}: Layer 0 (game/shared/) 不得内嵌对局专属音色或音效表")

    for scene_path in sorted(game_dir.rglob("*.tscn")):
        rel_game = scene_path.relative_to(game_dir).as_posix()
        scene_layer = classify_gd_layer(rel_game)
        if scene_layer is None:
            continue
        rel_repo = scene_path.relative_to(root).as_posix()
        for lineno, line in enumerate(scene_path.read_text(encoding="utf-8").splitlines(), start=1):
            if not line.lstrip().startswith("[ext_resource"):
                continue
            for res_match in RES_PATH_RE.finditer(line):
                target_rel = res_match.group(1)
                target_layer = classify_gd_layer(target_rel)
                if target_layer is not None and target_layer > scene_layer:
                    violations.append(
                        f"{rel_repo}:{lineno}: Layer {scene_layer} 反向引用 Layer {target_layer} 路径 res://{target_rel}"
                    )

    levels_dir = game_dir / "levels"
    if levels_dir.is_dir():
        for sub in sorted(p for p in levels_dir.iterdir() if p.is_dir()):
            has_gd = any(sub.glob("*.gd"))
            has_tscn = any(sub.glob("*.tscn"))
            if has_gd and not has_tscn:
                violations.append(
                    f"{sub.relative_to(root).as_posix()}: 关卡目录包含脚本但缺少同名关卡 .tscn 场景"
                )

    return sorted(dict.fromkeys(violations))


def check_subprocess(root: Path) -> list[str]:
    violations: list[str] = []
    guarded_calls = {"run", "call", "check_call", "check_output"}
    scan_dirs = [root / "scripts", root / "just"]
    exempt_rel = {"scripts/_lib/proc.py", "scripts/check_architecture.py"}

    for base in scan_dirs:
        if not base.is_dir():
            continue
        for py_path in sorted(base.rglob("*.py")):
            rel = py_path.relative_to(root).as_posix()
            if rel in exempt_rel or rel.startswith("scripts/tests/"):
                continue
            tree = ast.parse(py_path.read_text(encoding="utf-8"), filename=rel)
            for node in ast.walk(tree):
                if not isinstance(node, ast.Call):
                    continue
                func = node.func
                if (
                    isinstance(func, ast.Attribute)
                    and isinstance(func.value, ast.Name)
                    and func.value.id == "subprocess"
                    and func.attr in guarded_calls
                ):
                    timeout_kw = next((kw for kw in node.keywords if kw.arg == "timeout"), None)
                    if timeout_kw is None or (
                        isinstance(timeout_kw.value, ast.Constant) and timeout_kw.value.value is None
                    ):
                        violations.append(
                            f"{rel}:{node.lineno}: subprocess.{func.attr}() 缺少显式 timeout（或未走 scripts/_lib/proc.py）"
                        )
    return violations


def _glob_pathspec(pattern: str) -> str:
    flags = "top,glob,exclude" if pattern.startswith("!") else "top,glob"
    clean = pattern.removeprefix("!")
    if clean.endswith("/"):
        clean += "**"
    return f":({flags}){clean}"


def check_radius(root: Path) -> list[str]:
    violations: list[str] = []
    cfg_path = root / "check-radius.json"
    if not cfg_path.is_file():
        return ["缺少 check-radius.json"]
    rules = json.loads(cfg_path.read_text(encoding="utf-8"))
    if not isinstance(rules, list) or not rules:
        return ["check-radius.json 顶层必须是非空规则数组"]

    all_out = subprocess.check_output(
        ["git", "--no-optional-locks", "ls-files", "-z"],
        cwd=root,
        timeout=15,
    )
    tracked = {os.fsdecode(p) for p in all_out.split(b"\0") if p}
    matched: set[str] = set()

    for idx, rule in enumerate(rules, start=1):
        checks = rule.get("checks", [])
        files = rule.get("files", [])
        if checks != sorted(checks):
            violations.append(f"check-radius.json#rule{idx}: checks 未按字典序升序排列")
        if files != sorted(files):
            violations.append(f"check-radius.json#rule{idx} ({checks}): files 未按字典序升序排列")
        if files:
            out = subprocess.check_output(
                ["git", "--no-optional-locks", "ls-files", "-z", "--", *(_glob_pathspec(p) for p in files)],
                cwd=root,
                timeout=15,
            )
            matched.update(os.fsdecode(p) for p in out.split(b"\0") if p)

    for path in sorted(tracked - matched):
        if path in STATIC_UNCHECKED_ALLOWLIST or path.endswith("/.gitkeep"):
            continue
        violations.append(f"check-radius.json: 受跟踪文件未命中任何检查规则且不在静态豁免白名单内 -> {path}")

    return violations


def check_schema(root: Path) -> list[str]:
    violations: list[str] = []
    schema_path = root / "game/entities/items/physics_catalog.schema.json"
    if not schema_path.is_file():
        violations.append("game/entities/items/physics_catalog.schema.json: 缺少物理目录单一字段真源 Schema")
    else:
        data = json.loads(schema_path.read_text(encoding="utf-8"))
        for key in ("track_fields", "material_fields", "part_fields", "membrane_fields"):
            val = data.get(key)
            if not isinstance(val, list) or not val:
                violations.append(f"physics_catalog.schema.json: {key} 必须是非空字段列表")

    solidify_path = root / "scripts/physics_solidify.py"
    if solidify_path.is_file():
        text = solidify_path.read_text(encoding="utf-8")
        if "physics_catalog.schema.json" not in text:
            violations.append("scripts/physics_solidify.py: 未从 physics_catalog.schema.json 读取字段白名单")

    catalog_gd = root / "game/systems/physics/duel_physics_catalog.gd"
    if catalog_gd.is_file():
        text = catalog_gd.read_text(encoding="utf-8")
        if "physics_catalog.schema.json" not in text:
            violations.append(
                "game/systems/physics/duel_physics_catalog.gd: 未从 physics_catalog.schema.json 读取字段白名单"
            )

    return violations


def check_adr(root: Path) -> list[str]:
    violations: list[str] = []
    adr_dir = root / "docs/adr"
    adrs = sorted(p for p in adr_dir.glob("*.md")) if adr_dir.is_dir() else []
    if len(adrs) < REQUIRED_ADR_COUNT:
        violations.append(f"docs/adr/: 当前仅有 {len(adrs)} 篇 ADR，要求至少 {REQUIRED_ADR_COUNT} 篇基础架构决策")
    index_md = root / "docs/index.md"
    index_text = index_md.read_text(encoding="utf-8") if index_md.is_file() else ""
    for adr in adrs:
        rel_link = f"adr/{adr.name}"
        if rel_link not in index_text:
            violations.append(f"docs/index.md: 未索引架构决策文档 {rel_link}")
    return violations


def evaluate(root: Path, selected_axes: tuple[str, ...] = AXES) -> dict[str, Any]:
    handlers = {
        "layers": check_layers,
        "subprocess": check_subprocess,
        "radius": check_radius,
        "schema": check_schema,
        "adr": check_adr,
    }
    by_axis: dict[str, list[str]] = {}
    total = 0
    for axis in selected_axes:
        items = handlers[axis](root)
        by_axis[axis] = items
        total += len(items)
    return {
        "axes": list(selected_axes),
        "total_violations": total,
        "counts": {axis: len(by_axis[axis]) for axis in selected_axes},
        "violations": by_axis,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--report", action="store_true", help="输出违规统计与明细并以 0 退出。")
    mode.add_argument("--strict", action="store_true", help="存在任何所选维度的违规时以 1 退出（默认模式）。")
    parser.add_argument(
        "--only",
        default="",
        help="以逗号分隔要检查的维度子集（layers,subprocess,radius,schema,adr）。",
    )
    parser.add_argument("--json-out", default="", help="可选：将完整 JSON 报告写入指定路径。")
    parser.add_argument("--root", default="", help="可选：覆盖要检查的仓库根目录。")
    args = parser.parse_args(argv)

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
        for item in report["violations"][axis]:
            print(f"  [{axis}] {item}")

    if args.report:
        return 0
    return 1 if report["total_violations"] > 0 else 0


if __name__ == "__main__":
    sys.exit(main())
