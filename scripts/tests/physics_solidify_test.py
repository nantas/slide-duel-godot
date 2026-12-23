import copy
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

from scripts import physics_solidify


class PhysicsSolidifyTest(unittest.TestCase):
    def setUp(self):
        self.repo_root = Path(__file__).resolve().parents[2]
        self.real_catalog = json.loads(
            (self.repo_root / physics_solidify.CATALOG_REL).read_text(encoding="utf-8")
        )

    def test_bare_cli_help_works_without_pythonpath(self):
        environment = os.environ.copy()
        environment.pop("PYTHONPATH", None)
        result = subprocess.run(
            [sys.executable, "-B", "scripts/physics_solidify.py", "--help"],
            cwd=self.repo_root,
            env=environment,
            capture_output=True,
            text=True,
            timeout=60,
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_real_catalog_passes_validation(self):
        errors = physics_solidify.validate_catalog(self.real_catalog)
        self.assertEqual(errors, [])

    def test_validation_rejects_bad_material_and_negative_mass(self):
        broken = copy.deepcopy(self.real_catalog)
        broken["items"]["mug"]["parts"]["mug"]["material_id"] = "nonexistent_mat"
        broken["items"]["soap"]["parts"]["soap"]["mass"] = -0.5
        broken["materials"]["ceramic"]["friction"] = -0.1
        errors = physics_solidify.validate_catalog(broken)
        self.assertGreaterEqual(len(errors), 3)

    def test_validation_rejects_non_dict_catalog_without_raising(self):
        self.assertEqual(physics_solidify.validate_catalog([]), ["catalog 必须是 JSON 对象"])
        self.assertEqual(physics_solidify.validate_catalog("invalid"), ["catalog 必须是 JSON 对象"])

    def test_single_item_edit_only_affects_that_item(self):
        after = copy.deepcopy(self.real_catalog)
        after["items"]["mug"]["parts"]["mug"]["mass"] = 0.52
        diff = physics_solidify.compute_diff(self.real_catalog, after)
        self.assertTrue(diff["has_changes"])
        self.assertEqual(diff["affected_items"], ["mug"])
        self.assertEqual(
            diff["affected_parts"],
            [{"item_id": "mug", "part_id": "mug", "reasons": ["part:mug"]}],
        )

    def test_shared_material_edit_finds_all_affected_items_and_multipart_components(self):
        after = copy.deepcopy(self.real_catalog)
        after["materials"]["foam_plush"]["friction"] = 0.35
        diff = physics_solidify.compute_diff(self.real_catalog, after)
        self.assertEqual(diff["affected_items"], ["hotdog", "poop_plush", "sponge"])
        part_pairs = [(p["item_id"], p["part_id"]) for p in diff["affected_parts"]]
        self.assertIn(("hotdog", "bun"), part_pairs)
        self.assertNotIn(("hotdog", "sausage"), part_pairs)

    def test_multipart_independent_material_reassignment(self):
        after = copy.deepcopy(self.real_catalog)
        after["items"]["nunchaku"]["parts"]["stick_b"]["material_id"] = "metal_hard"
        diff = physics_solidify.compute_diff(self.real_catalog, after)
        self.assertEqual(diff["affected_items"], ["nunchaku"])
        self.assertEqual(
            diff["affected_parts"],
            [{"item_id": "nunchaku", "part_id": "stick_b", "reasons": ["part:stick_b"]}],
        )

    def test_track_surface_edit_affects_all_items(self):
        after = copy.deepcopy(self.real_catalog)
        after["track_surfaces"]["deck"]["friction"] = 0.85
        diff = physics_solidify.compute_diff(self.real_catalog, after)
        self.assertEqual(set(diff["affected_items"]), set(self.real_catalog["items"].keys()))

    def test_solidify_writes_baseline_catalog_and_summary(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            cat_path = root / physics_solidify.CATALOG_REL
            cat_path.parent.mkdir(parents=True, exist_ok=True)
            cat_path.write_text(json.dumps(self.real_catalog, indent=2), encoding="utf-8")

            edited = copy.deepcopy(self.real_catalog)
            edited["materials"]["ceramic"]["friction"] = 0.44
            draft_path = root / physics_solidify.TUNING_DIR_REL / physics_solidify.DRAFT_NAME
            draft_path.parent.mkdir(parents=True, exist_ok=True)
            draft_path.write_text(
                json.dumps({"note": "硬瓷更顺滑", "catalog": edited}, ensure_ascii=False, indent=2),
                encoding="utf-8",
            )

            with mock.patch.object(physics_solidify, "_detect_lan_ip", return_value="192.168.50.12"):
                summary = physics_solidify.solidify(root, run_report=False, port=8099)
            self.assertEqual(summary["status"], "solidified")
            self.assertEqual(summary["affected_items"], ["mug", "piggy_bank"])
            self.assertEqual(
                summary["review_url"],
                "http://127.0.0.1:8099/?case=physics_lab&review=mug,piggy_bank&compare=baseline",
            )
            self.assertEqual(
                summary["review_lan_url"],
                "http://192.168.50.12:8099/?case=physics_lab&review=mug,piggy_bank&compare=baseline",
            )

            # Baseline preserves old value; catalog has new value; draft cleared & archived
            baseline = json.loads(
                (root / physics_solidify.TUNING_DIR_REL / physics_solidify.BASELINE_NAME).read_text(encoding="utf-8")
            )
            new_cat = json.loads(cat_path.read_text(encoding="utf-8"))
            self.assertEqual(baseline["materials"]["ceramic"]["friction"], self.real_catalog["materials"]["ceramic"]["friction"])
            self.assertEqual(new_cat["materials"]["ceramic"]["friction"], 0.44)
            self.assertFalse(draft_path.exists())
            self.assertTrue((root / physics_solidify.TUNING_DIR_REL / physics_solidify.LAST_DRAFT_NAME).is_file())
            summary_on_disk = json.loads(
                (root / physics_solidify.TUNING_DIR_REL / physics_solidify.SUMMARY_NAME).read_text(encoding="utf-8")
            )
            self.assertEqual(summary_on_disk["review_lan_url"], summary["review_lan_url"])

    def test_solidify_no_changes_returns_both_local_and_lan_review_urls(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            cat_path = root / physics_solidify.CATALOG_REL
            cat_path.parent.mkdir(parents=True, exist_ok=True)
            cat_path.write_text(json.dumps(self.real_catalog, indent=2), encoding="utf-8")

            draft_path = root / physics_solidify.TUNING_DIR_REL / physics_solidify.DRAFT_NAME
            draft_path.parent.mkdir(parents=True, exist_ok=True)
            draft_path.write_text(
                json.dumps({"note": "无改动", "catalog": self.real_catalog}, ensure_ascii=False, indent=2),
                encoding="utf-8",
            )

            with mock.patch.object(physics_solidify, "_detect_lan_ip", return_value="10.0.0.42"):
                summary = physics_solidify.solidify(root, run_report=False, port=8099)
            self.assertEqual(summary["status"], "no_changes")
            self.assertEqual(summary["review_url"], "http://127.0.0.1:8099/?case=physics_lab")
            self.assertEqual(summary["review_lan_url"], "http://10.0.0.42:8099/?case=physics_lab")

    def test_validation_rejects_missing_required_track_surfaces(self):
        schema_path = self.repo_root / physics_solidify.SCHEMA_REL
        schema = json.loads(schema_path.read_text(encoding="utf-8"))
        schema.pop("required_track_surfaces", None)
        with mock.patch.object(physics_solidify, "_read_json", return_value=schema):
            errors = physics_solidify.validate_catalog(self.real_catalog)
        self.assertTrue(any("required_track_surfaces" in error for error in errors))

    def test_validation_rejects_zero_membrane_terminal_and_foreign_material_fields(self):
        zero_mem = copy.deepcopy(self.real_catalog)
        zero_mem["items"]["hotdog"]["parts"]["bun"]["membrane"] = {"terminal": 0.0, "lift": 0.0}
        self.assertTrue(
            any("membrane.terminal" in e for e in physics_solidify.validate_catalog(zero_mem))
        )

        leaked = copy.deepcopy(self.real_catalog)
        leaked["materials"]["ceramic"]["gravity_scale"] = 0.5
        self.assertTrue(
            any("不属于共享材质层" in e for e in physics_solidify.validate_catalog(leaked))
        )

    def test_material_switch_between_two_edited_materials_records_both_reasons(self):
        after = copy.deepcopy(self.real_catalog)
        after["materials"]["ceramic"]["friction"] = 0.41
        after["materials"]["metal_hard"]["friction"] = 0.25
        after["items"]["mug"]["parts"]["mug"]["material_id"] = "metal_hard"
        diff = physics_solidify.compute_diff(self.real_catalog, after)
        mug_entry = [p for p in diff["affected_parts"] if p["item_id"] == "mug"][0]
        self.assertIn("material:metal_hard", mug_entry["reasons"])
        self.assertIn("material:ceramic", mug_entry["reasons"])
        self.assertIn("part:mug", mug_entry["reasons"])

    def test_solidify_failure_during_calibration_leaves_catalog_and_draft_untouched(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            cat_path = root / physics_solidify.CATALOG_REL
            cat_path.parent.mkdir(parents=True, exist_ok=True)
            original_text = json.dumps(self.real_catalog, indent=2)
            cat_path.write_text(original_text, encoding="utf-8")

            edited = copy.deepcopy(self.real_catalog)
            edited["materials"]["ceramic"]["friction"] = 0.44
            draft_path = root / physics_solidify.TUNING_DIR_REL / physics_solidify.DRAFT_NAME
            draft_path.parent.mkdir(parents=True, exist_ok=True)
            draft_path.write_text(
                json.dumps({"note": "失败回滚验证", "catalog": edited}, ensure_ascii=False),
                encoding="utf-8",
            )

            with mock.patch.object(
                physics_solidify,
                "run_calibration_report",
                side_effect=physics_solidify.SolidifyError("模拟无头校准失败"),
            ):
                with self.assertRaises(physics_solidify.SolidifyError):
                    physics_solidify.solidify(root, run_report=True, port=8088)

            self.assertEqual(cat_path.read_text(encoding="utf-8"), original_text)
            self.assertTrue(draft_path.is_file())
            self.assertFalse((root / physics_solidify.TUNING_DIR_REL / physics_solidify.SUMMARY_NAME).exists())

    def test_refresh_packs_only_sample_metrics_and_drops_revoked_decisions(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = physics_solidify.SIGNOFF_JSON_REL
            records = json.loads((self.repo_root / source).read_text(encoding="utf-8"))
            target = root / "game/entities/items/sample_signoffs.json"
            samples = {
                key for key, item in self.real_catalog["items"].items() if item.get("sample_only")
            }
            # 从实际目录读取样品标记。指纹与姿态直接取自签核记录。
            with mock.patch.object(physics_solidify, "run_calibration_report", return_value=self.real_catalog):
                physics_solidify._write_json_atomic(root / source, records)
                physics_solidify.refresh_signoff_status(root)
                packaged = json.loads(target.read_text(encoding="utf-8"))
                self.assertEqual(set(packaged), samples.intersection(records["items"]))
                for key, record in packaged.items():
                    self.assertNotIn("note", record)
                    self.assertNotIn("evidence", record)
                    self.assertEqual(record["metrics"], records["items"][key]["metrics"])
                records["items"].clear()
                physics_solidify._write_json_atomic(root / source, records)
                physics_solidify.refresh_signoff_status(root)
                self.assertEqual(json.loads(target.read_text(encoding="utf-8")), {})

    def test_signoff_status_marks_only_affected_items_stale(self):
        signoff_data = {
            "schema_version": 1,
            "items": {
                "balloon": {
                    "decision": "confirmed",
                    "env_fingerprint": "env1",
                    "item_fingerprint": "fp_balloon_v1",
                    "note": "ok",
                },
                "mug": {
                    "decision": "confirmed",
                    "env_fingerprint": "env1",
                    "item_fingerprint": "fp_mug_v1",
                    "note": "ok",
                },
                "hotdog": {
                    "decision": "confirmed",
                    "env_fingerprint": "env1",
                    "item_fingerprint": "fp_hotdog_v1",
                    "note": "sample ok",
                },
            },
        }
        live_after_mug_edit = {
            "env_fingerprint": "env1",
            "catalog_fingerprint": "cat2",
            "items": {
                "balloon": {"display_name": "气球", "sample_only": False, "item_fingerprint": "fp_balloon_v1", "materials": {"balloon": "rubber_bouncy"}},
                "mug": {"display_name": "马克杯", "sample_only": False, "item_fingerprint": "fp_mug_v2", "materials": {"mug": "ceramic"}},
                "hotdog": {"display_name": "热狗", "sample_only": True, "item_fingerprint": "fp_hotdog_v1", "materials": {"bun": "foam_plush", "sausage": "rubber_grip"}},
            },
        }
        status = physics_solidify.evaluate_signoff_status(signoff_data, live_after_mug_edit)
        # Only balloon stays confirmed_formal (hotdog is sample_only, mug is stale)
        self.assertEqual(status["confirmed_formal_ids"], ["balloon"])
        self.assertEqual(status["stale_items"], ["mug"])

        # Changing env_fingerprint marks all confirmed items stale
        live_after_track_edit = copy.deepcopy(live_after_mug_edit)
        live_after_track_edit["env_fingerprint"] = "env2"
        status_env = physics_solidify.evaluate_signoff_status(signoff_data, live_after_track_edit)
        self.assertEqual(status_env["confirmed_formal_ids"], [])
        self.assertEqual(set(status_env["stale_items"]), {"balloon", "mug", "hotdog"})


    def test_calibration_timeout_is_reported_without_writing_catalog(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            with mock.patch.object(
                physics_solidify,
                "run_cmd",
                side_effect=__import__("subprocess").TimeoutExpired(["godot"], 0.01),
            ):
                with self.assertRaises(physics_solidify.SolidifyError):
                    physics_solidify.run_calibration_report(
                        root,
                        items=["mug"],
                        catalog_path=None,
                        out_path=root / "report.json",
                        timeout_sec=0.01,
                    )
            self.assertFalse((root / "report.json").exists())

    def test_atomic_group_rolls_back_when_second_replace_fails(self):
        from scripts._lib.atomic_io import atomic_write_group

        with tempfile.TemporaryDirectory() as tmp:
            first = Path(tmp) / "first.json"
            second = Path(tmp) / "second.json"
            first.write_text("old first", encoding="utf-8")
            second.write_text("old second", encoding="utf-8")
            real_replace = __import__("os").replace
            calls = 0

            def replace_once(source, target):
                nonlocal calls
                calls += 1
                if calls == 2:
                    raise OSError("模拟第二文件替换失败")
                return real_replace(source, target)

            with mock.patch("scripts._lib.atomic_io.os.replace", side_effect=replace_once):
                with self.assertRaises(OSError):
                    atomic_write_group({first: "new first", second: "new second"})
            self.assertEqual(first.read_text(encoding="utf-8"), "old first")
            self.assertEqual(second.read_text(encoding="utf-8"), "old second")

    def test_schema_v2_constraints_validation_and_endpoint_only_diff(self):
        before_3part = copy.deepcopy(self.real_catalog)
        before_3part["items"]["nunchaku"]["parts"]["ring_mid"] = copy.deepcopy(
            before_3part["items"]["nunchaku"]["parts"]["stick_a"]
        )
        v2 = copy.deepcopy(before_3part)
        v2["schema_version"] = 2
        v2["items"]["nunchaku"]["scoring_policy"] = "part"
        v2["items"]["nunchaku"]["scoring_part_id"] = "stick_a"
        v2["items"]["nunchaku"]["constraints"] = [
            {
                "id": "link_a_b",
                "kind": "hinge",
                "part_a": "stick_a",
                "part_b": "stick_b",
                "limits_enabled": True,
                "lower_angle": -0.5,
                "upper_angle": 0.5,
            }
        ]
        self.assertEqual(physics_solidify.validate_catalog(v2), [])

        # Add constraint: only stick_a and stick_b (NOT ring_mid or other items) are affected
        diff_add = physics_solidify.compute_diff(before_3part, v2)
        self.assertEqual(diff_add["affected_items"], ["nunchaku"])
        self.assertEqual(
            diff_add["affected_parts"],
            [
                {"item_id": "nunchaku", "part_id": "stick_a", "reasons": ["constraint:link_a_b"]},
                {"item_id": "nunchaku", "part_id": "stick_b", "reasons": ["constraint:link_a_b"]},
            ],
        )

        # Remove constraint: endpoints from before snapshot are still attributed accurately
        diff_remove = physics_solidify.compute_diff(v2, before_3part)
        self.assertEqual(diff_remove["affected_items"], ["nunchaku"])
        self.assertEqual(
            diff_remove["affected_parts"],
            [
                {"item_id": "nunchaku", "part_id": "stick_a", "reasons": ["constraint:link_a_b"]},
                {"item_id": "nunchaku", "part_id": "stick_b", "reasons": ["constraint:link_a_b"]},
            ],
        )

        # Invalid field / self-loop / unknown scoring_part_id / nested & dual-ceiling errors
        bad = copy.deepcopy(v2)
        bad["items"]["nunchaku"]["scoring_part_id"] = "missing_part"
        bad["items"]["nunchaku"]["motor_settle_policy"] = "bad_policy"
        bad["items"]["nunchaku"]["constraints"][0]["unknown_field"] = 1
        bad["items"]["nunchaku"]["constraints"][0]["part_b"] = "stick_a"
        bad["items"]["nunchaku"]["constraints"][0]["frame_a"] = {"bogus": 1}
        bad["items"]["nunchaku"]["constraints"][0]["angular_actuator"] = {
            "type": "motor",
            "motor_max_force": 10.0,
            "motor_max_torque": 12.0,
        }
        errors = physics_solidify.validate_catalog(bad)
        self.assertGreaterEqual(len(errors), 6)

        # Legacy top-level constraint requires BOTH endpoints in the same item (no cross-item leak)
        shared_before = copy.deepcopy(before_3part)
        shared_before["items"]["hotdog"]["parts"]["stick_a"] = copy.deepcopy(
            shared_before["items"]["hotdog"]["parts"]["bun"]
        )
        shared_after = copy.deepcopy(shared_before)
        shared_after["constraints"] = {
            "top_ab": {"id": "top_ab", "kind": "weld", "part_a": "stick_a", "part_b": "stick_b"}
        }
        diff_top = physics_solidify.compute_diff(shared_before, shared_after)
        self.assertEqual(diff_top["affected_items"], ["nunchaku"])
        self.assertEqual(
            diff_top["affected_parts"],
            [
                {"item_id": "nunchaku", "part_id": "stick_a", "reasons": ["constraint:top_ab"]},
                {"item_id": "nunchaku", "part_id": "stick_b", "reasons": ["constraint:top_ab"]},
            ],
        )

    def test_solidify_survives_lan_detection_failure(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            cat_path = root / physics_solidify.CATALOG_REL
            cat_path.parent.mkdir(parents=True, exist_ok=True)
            cat_path.write_text(json.dumps(self.real_catalog, indent=2), encoding="utf-8")
            draft_path = root / physics_solidify.TUNING_DIR_REL / physics_solidify.DRAFT_NAME
            draft_path.parent.mkdir(parents=True, exist_ok=True)
            draft_path.write_text(
                json.dumps({"note": "探测失败回退", "catalog": self.real_catalog}, ensure_ascii=False),
                encoding="utf-8",
            )
            from scripts import web_preview

            with mock.patch.object(
                web_preview,
                "detect_lan_ip",
                side_effect=subprocess.TimeoutExpired(["ipconfig"], 30),
            ):
                result = physics_solidify.solidify(root, run_report=False, port=8088)
            self.assertEqual(result["status"], "no_changes")
            self.assertEqual(result["review_url"], "http://127.0.0.1:8088/?case=physics_lab")
            self.assertEqual(result["review_lan_url"], "http://127.0.0.1:8088/?case=physics_lab")
