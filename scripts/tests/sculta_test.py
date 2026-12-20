"""用真实 Sculta CLI 验证原型模型编译的确定性、门禁和只读校验。"""

import hashlib
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

from scripts import sculta


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/sculta.py"
BLOCK = ROOT / "game/shared/models/prototype_block.sculta"
INTERSECTING = 'units("m")\nbase = box(0.5, 0.5, 0.4, z0=0)\npost = box(0.1, 0.1, 0.6)\n'
FLOATING = (
    'units("m")\na = box(0.3, 0.3, 0.3, z0=0)\nb = box(0.1, 0.1, 0.1) | move(2, 0, 0)\nbase = add(a, b)\n'
)


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run(*command, env=None):
    environment = {**os.environ, "NO_COLOR": "1", **(env or {})}
    return subprocess.run(command, cwd=ROOT, env=environment, capture_output=True, text=True, timeout=60)


class ScultaTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.directory = Path(temporary.name)

    def write(self, name, source):
        path = self.directory / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(source, encoding="utf-8")
        return path

    def test_build_is_deterministic_and_preview_is_valid_png(self):
        first = self.directory / "p1.glb"
        second = self.directory / "p2.glb"
        preview = self.directory / "quad.png"

        via_just = run("just", "assets", "sculta", str(BLOCK), "--out", str(first), "--preview", str(preview))
        self.assertEqual(via_just.returncode, 0, via_just.stderr)
        via_script = run(sys.executable, "-B", str(SCRIPT), "build", str(BLOCK), "--out", str(second))
        self.assertEqual(via_script.returncode, 0, via_script.stderr)

        self.assertEqual(sha256(first), sha256(second))
        self.assertIn(sha256(first), via_just.stdout)
        self.assertIn(str(preview), via_just.stdout)
        content = first.read_bytes()
        self.assertTrue(content.startswith(b"glTF"))
        image = preview.read_bytes()
        self.assertEqual(image[:8], b"\x89PNG\r\n\x1a\n")
        self.assertEqual(struct.unpack(">II", image[16:24]), (512, 512))
        self.assertEqual(self.directory.joinpath("prototype_block.glb").exists(), False)
        self.assertEqual(sorted(p.name for p in self.directory.iterdir()), ["p1.glb", "p2.glb", "quad.png"])

    def test_gate_rejects_invalid_assemblies_without_writing_output(self):
        cases = (("intersect.sculta", INTERSECTING, "PART_INTERSECTION"), ("floating.sculta", FLOATING, "FLOATING_SHELL"))
        for name, source, code in cases:
            with self.subTest(code=code):
                path = self.write(name, source)
                target = self.directory / f"{path.stem}.glb"
                build = run(sys.executable, "-B", str(SCRIPT), "build", str(path), "--out", str(target))
                self.assertNotEqual(build.returncode, 0)
                self.assertIn(code, build.stderr)
                self.assertFalse(target.exists())

                target.write_bytes(b"existing")
                build = run(sys.executable, "-B", str(SCRIPT), "build", str(path), "--out", str(target))
                self.assertNotEqual(build.returncode, 0)
                self.assertIn(code, build.stderr)
                self.assertEqual(target.read_bytes(), b"existing")

                check = run("just", "check", "sculta", str(path))
                self.assertNotEqual(check.returncode, 0)
                self.assertIn(code, check.stderr)
                self.assertIn("1 个未通过", check.stdout)

    def test_check_passes_prototype_block(self):
        passed = run("just", "check", "sculta", str(BLOCK.parent))
        self.assertEqual(passed.returncode, 0, passed.stderr)
        self.assertIn("已通过：game/shared/models/prototype_block.sculta", passed.stdout)
        self.assertEqual(passed.stdout.count("已通过："), 1)

    def test_check_skips_engine_directories(self):
        scanned = self.directory / "models"
        self.write("models/block.sculta", BLOCK.read_text(encoding="utf-8"))
        for skipped in (".godot", "addons", "reports"):
            self.write(f"{skipped}/broken.sculta", INTERSECTING)
        check = run("just", "check", "sculta", str(self.directory))
        self.assertEqual(check.returncode, 0, check.stderr)
        self.assertIn("已通过：", check.stdout)
        self.assertNotIn("broken.sculta", check.stdout)
        self.assertEqual(check.stdout.count("已通过："), 1)
        self.assertIn("已校验 1 个 .sculta 文件，0 个未通过。", check.stdout)

    def test_build_rejects_directory_targets_without_writing_outputs(self):
        target = self.directory / "block.glb"
        preview = self.directory / "preview.png"
        preview.mkdir()
        build = run(sys.executable, "-B", str(SCRIPT), "build", str(BLOCK), "--out", str(target), "--preview", str(preview))
        self.assertNotEqual(build.returncode, 0)
        self.assertIn(str(preview), build.stderr)
        self.assertIn("须为普通文件", build.stderr)
        self.assertFalse(target.exists())
        self.assertEqual([p.name for p in self.directory.iterdir()], ["preview.png"])

    def test_run_sculta_converts_timeout_to_sculta_error(self):
        timeout = subprocess.TimeoutExpired(cmd=["sculta", "eval"], timeout=60)
        with mock.patch.object(subprocess, "run", side_effect=timeout):
            with self.assertRaisesRegex(sculta.ScultaError, "Sculta 命令执行超时"):
                sculta.run_sculta(["eval"])

    def test_check_without_sources_returns_zero(self):
        empty = self.directory / "empty"
        empty.mkdir()
        check = run("just", "check", "sculta", str(empty))
        self.assertEqual(check.returncode, 0, check.stderr)
        self.assertIn("没有找到 .sculta 文件", check.stdout)


    def test_missing_cli_reports_the_configured_path(self):
        check = run("just", "check", "sculta", str(BLOCK), env={"SCULTA_BIN": "/missing-test/sculta"})
        self.assertNotEqual(check.returncode, 0)
        self.assertIn("/missing-test/sculta", check.stderr)
        self.assertIn("SCULTA_BIN", check.stderr)


if __name__ == "__main__":
    unittest.main()
