import importlib.util
from pathlib import Path
import unittest
from unittest import mock

from scripts import check_architecture


RUN_AFFECTED_PATH = Path(__file__).parents[2] / "just/check/run-affected-checks.py"
SPEC = importlib.util.spec_from_file_location("run_affected_checks", RUN_AFFECTED_PATH)
run_affected_checks = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
SPEC.loader.exec_module(run_affected_checks)


class CheckRadiusTest(unittest.TestCase):
    def test_architecture_baseline_axes_are_clean(self):
        root = check_architecture.repo_root()
        report = check_architecture.evaluate(root, ("subprocess", "radius", "adr"))
        self.assertEqual(report["total_violations"], 0)

    def test_pre_commit_keeps_unit_paths_matched_and_reports_real_gaps(self):
        rules = [
            {"checks": [("just", "check", "unit")], "files": ["game/**/*.gd"]},
            {"checks": [("just", "check", "scripts")], "files": ["scripts/**/*.py"]},
        ]

        def fake_diff(_comparison, pathspecs=()):
            if not pathspecs:
                return {"game/main.gd", "unknown.bin"}
            joined = " ".join(pathspecs)
            return {"game/main.gd"} if "game/**/*.gd" in joined else set()

        with mock.patch.object(run_affected_checks, "diff_paths", side_effect=fake_diff):
            selected, unmatched = run_affected_checks.select_checks(["--cached"], rules, True)
        self.assertEqual(unmatched, {"unknown.bin"})
        self.assertNotIn(("just", "check", "unit"), selected)


if __name__ == "__main__":
    unittest.main()
