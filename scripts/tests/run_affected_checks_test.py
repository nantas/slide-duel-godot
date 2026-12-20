import importlib.util
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("run_affected_checks", ROOT / "just/check/run-affected-checks.py")
run_affected_checks = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
SPEC.loader.exec_module(run_affected_checks)


class RunAffectedChecksTest(unittest.TestCase):
    def test_clean_git_environment_removes_all_git_prefixes(self):
        with mock.patch.dict(os.environ, {"GIT_CONFIG_COUNT": "3", "GIT_CONFIG_KEY_0": "x", "GIT_DIR": "bad", "KEEP": "ok"}, clear=True):
            environment = run_affected_checks.clean_git_environment()
        self.assertEqual(environment, {"KEEP": "ok"})

    def test_load_rules_rejects_unknown_recipe(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "rules.json"
            path.write_text(json.dumps([{"checks": ["just check nonexistent"], "files": ["README.md"]}]))
            with mock.patch.object(run_affected_checks, "CONFIG", path):
                with self.assertRaises(ValueError):
                    run_affected_checks.load_rules(staged=False)

    def test_pre_commit_unit_skip_recipe_is_identified(self):
        self.assertEqual(run_affected_checks.check_recipe(("just", "check", "unit")), "unit")


if __name__ == "__main__":
    unittest.main()
