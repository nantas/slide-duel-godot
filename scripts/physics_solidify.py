#!/usr/bin/env python3
"""固化物理调参草稿、分析跨物品影响面、产出 §9 指标对比并生成审阅入口。"""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import json
import math
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from typing import Any


ROOT_DIR = Path(__file__).resolve().parents[1]
if str(ROOT_DIR) not in sys.path:
    sys.path.insert(0, str(ROOT_DIR))

from scripts._lib.atomic_io import atomic_write_group
from scripts._lib.proc import run_cmd


CATALOG_REL = Path("game/entities/items/physics_catalog.json")
SCHEMA_REL = Path("game/entities/items/physics_catalog.schema.json")
SIGNOFF_JSON_REL = Path("docs/physics-signoff.json")
SIGNOFF_MD_REL = Path("docs/physics-signoff.md")
SAMPLE_SIGNOFFS_REL = Path("game/entities/items/sample_signoffs.json")
TUNING_DIR_REL = Path("game/reports/physics_tuning")
DRAFT_NAME = "draft.json"
LAST_DRAFT_NAME = "last_solidified_draft.json"
BASELINE_NAME = "review_baseline.json"
SUMMARY_NAME = "review_summary.json"
SUPPORTED_SCHEMA_VERSIONS = (1, 2)
EPSILON = 1e-6
CONSTRAINT_KINDS = (
    "ball_socket", "hinge", "prismatic", "cylindrical", "spring", "torsion_spring", "universal",
    "rope", "rod", "plane", "weld", "rigid", "no_collision",
)


class SolidifyError(Exception):
    pass


def repo_root() -> Path:
    override = os.environ.get("SLIDE_DUEL_REPO_ROOT")
    if override:
        return Path(override).resolve()
    return Path(__file__).resolve().parents[1]


def _is_finite_number(value: Any) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(float(value))


def _schema_fields() -> dict[str, set[str]]:
    schema = _read_json(repo_root() / SCHEMA_REL)
    return {
        key: set(schema[key])
        for key in ("track_fields", "material_fields", "part_fields", "membrane_fields")
    }


def _required_track_surfaces() -> list[str]:
    schema = _read_json(repo_root() / SCHEMA_REL)
    required = schema.get("required_track_surfaces")
    if not isinstance(required, list) or not required:
        raise SolidifyError("physics_catalog.schema.json 的 required_track_surfaces 必须是非空列表")
    return [str(surface) for surface in required]


