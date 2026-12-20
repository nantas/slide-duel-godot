"""验证项目帮助和 Godot 参数透传的公开入口。"""

import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]


class JustHelpTest(unittest.TestCase):
    def run_just(self, *args, godot_bin="/missing-test-godot"):
        return subprocess.run(
            ["just", *args],
            cwd=ROOT,
            env={**os.environ, "GODOT_BIN": str(godot_bin), "NO_COLOR": "1"},
            capture_output=True,
            text=True,
            timeout=10,
        )

    def test_help_flags_match_project_help(self):
        commands = (
            ("help",), ("init",), ("import",), ("play",), ("fmt",),
            *(("check", name) for name in ("fmt", "lint", "unit", "replay", "unit-review", "affected", "assets", "punctuation", "scripts", "pre-commit", "sculta", "blender", "architecture", "calibration", "solidify", "all")),
            *(("assets", name) for name in ("sync", "checkout", "verify", "import", "sculta", "blender", "blender-all")),
            ("preview", "up"), ("preview", "build"), ("preview", "serve"), ("preview", "status"), ("preview", "stop"),
            *(("wt", name) for name in ("add", "list", "path", "remove", "test")),
        )
        for command in commands:
            with self.subTest(command=command):
                expected = self.run_just("help", *command)
                self.assertEqual(expected.returncode, 0, expected.stderr)
                self.assertIn(f"Usage: just {' '.join(command)}", expected.stdout)
                self.assertLessEqual(expected.stdout.count("[OPTIONS]"), 1)
                for flag in ("-h", "--help"):
                    actual = self.run_just(*command, flag)
                    self.assertEqual(actual.returncode, 0, actual.stderr)
                    self.assertEqual(actual.stdout, expected.stdout)

    def test_help_shows_metadata_and_group_specific_recovery(self):
        help_result = self.run_just("help", "wt", "add")
        self.assertEqual(help_result.returncode, 0, help_result.stderr)
        self.assertIn("Usage: just wt add <name> [branch]", help_result.stdout)
        self.assertLess(help_result.stdout.index("<name>  "), help_result.stdout.index("[branch]  "))
        self.assertIn("Options:", help_result.stdout)
        self.assertNotIn("\x1b", help_result.stdout)

        invalid = self.run_just("help", "wt", "missing")
        self.assertNotEqual(invalid.returncode, 0)
        self.assertIn("See `just help wt`.", invalid.stderr)

    def test_play_forwards_argument_boundaries_and_empty_arguments(self):
        with tempfile.TemporaryDirectory() as directory:
            godot_bin = Path(directory) / "fake godot"
            godot_bin.write_text(
                "#!/usr/bin/env python3\nimport json, sys\nprint(json.dumps(sys.argv[1:]))\n",
                encoding="utf-8",
            )
            godot_bin.chmod(0o755)
            result = self.run_just("play", "--", "a b", "", "--help", godot_bin=godot_bin)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout), ["--path", "game", "--", "a b", "", "--help"])
