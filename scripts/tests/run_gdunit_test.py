"""验证 scripts/run-gdunit.sh 的零用例拒绝、退出码保留和参数透传。"""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/run-gdunit.sh"


class RunGdunitTest(unittest.TestCase):
    def run_wrapper(self, mode, suite, *extra_args, godot_script):
        with tempfile.TemporaryDirectory() as directory:
            godot_bin = Path(directory) / "fake_godot"
            args_log = Path(directory) / "args.json"
            godot_bin.write_text(
                "#!/usr/bin/env python3\n"
                "import json, os, sys\n"
                f"args_log = {str(args_log)!r}\n"
                "with open(args_log, 'a', encoding='utf-8') as fh:\n"
                "    fh.write(json.dumps(sys.argv[1:]) + '\\n')\n"
                "if '--import' in sys.argv:\n"
                "    sys.exit(0)\n"
                + godot_script,
                encoding="utf-8",
            )
            godot_bin.chmod(0o755)
            result = subprocess.run(
                ["bash", str(SCRIPT), mode, suite, *extra_args],
                cwd=ROOT,
                env={**os.environ, "GODOT_BIN": str(godot_bin)},
                capture_output=True,
                text=True,
                timeout=10,
            )
            invocations = []
            if args_log.exists():
                invocations = [
                    json.loads(line)
                    for line in args_log.read_text(encoding="utf-8").splitlines()
                    if line.strip()
                ]
        return result, invocations

    def test_rejects_invalid_mode(self):
        result, _ = self.run_wrapper(
            "invalid", "tests/unit/", godot_script="sys.exit(0)\n",
        )
        self.assertEqual(result.returncode, 2)
        self.assertIn("mode 只能是 headless 或 window", result.stderr)

    def test_zero_test_cases_aborted_is_rejected(self):
        result, _ = self.run_wrapper(
            "headless",
            "tests/unit/empty_dir/",
            godot_script="print('No test cases found, abort test run!')\nsys.exit(0)\n",
        )
        self.assertEqual(result.returncode, 1)
        self.assertIn("未发现或未执行任何 gdUnit4 测试用例", result.stderr)

    def test_zero_executed_cases_summary_is_rejected(self):
        result, _ = self.run_wrapper(
            "headless",
            "tests/unit/",
            godot_script="print('Executed test cases : (0/1)')\nsys.exit(0)\n",
        )
        self.assertEqual(result.returncode, 1)
        self.assertIn("未发现或未执行任何 gdUnit4 测试用例", result.stderr)

    def test_zero_executed_cases_after_diagnostic_line_is_rejected(self):
        result, _ = self.run_wrapper(
            "headless",
            "tests/unit/",
            godot_script="print('Executed test cases : (1/1)')\nprint('Executed test cases : (0/1), 1 skipped')\nsys.exit(0)\n",
        )
        self.assertEqual(result.returncode, 1)
        self.assertIn("未发现或未执行任何 gdUnit4 测试用例", result.stderr)

    def test_silent_zero_output_is_rejected(self):
        result, _ = self.run_wrapper(
            "headless",
            "tests/unit/main_test.gd",
            godot_script="sys.exit(0)\n",
        )
        self.assertEqual(result.returncode, 1)
        self.assertIn("未发现或未执行任何 gdUnit4 测试用例", result.stderr)

    def test_explicit_help_or_info_is_preserved(self):
        result, _ = self.run_wrapper(
            "headless",
            "tests/unit/",
            "--info",
            godot_script="print('GdUnit4 version')\nsys.exit(0)\n",
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_preserves_original_nonzero_exit_code(self):
        result, _ = self.run_wrapper(
            "headless",
            "tests/unit/",
            godot_script="print('Test failed!')\nsys.exit(100)\n",
        )
        self.assertEqual(result.returncode, 100)

    def test_passes_through_arguments_and_succeeds_with_cases(self):
        result, invocations = self.run_wrapper(
            "window",
            "res://tests/unit/main_test.gd",
            "-c",
            "my suite",
            "",
            godot_script="print('Executed test cases : (1/1)')\nsys.exit(0)\n",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(invocations), 2)
        self.assertEqual(
            invocations[1],
            ["--path", "game", "-s", "res://addons/gdUnit4/bin/GdUnitCmdTool.gd", "--add", "res://tests/unit/main_test.gd", "-c", "my suite", ""],
        )

    def test_rejects_debugger_and_forced_quit_flags(self):
        for flag in ("-d", "--debug", "--quit", "--quit-after", "--quit-after=1"):
            with self.subTest(flag=flag):
                result, _ = self.run_wrapper(
                    "headless",
                    "tests/unit/",
                    flag,
                    godot_script="sys.exit(0)\n",
                )
                self.assertEqual(result.returncode, 2, result.stderr)
                self.assertTrue(result.stderr.strip())

    def test_forwards_forced_quit_flags_after_double_dash(self):
        result, invocations = self.run_wrapper(
            "headless",
            "tests/unit/main_test.gd",
            "--",
            "-d",
            "--quit-after",
            "1",
            godot_script="print('Executed test cases : (1/1)')\nsys.exit(0)\n",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("-d", invocations[1])
        self.assertIn("--quit-after", invocations[1])

    @unittest.skipIf(shutil.which(os.environ.get("GODOT_BIN", "godot")) is None, "需要真实的 Godot 可执行文件")
    def test_runtime_error_fails_cleanly_without_crash_signal(self):
        reports = ROOT / "game/reports"
        reports.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix="gdunit-err-", dir=reports) as directory:
            tmp_dir = Path(directory)
            suite = tmp_dir / "runtime_error_test.gd"
            suite.write_text(
                "extends GdUnitTestSuite\n"
                "\n"
                "\n"
                "func test_hits_runtime_error() -> void:\n"
                "\tvar d := {}\n"
                "\tvar x = d.missing_key\n"
                "\tassert_that(x).is_not_null()\n",
                encoding="utf-8",
            )
            result = subprocess.run(
                ["bash", str(SCRIPT), "headless", f"reports/{tmp_dir.name}/runtime_error_test.gd"],
                cwd=ROOT,
                capture_output=True,
                text=True,
                timeout=180,
            )
        combined = result.stdout + result.stderr
        self.assertEqual(result.returncode, 100, combined[-2000:])
        self.assertIn("Godot Runtime Error", combined)
        self.assertNotIn("handle_crash", combined)


if __name__ == "__main__":
    unittest.main()