def validate_catalog(catalog: Any) -> list[str]:
    if not isinstance(catalog, dict):
        return ["catalog 必须是 JSON 对象"]
    try:
        fields = _schema_fields()
        required_track_surfaces = _required_track_surfaces()
    except (FileNotFoundError, json.JSONDecodeError, KeyError, SolidifyError) as error:
        return [str(error)]
    errors: list[str] = []
    version = catalog.get("schema_version")
    if version not in SUPPORTED_SCHEMA_VERSIONS:
        errors.append(f"不支持的 schema_version：{version}（要求 1 或 2）")

    track_surfaces = catalog.get("track_surfaces")
    if not isinstance(track_surfaces, dict):
        errors.append("缺少 track_surfaces 对象")
    else:
        for sid in required_track_surfaces:
            entry = track_surfaces.get(sid)
            if not isinstance(entry, dict):
                errors.append(f"缺少赛道表面：{sid}")
                continue
            extra = set(entry.keys()) - fields["track_fields"]
            if extra:
                errors.append(f"track_surfaces.{sid} 包含不允许的字段：{sorted(extra)}")
            for field in ("friction", "bounce"):
                val = entry.get(field)
                if not _is_finite_number(val) or float(val) < 0.0:
                    errors.append(f"track_surfaces.{sid}.{field} 必须是非负有限数")

    materials = catalog.get("materials")
    if not isinstance(materials, dict) or not materials:
        errors.append("缺少 materials 对象")
    else:
        for mid, entry in materials.items():
            if not isinstance(entry, dict):
                errors.append(f"materials.{mid} 必须是对象")
                continue
            extra = set(entry.keys()) - fields["material_fields"]
            if extra:
                errors.append(f"materials.{mid} 包含不属于共享材质层的字段：{sorted(extra)}")
            for field in ("friction", "bounce", "angular_damp", "rolling_damp"):
                val = entry.get(field)
                if not _is_finite_number(val) or float(val) < 0.0:
                    errors.append(f"materials.{mid}.{field} 必须是非负有限数")

    items = catalog.get("items")
    if not isinstance(items, dict) or not items:
        errors.append("缺少 items 对象")
    else:
        valid_mats = set(materials.keys()) if isinstance(materials, dict) else set()
        for item_id, item_entry in items.items():
            if not isinstance(item_entry, dict):
                errors.append(f"items.{item_id} 必须是对象")
                continue
            parts = item_entry.get("parts")
            if not isinstance(parts, dict) or not parts:
                errors.append(f"items.{item_id}.parts 必须是非空对象")
                continue
            for part_id, part in parts.items():
                if not isinstance(part, dict):
                    errors.append(f"items.{item_id}.parts.{part_id} 必须是对象")
                    continue
                extra = set(part.keys()) - fields["part_fields"]
                if extra:
                    errors.append(f"items.{item_id}.parts.{part_id} 包含不允许的字段：{sorted(extra)}")
                mat_id = part.get("material_id")
                if not isinstance(mat_id, str) or mat_id not in valid_mats:
                    errors.append(f"items.{item_id}.parts.{part_id}.material_id 引用了未知材质：{mat_id}")
                mass = part.get("mass")
                if not _is_finite_number(mass) or float(mass) <= 0.0:
                    errors.append(f"items.{item_id}.parts.{part_id}.mass 必须是正数")
                for field in ("gravity_scale", "air_drag_x", "air_drag_y"):
                    val = part.get(field)
                    if not _is_finite_number(val) or float(val) < 0.0:
                        errors.append(f"items.{item_id}.parts.{part_id}.{field} 必须是非负有限数")
                membrane = part.get("membrane")
                if membrane is not None:
                    if not isinstance(membrane, dict):
                        errors.append(f"items.{item_id}.parts.{part_id}.membrane 必须是对象")
                    else:
                        extra_mem = set(membrane.keys()) - fields["membrane_fields"]
                        if extra_mem:
                            errors.append(
                                f"items.{item_id}.parts.{part_id}.membrane 包含不允许的字段：{sorted(extra_mem)}"
                            )
                        terminal = membrane.get("terminal")
                        if not _is_finite_number(terminal) or float(terminal) <= 0.0:
                            errors.append(f"items.{item_id}.parts.{part_id}.membrane.terminal 必须大于 0")
                        lift = membrane.get("lift")
                        if not _is_finite_number(lift) or float(lift) < 0.0:
                            errors.append(f"items.{item_id}.parts.{part_id}.membrane.lift 必须是非负有限数")
    schema = _read_json(repo_root() / SCHEMA_REL)
    common_fields = set(schema.get("constraint_common_fields", []))
    kind_fields = schema.get("constraint_kind_fields", {})
    item_fields = set(schema.get("item_fields", []))
    frame_fields = set(schema.get("frame_fields", []))
    actuator_fields = set(schema.get("actuator_fields", []))
    visual_fields = set(schema.get("visual_fields", []))
    for item_id, item_entry in (items.items() if isinstance(items, dict) else []):
        if not isinstance(item_entry, dict):
            continue
        if item_fields:
            extra_item = set(item_entry.keys()) - item_fields
            if extra_item:
                errors.append(f"items.{item_id} 包含不允许的字段：{sorted(extra_item)}")
        parts = item_entry.get("parts", {})
        part_ids = set(parts) if isinstance(parts, dict) else set()
        scoring_policy = item_entry.get("scoring_policy", "leading_part")
        scoring_part_id = item_entry.get("scoring_part_id", "")
        if scoring_policy not in ("leading_part", "part"):
            errors.append(f"items.{item_id}.scoring_policy 无效：{scoring_policy}")
        elif scoring_policy == "part" and scoring_part_id not in part_ids:
            errors.append(f"items.{item_id}.scoring_part_id 引用了未知部件")
        elif scoring_part_id and scoring_part_id not in part_ids:
            errors.append(f"items.{item_id}.scoring_part_id 引用了未知部件")
        motor_settle_policy = item_entry.get("motor_settle_policy", "coast_on_wrap")
        if motor_settle_policy not in ("coast_on_wrap", "hold_on_wrap"):
            errors.append(f"items.{item_id}.motor_settle_policy 无效：{motor_settle_policy}")
        constraints = item_entry.get("constraints", [])
        if not isinstance(constraints, list):
            errors.append(f"items.{item_id}.constraints 必须是数组")
            continue
        seen_ids: set[str] = set()
        for constraint in constraints:
            if not isinstance(constraint, dict):
                errors.append(f"items.{item_id}.constraints 每项必须是对象")
                continue
            cid = str(constraint.get("id", ""))
            kind = constraint.get("kind")
            if not cid or cid in seen_ids:
                errors.append(f"items.{item_id}.constraints id 必须非空且唯一")
            seen_ids.add(cid)
            if kind not in CONSTRAINT_KINDS:
                errors.append(f"items.{item_id}.constraints.{cid}.kind 不是 13 种约束之一")
            allowed = common_fields | set(kind_fields.get(kind, []))
            extra = set(constraint) - allowed
            if extra:
                errors.append(f"items.{item_id}.constraints.{cid} 包含不允许字段：{sorted(extra)}")
            if "max_force" in constraint and "max_torque" in constraint:
                errors.append(f"items.{item_id}.constraints.{cid} 不能同时指定 max_force 与 max_torque")
            for frame_key in ("frame_a", "frame_b"):
                if frame_key in constraint:
                    fval = constraint[frame_key]
                    if not isinstance(fval, dict):
                        errors.append(f"items.{item_id}.constraints.{cid}.{frame_key} 必须是对象")
                    elif frame_fields and (set(fval.keys()) - frame_fields):
                        errors.append(
                            f"items.{item_id}.constraints.{cid}.{frame_key} 包含不允许字段：{sorted(set(fval.keys()) - frame_fields)}"
                        )
            for act_key in ("linear_actuator", "angular_actuator"):
                if act_key in constraint:
                    aval = constraint[act_key]
                    if not isinstance(aval, dict):
                        errors.append(f"items.{item_id}.constraints.{cid}.{act_key} 必须是对象")
                    else:
                        if actuator_fields and (set(aval.keys()) - actuator_fields):
                            errors.append(
                                f"items.{item_id}.constraints.{cid}.{act_key} 包含不允许字段：{sorted(set(aval.keys()) - actuator_fields)}"
                            )
                        if "motor_max_force" in aval and "motor_max_torque" in aval:
                            errors.append(
                                f"items.{item_id}.constraints.{cid}.{act_key} 不能同时指定 motor_max_force 与 motor_max_torque"
                            )
                        if "servo_max_force" in aval and "servo_max_torque" in aval:
                            errors.append(
                                f"items.{item_id}.constraints.{cid}.{act_key} 不能同时指定 servo_max_force 与 servo_max_torque"
                            )
            if "visual" in constraint:
                vval = constraint["visual"]
                if not isinstance(vval, dict):
                    errors.append(f"items.{item_id}.constraints.{cid}.visual 必须是对象")
                elif visual_fields and (set(vval.keys()) - visual_fields):
                    errors.append(
                        f"items.{item_id}.constraints.{cid}.visual 包含不允许字段：{sorted(set(vval.keys()) - visual_fields)}"
                    )
            for endpoint in ("part_a", "part_b"):
                if not isinstance(constraint.get(endpoint), str) or constraint[endpoint] not in part_ids:
                    errors.append(f"items.{item_id}.constraints.{cid}.{endpoint} 引用了未知部件")
            if constraint.get("part_a") == constraint.get("part_b"):
                errors.append(f"items.{item_id}.constraints.{cid} 不能形成自环")
    return errors


