"""用本地 Git 交付验证资产命令和失败回滚。"""

import hashlib
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
import assets


def sha256(content):
    return hashlib.sha256(content).hexdigest()


class AssetsTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.directory = Path(temporary.name)
        self.root = self.directory / "development worktree"
        self.local = self.root / "game/assets"
        self.local.mkdir(parents=True)
        (self.root / "scripts").mkdir()
        shutil.copy(ROOT / "scripts/assets.py", self.root / "scripts/assets.py")
        shutil.copy(ROOT / "scripts/run-godot.sh", self.root / "scripts/run-godot.sh")
        shutil.copy(ROOT / "justfile", self.root / "justfile")
        shutil.copytree(ROOT / "just", self.root / "just")

        self.repo = self.directory / "asset repository"
        self.repo.mkdir()
        self.git_env = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
        self.env = {
            **self.git_env,
            "GODOT_ASSETS_DIR": str(self.repo),
            "GODOT_BIN": str(self.directory / "fake godot"),
        }
        self.git("init", "--quiet")
        godot = Path(self.env["GODOT_BIN"])
        godot.write_text('#!/bin/sh\nprintf "%s\\n" "$@"\n', encoding="utf-8")
        godot.chmod(0o755)

    def git(self, *args):
        return subprocess.run(
            ["git", "-C", str(self.repo), *args], env=self.git_env, capture_output=True, check=True, text=True, timeout=10,
        ).stdout.strip()

    def delivery(self, version, entries):
        dist = f"dist/{version}"
        files = []
        for target, content in entries.items():
            source = f"originals/{target}"
            original = self.repo / dist / source
            original.parent.mkdir(parents=True, exist_ok=True)
            original.write_bytes(content)
            files.append({"source": source, "target": target, "sha256": sha256(content)})
        self.git("add", "dist")
        self.git("-c", "user.name=Asset Test", "-c", "user.email=asset-test@example.invalid", "commit", "-m", version)
        return {"repository": "fixture", "commit": self.git("rev-parse", "HEAD"), "dist": dist, "files": files}

    def candidate(self, lock):
        path = self.directory / "candidate lock.json"
        path.write_text(json.dumps(lock), encoding="utf-8")
        return path

    def just(self, *args, success=True, asset_repo=True):
        env = self.env.copy()
        if not asset_repo:
            env.pop("GODOT_ASSETS_DIR")
        result = subprocess.run(
            ["just", "assets", *map(str, args)], cwd=self.root, env=env,
            capture_output=True, text=True, timeout=10,
        )
        if success:
            self.assertEqual(result.returncode, 0, result.stderr)
        else:
            self.assertNotEqual(result.returncode, 0, result.stdout)
        return result

    def test_checkout_sync_verify_and_import_use_pinned_bytes(self):
        target = self.local / "textures/sample.svg"
        lock = self.candidate(self.delivery("first", {"textures/sample.svg": b"old bytes\x00\r\n"}))
        self.just("checkout", lock, "--dry-run")
        self.assertEqual(self.just("upgrade", "--help").stdout, self.just("checkout", "--help").stdout)
        self.assertEqual(list(self.local.iterdir()), [])
        self.just("upgrade", lock)
        self.assertEqual(target.read_bytes(), b"old bytes\x00\r\n")
        self.assertEqual((self.local / assets.LOCK).read_bytes(), lock.read_bytes())

        second = self.delivery("second", {"textures/sample.svg": b"new bytes", "notice.txt": b"license"})
        (self.repo / second["dist"] / "originals/textures/sample.svg").write_bytes(b"uncommitted edit")
        self.just("checkout", self.candidate(second))
        self.assertEqual(target.read_bytes(), b"new bytes")
        self.assertEqual((self.local / "notice.txt").read_bytes(), b"license")
        target.unlink()
        self.just("sync", "--dry-run")
        self.assertFalse(target.exists())
        self.just("verify", success=False, asset_repo=False)
        self.just("sync")
        self.assertEqual(target.read_bytes(), b"new bytes")
        self.just("verify", asset_repo=False)
        self.assertEqual(self.just("import", asset_repo=False).stdout.splitlines()[-4:], [
            "--headless", "--path", "game", "--import",
        ])
        target.write_bytes(b"local edit")
        self.assertNotIn("--headless", self.just("import", success=False, asset_repo=False).stdout)

    def test_sync_and_checkout_ignore_development_git_environment(self):
        subprocess.run(["git", "init", "--quiet", str(self.root)], env=self.git_env, check=True, timeout=10)
        index = self.directory / "temporary development index"
        self.env.update(
            GIT_DIR=str(self.root / ".git"), GIT_WORK_TREE=str(self.root),
            GIT_COMMON_DIR=str(self.root / ".git"), GIT_INDEX_FILE=str(index),
            GIT_CONFIG_COUNT="bogus-count",
        )
        lock = self.delivery("first", {"asset.txt": b"from asset repository"})
        self.just("checkout", self.candidate(lock))
        self.local.joinpath("asset.txt").unlink()
        self.just("sync")
        self.assertEqual(self.local.joinpath("asset.txt").read_bytes(), b"from asset repository")
        self.assertFalse(index.exists())

    def test_bad_delivery_and_unowned_files_preserve_worktree(self):
        first = self.delivery("first", {"owned.txt": b"old"})
        self.just("checkout", self.candidate(first))
        active = (self.local / assets.LOCK).read_bytes()
        second = self.delivery("second", {"owned.txt": b"new", "local.txt": b"upstream"})
        self.local.joinpath("local.txt").write_bytes(b"work in progress")
        error = self.just("checkout", self.candidate(second), success=False)
        self.assertIn("本地文件与资产锁冲突：local.txt", error.stderr)
        self.local.joinpath("local.txt").unlink()
        second["files"][1]["sha256"] = "0" * 64
        error = self.just("checkout", self.candidate(second), success=False)
        self.assertIn("交付文件的 SHA-256 不符", error.stderr)
        self.assertEqual((self.local / "owned.txt").read_bytes(), b"old")
        self.assertEqual((self.local / assets.LOCK).read_bytes(), active)
        self.assertFalse((self.local / "local.txt").exists())
        self.assertEqual(list(self.local.glob(".assets-*")), [])

    def test_checkout_rejects_traversal_symlinks_and_implicit_removal(self):
        lock = self.delivery("first", {"nested/owned.txt": b"old"})
        self.local.joinpath("nested").symlink_to(self.directory, target_is_directory=True)
        error = self.just("checkout", self.candidate(lock), success=False)
        self.assertIn("普通目录", error.stderr)
        self.assertFalse((self.directory / "owned.txt").exists())
        self.local.joinpath("nested").unlink()
        self.just("checkout", self.candidate(lock))
        self.assertIn("候选锁移除了", self.just(
            "checkout", self.candidate({**lock, "files": []}), success=False,
        ).stderr)
        lock["files"][0]["target"] = "../escape.txt"
        self.assertIn("相对路径", self.just("checkout", self.candidate(lock), success=False).stderr)
        self.assertEqual((self.local / "nested/owned.txt").read_bytes(), b"old")

    def test_write_failure_restores_replaced_and_new_originals(self):
        stage = self.local / ".stage"
        stage.mkdir()
        target = self.local / "old"
        target.write_bytes(b"old")
        sources = [stage / name for name in ("replace", "create", "missing")]
        for source in sources[:2]:
            source.write_bytes(b"new")
        plan = [("old", sources[0], sha256(b"old")), ("nested/new", sources[1], None), ("missing", sources[2], None)]
        with patch.object(assets, "ASSETS", self.local), self.assertRaises(FileNotFoundError):
            assets.apply_plan(plan, stage)
        self.assertEqual(target.read_bytes(), b"old")
        self.assertFalse((self.local / "nested").exists())


    def test_ctrl_c_after_replacement_restores_complete_previous_state(self):
        stage = self.local / ".stage"
        stage.mkdir()
        target = self.local / "old"
        target.write_bytes(b"old")
        first, second = stage / "create", stage / "replace"
        first.write_bytes(b"created")
        second.write_bytes(b"new")
        replace = os.replace

        def replace_then_interrupt(source, destination):
            replace(source, destination)
            if source == second:
                os.kill(os.getpid(), signal.SIGINT)

        plan = [("nested/new", first, None), ("old", second, sha256(b"old"))]
        with patch.object(assets, "ASSETS", self.local), patch.object(os, "replace", replace_then_interrupt):
            with self.assertRaises(KeyboardInterrupt):
                assets.apply_plan(plan, stage)
        self.assertEqual(target.read_bytes(), b"old")
        self.assertFalse((self.local / "nested").exists())


if __name__ == "__main__":
    unittest.main()
