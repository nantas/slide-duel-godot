"""验证 scripts/run-godot.sh 的崩溃参数拦截、WOFF2 导入门禁和参数透传。"""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/run-godot.sh"

FAKE_GODOT = """#!/usr/bin/env python3
import json, sys
print(json.dumps(sys.argv[1:]))
"""

GUARD_REJECTS = [
    ("--log-file", "/dev/null"),
    ("--log-file", "/dev/stderr"),
    ("--log-file=/dev/null",),
    ("--log-file=/dev/stderr",),
    ("-d",),
    ("--debug",),
]

BOUNDARY_CASES = [
    (["a b", "", "--help"], ["a b", "", "--help"]),
    (["--", "--log-file", "/dev/null"], ["--", "--log-file", "/dev/null"]),
    (["--", "-d"], ["--", "-d"]),
]


class RunGodotTest(unittest.TestCase):
    def run_launcher(self, godot_bin, args, stdin=subprocess.DEVNULL):
        return subprocess.run(
            [str(SCRIPT), *args],
            cwd=ROOT,
            env={**os.environ, "GODOT_BIN": str(godot_bin)},
            stdin=stdin,
            capture_output=True,
            text=True,
            timeout=10,
        )

    def write_fake_godot(self, directory, name="fake_godot"):
        godot_bin = Path(directory) / name
        godot_bin.write_text(FAKE_GODOT, encoding="utf-8")
        godot_bin.chmod(0o755)
        return godot_bin

    def test_rejects_device_log_paths_and_debugger_without_tty(self):
        with tempfile.TemporaryDirectory() as directory:
            godot_bin = self.write_fake_godot(directory)
            for args in GUARD_REJECTS:
                with self.subTest(args=args):
                    result = self.run_launcher(godot_bin, args)
                    self.assertEqual(result.returncode, 2, result.stderr)
                    self.assertTrue(result.stderr.strip(), result.stdout)
                    self.assertEqual(result.stdout.strip(), "")

    def test_allows_regular_log_file_path(self):
        with tempfile.TemporaryDirectory() as directory:
            godot_bin = self.write_fake_godot(directory)
            result = self.run_launcher(godot_bin, ["--log-file", "/tmp/some.log"])
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(json.loads(result.stdout), ["--log-file", "/tmp/some.log"])

    def test_forwards_user_arguments_after_double_dash(self):
        with tempfile.TemporaryDirectory() as directory:
            godot_bin = self.write_fake_godot(directory)
            for user_args, expected in BOUNDARY_CASES:
                with self.subTest(user_args=user_args):
                    result = self.run_launcher(godot_bin, user_args)
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertEqual(json.loads(result.stdout), expected)

    def test_preserves_argument_boundaries_with_spaces_in_godot_bin(self):
        with tempfile.TemporaryDirectory() as directory:
            godot_bin = self.write_fake_godot(directory, "fake godot")
            result = subprocess.run(
                [str(SCRIPT), "a b", "", "--path", "game"],
                cwd=ROOT,
                env={**os.environ, "GODOT_BIN": str(godot_bin)},
                capture_output=True,
                text=True,
                timeout=10,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(json.loads(result.stdout), ["a b", "", "--path", "game"])

    def prepare_project_with_font(self, importer=None):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        repo = Path(directory.name)
        fonts = repo / "fonts"
        fonts.mkdir()
        font = fonts / "test.woff2"
        font.write_bytes(b"wOF2")
        if importer is not None:
            font.with_suffix(".woff2.import").write_text(
                "[remap]\n\n" + f'importer="{importer}"\n', encoding="utf-8"
            )
        return repo, font

    def run_import(self, repo, godot_bin):
        return subprocess.run(
            [str(SCRIPT), "--headless", "--path", str(repo), "--import"],
            cwd=ROOT,
            env={**os.environ, "GODOT_BIN": str(godot_bin)},
            capture_output=True,
            text=True,
            timeout=10,
        )

    def test_import_rejects_unprotected_woff2_fonts(self):
        with tempfile.TemporaryDirectory() as directory:
            godot_bin = self.write_fake_godot(directory)
            cases = [None, "font_data_dynamic"]
            for importer in cases:
                repo, font = self.prepare_project_with_font(importer)
                with self.subTest(importer=importer):
                    result = self.run_import(repo, godot_bin)
                    self.assertEqual(result.returncode, 2, result.stdout)
                    self.assertIn(str(font), result.stderr)
                    self.assertIn('importer="keep"', result.stderr)
                    self.assertEqual(result.stdout.strip(), "")

    def test_import_equals_path_scans_selected_project(self):
        with tempfile.TemporaryDirectory() as directory:
            godot_bin = self.write_fake_godot(directory)
            repo, font = self.prepare_project_with_font()
            result = self.run_launcher(godot_bin, [f"--path={repo}", "--import"])
            self.assertEqual(result.returncode, 2, result.stderr)
            self.assertIn(str(font), result.stderr)
            self.assertEqual(result.stdout, "")

    def test_import_rejects_missing_project_directory(self):
        with tempfile.TemporaryDirectory() as directory:
            godot_bin = self.write_fake_godot(directory)
            result = self.run_launcher(godot_bin, ["--path", str(Path(directory) / "missing"), "--import"])
            self.assertEqual(result.returncode, 2, result.stderr)
            self.assertEqual(result.stdout, "")

    def test_import_defaults_to_current_project(self):
        with tempfile.TemporaryDirectory() as directory:
            godot_bin = self.write_fake_godot(directory)
            result = subprocess.run(
                [str(SCRIPT), "--import"], cwd=ROOT / "game",
                env={**os.environ, "GODOT_BIN": str(godot_bin)},
                capture_output=True, text=True, timeout=10,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(json.loads(result.stdout), ["--import"])
            self.assertNotIn("No such file", result.stderr)

    def test_import_rejects_find_failure(self):
        with tempfile.TemporaryDirectory() as directory:
            godot_bin = self.write_fake_godot(directory)
            fake_find = Path(directory) / "find"
            fake_find.write_text("#!/bin/bash\nexit 1\n", encoding="utf-8")
            fake_find.chmod(0o755)
            result = subprocess.run(
                [str(SCRIPT), "--path", "game", "--import"], cwd=ROOT,
                env={**os.environ, "GODOT_BIN": str(godot_bin), "PATH": f"{directory}:{os.environ['PATH']}"},
                capture_output=True, text=True, timeout=10,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(result.stdout, "")

    def test_import_allows_woff2_with_keep_importer(self):
        with tempfile.TemporaryDirectory() as directory:
            godot_bin = self.write_fake_godot(directory)
            repo, _ = self.prepare_project_with_font("keep")
            result = self.run_import(repo, godot_bin)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(json.loads(result.stdout), ["--headless", "--path", str(repo), "--import"])


if __name__ == "__main__":
    unittest.main()