def _values_differ(a: Any, b: Any) -> bool:
    if _is_finite_number(a) and _is_finite_number(b):
        return abs(float(a) - float(b)) > EPSILON
    return a != b


def _diff_fields(before: dict, after: dict, fields: tuple[str, ...]) -> dict[str, list[Any]]:
    changed: dict[str, list[Any]] = {}
    for field in fields:
        old_val = before.get(field)
        new_val = after.get(field)
        if _values_differ(old_val, new_val):
            changed[field] = [old_val, new_val]
    return changed


def compute_diff(before: dict, after: dict) -> dict[str, Any]:
    track_changes: dict[str, dict[str, list[Any]]] = {}
    b_tracks = before.get("track_surfaces", {})
    a_tracks = after.get("track_surfaces", {})
    for sid in sorted(set(b_tracks.keys()) | set(a_tracks.keys())):
        delta = _diff_fields(b_tracks.get(sid, {}), a_tracks.get(sid, {}), ("friction", "bounce"))
        if delta:
            track_changes[sid] = delta

    material_changes: dict[str, dict[str, list[Any]]] = {}
    b_mats = before.get("materials", {})
    a_mats = after.get("materials", {})
    for mid in sorted(set(b_mats.keys()) | set(a_mats.keys())):
        if mid not in b_mats:
            material_changes[mid] = {"_added": [None, a_mats[mid]]}
            continue
        if mid not in a_mats:
            material_changes[mid] = {"_removed": [b_mats[mid], None]}
            continue
        delta = _diff_fields(
            b_mats[mid],
            a_mats[mid],
            ("friction", "bounce", "angular_damp", "rolling_damp", "label", "sample_only"),
        )
        if delta:
            material_changes[mid] = delta

    item_changes: dict[str, dict[str, dict[str, list[Any]]]] = {}
    b_items = before.get("items", {})
    a_items = after.get("items", {})
    part_fields = ("material_id", "mass", "gravity_scale", "air_drag_x", "air_drag_y", "membrane")
    for item_id in sorted(set(b_items.keys()) | set(a_items.keys())):
        b_parts = b_items.get(item_id, {}).get("parts", {})
        a_parts = a_items.get(item_id, {}).get("parts", {})
        for part_id in sorted(set(b_parts.keys()) | set(a_parts.keys())):
            delta = _diff_fields(b_parts.get(part_id, {}), a_parts.get(part_id, {}), part_fields)
            if delta:
                item_changes.setdefault(item_id, {})[part_id] = delta

    constraint_changes: dict[str, dict[str, list[Any]]] = {}
    for item_id in sorted(set(b_items.keys()) | set(a_items.keys())):
        def by_id(entry: dict) -> dict[str, Any]:
            result: dict[str, Any] = {}
            for constraint in entry.get("constraints", []):
                if isinstance(constraint, dict) and constraint.get("id"):
                    result[str(constraint["id"])] = constraint
            return result
        b_constraint_map = by_id(b_items.get(item_id, {}))
        a_constraint_map = by_id(a_items.get(item_id, {}))
        for cid in sorted(set(b_constraint_map) | set(a_constraint_map)):
            key = f"{item_id}:{cid}"
            if cid not in b_constraint_map:
                constraint_changes[key] = {"_added": [None, a_constraint_map[cid]]}
            elif cid not in a_constraint_map:
                constraint_changes[key] = {"_removed": [b_constraint_map[cid], None]}
            elif _values_differ(b_constraint_map[cid], a_constraint_map[cid]):
                constraint_changes[key] = {"value": [b_constraint_map[cid], a_constraint_map[cid]]}
    b_constraints = before.get("constraints", {})
    a_constraints = after.get("constraints", {})
    for cid in sorted(set(b_constraints.keys()) | set(a_constraints.keys())):
        if cid not in b_constraints:
            constraint_changes[str(cid)] = {"_added": [None, a_constraints[cid]]}
        elif cid not in a_constraints:
            constraint_changes[str(cid)] = {"_removed": [b_constraints[cid], None]}
        elif _values_differ(b_constraints[cid], a_constraints[cid]):
            constraint_changes[str(cid)] = {"value": [b_constraints[cid], a_constraints[cid]]}

    # Compute exact affected parts & items with reasons
    affected_part_reasons: dict[tuple[str, str], list[str]] = {}
    changed_constraints = sorted(constraint_changes)
    changed_materials = set(material_changes.keys())
    changed_tracks = sorted(track_changes.keys())

    for item_id in sorted(a_items.keys()):
        parts = a_items[item_id].get("parts", {})
        b_parts = b_items.get(item_id, {}).get("parts", {})
        for part_id in sorted(parts.keys()):
            reasons: list[str] = []
            for cid in changed_constraints:
                if cid.startswith(f"{item_id}:"):
                    constraint_id = cid.split(":", 1)[1]
                    constraint_entries = list(a_items.get(item_id, {}).get("constraints", [])) + list(
                        b_items.get(item_id, {}).get("constraints", [])
                    )
                    if any(
                        isinstance(constraint, dict)
                        and str(constraint.get("id", "")) == constraint_id
                        and part_id in (constraint.get("part_a"), constraint.get("part_b"))
                        for constraint in constraint_entries
                    ):
                        reasons.append(f"constraint:{constraint_id}")
                elif ":" not in cid:
                    top_entries = [a_constraints.get(cid), b_constraints.get(cid)]
                    all_item_part_ids = set(parts.keys()) | set(b_parts.keys())
                    if any(
                        isinstance(constraint, dict)
                        and constraint.get("part_a") in all_item_part_ids
                        and constraint.get("part_b") in all_item_part_ids
                        and part_id in (constraint.get("part_a"), constraint.get("part_b"))
                        for constraint in top_entries
                    ):
                        reasons.append(f"constraint:{cid}")
            for sid in changed_tracks:
                reasons.append(f"track:{sid}")
            new_mat = parts[part_id].get("material_id")
            old_mat = b_parts.get(part_id, {}).get("material_id")
            if new_mat in changed_materials:
                reasons.append(f"material:{new_mat}")
            if old_mat in changed_materials and old_mat != new_mat:
                reasons.append(f"material:{old_mat}")
            if item_id in item_changes and part_id in item_changes[item_id]:
                reasons.append(f"part:{part_id}")
            if reasons:
                affected_part_reasons[(item_id, part_id)] = reasons

    affected_parts = [
        {"item_id": item_id, "part_id": part_id, "reasons": reasons}
        for (item_id, part_id), reasons in sorted(affected_part_reasons.items())
    ]
    affected_items = sorted({entry["item_id"] for entry in affected_parts})

    return {
        "constraints": constraint_changes,
        "has_changes": bool(track_changes or material_changes or item_changes or constraint_changes),
        "track_surfaces": track_changes,
        "materials": material_changes,
        "items": item_changes,
        "affected_items": affected_items,
        "affected_parts": affected_parts,
    }


def _read_json(path: Path) -> dict[str, Any]:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        raise SolidifyError(f"无法读取 JSON 文件 {path}：{error}") from error
    if not isinstance(data, dict):
        raise SolidifyError(f"JSON 根节点必须是对象：{path}")
    return data


def _write_json_atomic(path: Path, payload: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    atomic_write_group({path: json.dumps(payload, ensure_ascii=False, indent=2) + "\n"})


def _extract_draft_catalog(draft_payload: dict[str, Any]) -> tuple[dict[str, Any], str]:
    if "catalog" in draft_payload and isinstance(draft_payload["catalog"], dict):
        return draft_payload["catalog"], str(draft_payload.get("note", ""))
    if "schema_version" in draft_payload and "materials" in draft_payload and "items" in draft_payload:
        return draft_payload, ""
    raise SolidifyError("草稿文件缺少有效的 catalog 字段")


def run_calibration_report(
    root: Path,
    *,
    items: list[str] | None,
    catalog_path: Path | None,
    out_path: Path,
    mode: str = "all",
    timeout_sec: float | None = None,
) -> dict[str, Any]:
    cmd = [
        "bash",
        "scripts/run-godot.sh",
        "--path",
        "game",
        "--headless",
        "--fixed-fps",
        "60",
        "-s",
        "res://tools/physics_calibration_report.gd",
        "--",
        "--out",
        str(out_path.resolve()),
        "--mode",
        mode,
    ]
    if items:
        cmd.extend(["--items", ",".join(items)])
    if catalog_path is not None:
        cmd.extend(["--catalog", str(catalog_path.resolve())])
    timeout_text = os.environ.get("PHYSICS_CALIBRATION_TIMEOUT_SEC", "180.0") if timeout_sec is None else str(timeout_sec)
    try:
        timeout_value = float(timeout_text)
    except ValueError as error:
        raise SolidifyError("校准超时必须是有限正数") from error
    try:
        result = run_cmd(cmd, cwd=root, timeout_sec=timeout_value, check=False, capture_output=True, text=True)
    except (OSError, TimeoutError, ValueError, subprocess.SubprocessError) as error:
        raise SolidifyError(f"无头校准脚本执行失败：{error}") from error
    if result.returncode != 0:
        raise SolidifyError(
            f"无头校准脚本执行失败（退出码 {result.returncode}）：\n{result.stdout}\n{result.stderr}".strip()
        )
    return _read_json(out_path)


def compute_metrics_delta(before_report: dict[str, Any], after_report: dict[str, Any]) -> dict[str, Any]:
    deltas: dict[str, Any] = {}
    b_items = before_report.get("items", {})
    a_items = after_report.get("items", {})
    for item_id in sorted(a_items.keys()):
        after = a_items[item_id]
        before = b_items.get(item_id, {})
        if after.get("sample_only"):
            a_sum = after.get("summary", {})
            b_sum = before.get("summary", {})
            deltas[item_id] = {
                "display_name": after.get("display_name", item_id),
                "sample_only": True,
                "median_before": round(float(b_sum.get("median", 0.0)), 3),
                "median_after": round(float(a_sum.get("median", 0.0)), 3),
                "median_delta": round(float(a_sum.get("median", 0.0)) - float(b_sum.get("median", 0.0)), 3),
                "settle_rate_after": round(float(a_sum.get("settle_rate", 0.0)), 3),
                "anomalies_after": len(a_sum.get("anomalies", [])),
            }
            continue
        b_base = before.get("baseline", {})
        a_base = after.get("baseline", {})
        b_gp = before.get("gameplay", {})
        a_gp = after.get("gameplay", {})
        deltas[item_id] = {
            "display_name": after.get("display_name", item_id),
            "sample_only": False,
            "baseline_before": round(float(b_base.get("distance", 0.0)), 3),
            "baseline_after": round(float(a_base.get("distance", 0.0)), 3),
            "baseline_delta": round(float(a_base.get("distance", 0.0)) - float(b_base.get("distance", 0.0)), 3),
            "median_before": round(float(b_gp.get("median", 0.0)), 3),
            "median_after": round(float(a_gp.get("median", 0.0)), 3),
            "median_delta": round(float(a_gp.get("median", 0.0)) - float(b_gp.get("median", 0.0)), 3),
            "p10_after": round(float(a_gp.get("p10", 0.0)), 3),
            "p90_after": round(float(a_gp.get("p90", 0.0)), 3),
            "wall_hit_before": round(float(b_gp.get("wall_hit_rate", 0.0)), 3),
            "wall_hit_after": round(float(a_gp.get("wall_hit_rate", 0.0)), 3),
            "settle_rate_after": round(float(a_gp.get("settle_rate", 0.0)), 3),
            "curve_speed_ratio_after": round(float(a_gp.get("curve_speed_ratio", 0.0)), 3),
            "anomalies_after": len(a_gp.get("anomalies", [])),
        }
    return deltas


def format_report_markdown(report: dict[str, Any]) -> str:
    lines = [
        f"环境指纹：`{report.get('env_fingerprint', '')[:12]}` · 目录指纹：`{report.get('catalog_fingerprint', '')[:12]}`",
        "",
        "| 物品 | 类型 | 裸放距离 | 实战中位 | P10–P90 | 姿态分差 | 碰板率 | 收尾率 | 弯道速度比 | 异常 |",
        "| --- | --- | ---: | ---: | --- | ---: | ---: | ---: | ---: | ---: |",
    ]
    for item_id, entry in report.get("items", {}).items():
        name = f"{entry.get('display_name', item_id)} (`{item_id}`)"
        if entry.get("sample_only"):
            summary = entry.get("summary", {})
            lines.append(
                f"| {name} | 样例 | — | {summary.get('median', 0.0):.2f} | "
                f"{summary.get('p10', 0.0):.2f}–{summary.get('p90', 0.0):.2f} | "
                f"{summary.get('pose_spread', 0.0):.2f} | {summary.get('wall_hit_rate', 0.0) * 100:.0f}% | "
                f"{summary.get('settle_rate', 0.0) * 100:.0f}% | {summary.get('curve_speed_ratio', 0.0):.2f} | "
                f"{len(summary.get('anomalies', []))} |"
            )
            continue
        base = entry.get("baseline", {})
        gp = entry.get("gameplay", {})
        lines.append(
            f"| {name} | 正式 | {base.get('distance', 0.0):.2f} | {gp.get('median', 0.0):.2f} | "
            f"{gp.get('p10', 0.0):.2f}–{gp.get('p90', 0.0):.2f} | "
            f"{gp.get('pose_spread', 0.0):.2f} | {gp.get('wall_hit_rate', 0.0) * 100:.0f}% | "
            f"{gp.get('settle_rate', 0.0) * 100:.0f}% | {gp.get('curve_speed_ratio', 0.0):.2f} | "
            f"{len(gp.get('anomalies', []))} |"
        )
    return "\n".join(lines)


def _detect_lan_ip() -> str:
    try:
        from scripts import web_preview
    except ImportError:
        try:
            import web_preview  # type: ignore[no-redef]
        except ImportError:
            return "127.0.0.1"
    try:
        ip = web_preview.detect_lan_ip()
    except (OSError, subprocess.TimeoutExpired):
        return "127.0.0.1"
    return ip or "127.0.0.1"


def solidify(
    root: Path,
    *,
    draft_path: Path | None = None,
    run_report: bool = True,
    port: int = 8088,
    keep_draft: bool = False,
) -> dict[str, Any]:
    catalog_path = root / CATALOG_REL
    tuning_dir = root / TUNING_DIR_REL
    draft_file = draft_path if draft_path is not None else (tuning_dir / DRAFT_NAME)
    if not draft_file.is_file():
        raise SolidifyError(f"未找到调参草稿：{draft_file}。请先在实验室点击「保存草稿」。")

    before = _read_json(catalog_path)
    draft_payload = _read_json(draft_file)
    after, note = _extract_draft_catalog(draft_payload)
    errors = validate_catalog(after)
    if errors:
        raise SolidifyError("草稿校验未通过：\n- " + "\n- ".join(errors))

    diff = compute_diff(before, after)
    lan_ip = _detect_lan_ip()
    if not diff["has_changes"]:
        return {
            "status": "no_changes",
            "affected_items": [],
            "affected_parts": [],
            "review_url": f"http://127.0.0.1:{port}/?case=physics_lab",
            "review_lan_url": f"http://{lan_ip}:{port}/?case=physics_lab",
        }

    metrics_delta: dict[str, Any] = {}
    if run_report and diff["affected_items"]:
        tuning_dir.mkdir(parents=True, exist_ok=True)
        fd, candidate_name = tempfile.mkstemp(dir=tuning_dir, prefix=".candidate_", suffix=".json")
        os.close(fd)
        candidate_path = Path(candidate_name)
        try:
            _write_json_atomic(candidate_path, after)
            before_report = run_calibration_report(
                root,
                items=diff["affected_items"],
                catalog_path=catalog_path,
                out_path=tuning_dir / "review_before_report.json",
            )
            after_report = run_calibration_report(
                root,
                items=diff["affected_items"],
                catalog_path=candidate_path,
                out_path=tuning_dir / "review_after_report.json",
            )
            metrics_delta = compute_metrics_delta(before_report, after_report)
        finally:
            candidate_path.unlink(missing_ok=True)

    # 全部校验与无头对比通过后，再原子提交正式目录并更新基线与草稿状态。
    baseline_path = tuning_dir / BASELINE_NAME
    atomic_write_group({
        baseline_path: json.dumps(before, ensure_ascii=False, indent=2) + "\n",
        catalog_path: json.dumps(after, ensure_ascii=False, indent=2) + "\n",
    })
    _write_json_atomic(tuning_dir / LAST_DRAFT_NAME, draft_payload)
    if not keep_draft and draft_file.resolve() == (tuning_dir / DRAFT_NAME).resolve():
        draft_file.unlink(missing_ok=True)

    review_csv = ",".join(diff["affected_items"])
    review_url = f"http://127.0.0.1:{port}/?case=physics_lab&review={review_csv}&compare=baseline"
    review_lan_url = f"http://{lan_ip}:{port}/?case=physics_lab&review={review_csv}&compare=baseline"
    summary = {
        "status": "solidified",
        "solidified_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "note": note,
        "changes": {
            "track_surfaces": diff["track_surfaces"],
            "materials": diff["materials"],
            "constraints": diff["constraints"],
            "items": diff["items"],
        },
        "affected_items": diff["affected_items"],
        "affected_parts": diff["affected_parts"],
        "metrics_delta": metrics_delta,
        "review_url": review_url,
        "review_lan_url": review_lan_url,
    }
    _write_json_atomic(tuning_dir / SUMMARY_NAME, summary)
    return summary


def evaluate_signoff_status(
    signoff_data: dict[str, Any],
    live_fingerprints: dict[str, Any],
) -> dict[str, Any]:
    live_env = str(live_fingerprints.get("env_fingerprint", ""))
    live_items = live_fingerprints.get("items", {})
    records = signoff_data.get("items", {})
    rows: list[dict[str, Any]] = []
    confirmed_formal: list[str] = []
    stale_items: list[str] = []

    for item_id in sorted(live_items.keys()):
        live = live_items[item_id]
        live_fp = str(live.get("item_fingerprint", ""))
        sample_only = bool(live.get("sample_only", False))
        rec = records.get(item_id)
        if not isinstance(rec, dict):
            rows.append(
                {
                    "item_id": item_id,
                    "display_name": live.get("display_name", item_id),
                    "sample_only": sample_only,
                    "materials": live.get("materials", {}),
                    "status": "pending",
                    "stale_reason": "",
                    "item_fingerprint": live_fp,
                    "note": "",
                    "evidence": "",
                    "signed_at": "",
                    "metrics": None,
                }
            )
            continue

        decision = str(rec.get("decision", "pending"))
        stale_reasons: list[str] = []
        if decision == "confirmed":
            if live_env and str(rec.get("env_fingerprint", "")) != live_env:
                stale_reasons.append("env_changed")
            if live_fp and str(rec.get("item_fingerprint", "")) != live_fp:
                stale_reasons.append("item_or_material_changed")
        effective = "stale" if stale_reasons else decision
        if effective == "confirmed" and not sample_only:
            confirmed_formal.append(item_id)
        if effective == "stale":
            stale_items.append(item_id)
        rows.append(
            {
                "item_id": item_id,
                "display_name": live.get("display_name", item_id),
                "sample_only": sample_only,
                "materials": live.get("materials", {}),
                "status": effective,
                "stale_reason": ", ".join(stale_reasons),
                "item_fingerprint": live_fp,
                "note": str(rec.get("note", "")),
                "evidence": str(rec.get("evidence", "")),
                "signed_at": str(rec.get("signed_at", "")),
                "metrics": rec.get("metrics"),
            }
        )

    return {
        "env_fingerprint": live_env,
        "catalog_fingerprint": str(live_fingerprints.get("catalog_fingerprint", "")),
        "confirmed_formal_ids": confirmed_formal,
        "stale_items": stale_items,
        "rows": rows,
    }


def render_signoff_markdown(status: dict[str, Any], signoff_data: dict[str, Any]) -> str:
    status_labels = {
        "confirmed": "通过",
        "pending": "待验",
        "rejected": "退回",
        "stale": "已失效",
    }
    confirmed_ids = status["confirmed_formal_ids"]
    confirmed_text = "、".join(f"`{i}`" for i in confirmed_ids) if confirmed_ids else "暂无"
    lines = [
        "# 物理校准签核记录",
        "",
        "本文件由 `scripts/physics_solidify.py` 根据 `docs/physics-signoff.json` 与当前物理分层指纹自动生成。",
        "",
        f"- 环境指纹：`{status['env_fingerprint'][:12]}`",
        f"- 正式目录指纹：`{status['catalog_fingerprint'][:12]}`",
        f"- 当前已签核通过的正式物品（{len(confirmed_ids)}/13，后续更新 `PHYSICS_CONFIRMED_IDS` 依据）：{confirmed_text}",
        "",
        "## 逐件签核状态",
        "",
        "| 物品 | 类型 | 材质 | 状态 | 裸放 / 实战中位 | 物品指纹 | 备注 |",
        "| --- | --- | --- | --- | --- | --- | --- |",
    ]
    for row in status["rows"]:
        kind = "样例" if row["sample_only"] else "正式"
        mats = ", ".join(
            f"`{part}:{mat}`" if len(row["materials"]) > 1 else f"`{mat}`"
            for part, mat in row["materials"].items()
        )
        label = status_labels.get(row["status"], row["status"])
        if row["stale_reason"]:
            label = f"{label}（{row['stale_reason']}）"
        metrics_text = "—"
        metrics = row.get("metrics")
        if isinstance(metrics, dict):
            if row["sample_only"] and isinstance(metrics.get("summary"), dict):
                metrics_text = f"样例中位 {float(metrics['summary'].get('median', 0.0)):.2f} m"
            elif isinstance(metrics.get("baseline"), dict) and isinstance(metrics.get("gameplay"), dict):
                b = float(metrics["baseline"].get("distance", 0.0))
                m = float(metrics["gameplay"].get("median", 0.0))
                metrics_text = f"{b:.2f} / {m:.2f} m"
        note = row["note"].replace("|", "/") if row["note"] else "—"
        lines.append(
            f"| {row['display_name']} (`{row['item_id']}`) | {kind} | {mats} | {label} | "
            f"{metrics_text} | `{row['item_fingerprint'][:10]}` | {note} |"
        )

    expectations = signoff_data.get("pairing_expectations", [])
    lines.extend(["", "## 统计前配对预期", ""])
    if expectations:
        for entry in expectations:
            lines.append(f"- {entry}")
    else:
        lines.append("- 待十三件正式物品全部确认后补充。")
    lines.append("")
    return "\n".join(lines)


def _load_or_init_signoff(root: Path) -> dict[str, Any]:
    path = root / SIGNOFF_JSON_REL
    if path.is_file():
        return _read_json(path)
    return {"schema_version": 1, "items": {}, "pairing_expectations": []}


def record_signoff(
    root: Path,
    *,
    item_id: str,
    decision: str,
    note: str = "",
    evidence: str = "",
) -> dict[str, Any]:
    tuning_dir = root / TUNING_DIR_REL
    item_report = run_calibration_report(
        root,
        items=[item_id],
        catalog_path=None,
        out_path=tuning_dir / f"signoff_{item_id}.json",
        mode="all",
    )
    entry = item_report.get("items", {}).get(item_id)
    if not isinstance(entry, dict):
        raise SolidifyError(f"无法获取物品 {item_id} 的校准数据")

    signoff_data = _load_or_init_signoff(root)
    signoff_data.setdefault("items", {})[item_id] = {
        "decision": decision,
        "signed_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "env_fingerprint": item_report.get("env_fingerprint", ""),
        "item_fingerprint": entry.get("item_fingerprint", ""),
        "materials": entry.get("materials", {}),
        "note": note,
        "evidence": evidence,
        "metrics": {
            key: entry[key]
            for key in ("baseline", "gameplay", "summary", "samples")
            if key in entry
        },
    }
    _write_json_atomic(root / SIGNOFF_JSON_REL, signoff_data)
    return refresh_signoff_status(root)


def refresh_signoff_status(root: Path) -> dict[str, Any]:
    tuning_dir = root / TUNING_DIR_REL
    live_fp = run_calibration_report(
        root,
        items=None,
        catalog_path=None,
        out_path=tuning_dir / "live_fingerprints.json",
        mode="fingerprints",
    )
    signoff_data = _load_or_init_signoff(root)
    status = evaluate_signoff_status(signoff_data, live_fp)
    # 游戏包只携带判断多体准入的字段。签核备注、证据和本机路径留在工程文档中。
    samples = {}
    for row in status["rows"]:
        item_id = row["item_id"]
        record = signoff_data["items"].get(item_id)
        if row["sample_only"] and isinstance(record, dict):
            samples[item_id] = {
                key: record[key]
                for key in ("decision", "env_fingerprint", "item_fingerprint", "metrics")
                if key in record
            }
    md = render_signoff_markdown(status, signoff_data)
    md_path = root / SIGNOFF_MD_REL
    atomic_write_group({
        root / SAMPLE_SIGNOFFS_REL: json.dumps(samples, ensure_ascii=False, indent=2) + "\n",
        md_path: md,
    })
    return status


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="物理调参固化与影响面分析工具")
    sub = parser.add_subparsers(dest="command", required=True)

    p_impact = sub.add_parser("impact", help="只读分析当前草稿的影响范围")
    p_impact.add_argument("--draft", type=Path, default=None, help="草稿 JSON 路径")

    p_solid = sub.add_parser("solidify", help="固化草稿到 physics_catalog.json 并准备审阅队列")
    p_solid.add_argument("--draft", type=Path, default=None, help="草稿 JSON 路径")
    p_solid.add_argument("--no-report", action="store_true", help="跳过无头 §9 指标对比")
    p_solid.add_argument("--port", type=int, default=8088, help="Web 预览服务端口")
    p_solid.add_argument("--keep-draft", action="store_true", help="固化后保留 draft.json")

    p_report = sub.add_parser("report", help="运行无头 §9 指标采集并打印汇总表")
    p_report.add_argument("--items", default="", help="逗号分隔的物品 ID，默认全部 13+2")
    p_report.add_argument("--mode", default="all", choices=("all", "baseline", "gameplay", "fingerprints"))
    p_report.add_argument("--out", type=Path, default=None, help="输出 JSON 路径")

    p_signoff = sub.add_parser("signoff", help="记录单件物品的人工校准决定并同步签核文档")
    p_signoff.add_argument("item_id", help="物品 ID（如 balloon、mug、hotdog）")
    p_signoff.add_argument("--decision", required=True, choices=("confirmed", "pending", "rejected"))
    p_signoff.add_argument("--note", default="", help="人工体验结论说明")
    p_signoff.add_argument("--evidence", default="", help="录屏或截图路径")

    sub.add_parser("status", help="按当前分层指纹刷新并打印全部物品签核与失效状态")

    args = parser.parse_args(argv)
    root = repo_root()
    try:
        if args.command == "impact":
            draft_file = args.draft if args.draft is not None else (root / TUNING_DIR_REL / DRAFT_NAME)
            before = _read_json(root / CATALOG_REL)
            after, note = _extract_draft_catalog(_read_json(draft_file))
            errors = validate_catalog(after)
            if errors:
                raise SolidifyError("草稿校验未通过：\n- " + "\n- ".join(errors))
            diff = compute_diff(before, after)
            print(json.dumps({"note": note, **diff}, ensure_ascii=False, indent=2))
            return 0
        if args.command == "solidify":
            summary = solidify(
                root,
                draft_path=args.draft,
                run_report=not args.no_report,
                port=args.port,
                keep_draft=args.keep_draft,
            )
            print(json.dumps(summary, ensure_ascii=False, indent=2))
            return 0
        if args.command == "report":
            items = [x.strip() for x in args.items.split(",") if x.strip()] or None
            out = args.out if args.out is not None else (root / TUNING_DIR_REL / "calibration_report.json")
            report = run_calibration_report(root, items=items, catalog_path=None, out_path=out, mode=args.mode)
            print(format_report_markdown(report))
            return 0
        if args.command == "signoff":
            status = record_signoff(
                root,
                item_id=args.item_id,
                decision=args.decision,
                note=args.note,
                evidence=args.evidence,
            )
            print(render_signoff_markdown(status, _load_or_init_signoff(root)))
            return 0
        if args.command == "status":
            status = refresh_signoff_status(root)
            print(render_signoff_markdown(status, _load_or_init_signoff(root)))
            return 0
    except SolidifyError as error:
        print(str(error), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
