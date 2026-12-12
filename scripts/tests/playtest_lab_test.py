"""验证 Playtest 生产取证与严格证据校验（真实 capture -> verify 输出与变异正反例）。"""

from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
import zlib


ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
import playtest_lab


def make_png(
    width: int,
    height: int,
    *,
    solid: bool = False,
    all_transparent: bool = False,
    color_type: int = 6,
    interlace: int = 0,
) -> bytes:
    rows = []
    for y in range(height):
        row = bytearray([0])
        for x in range(width):
            if color_type == 0:
                row.append(128 if solid else ((x + y) & 0xFF))
            elif color_type == 2:
                if solid:
                    row.extend((30, 36, 48))
                else:
                    row.extend(((x * 37) & 0xFF, (y * 53) & 0xFF, ((x + y) * 19) & 0xFF))
            else:
                alpha = 0 if all_transparent else 255
                if solid:
                    row.extend((30, 36, 48, alpha))
                else:
                    row.extend(((x * 37) & 0xFF, (y * 53) & 0xFF, ((x + y) * 19) & 0xFF, alpha))
        rows.append(bytes(row))
    raw = b"".join(rows)

    def chunk(tag: bytes, payload: bytes) -> bytes:
        crc = zlib.crc32(tag + payload) & 0xFFFFFFFF
        return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, color_type, 0, 0, interlace)
    idat = zlib.compress(raw)
    return playtest_lab.PNG_SIGNATURE + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")


FAKE_GODOT_SCRIPT = '''#!/usr/bin/env python3
import hashlib
import json
import struct
import sys
import zlib
from pathlib import Path

if sys.argv[1:] == ["--version"]:
    print("4.7.1.stable.test")
    sys.exit(0)

args = sys.argv[1:]
user_args = args[args.index("--") + 1:] if "--" in args else []
opts = {}
i = 0
auto = False
while i < len(user_args):
    a = user_args[i]
    if a in ("--capture-dir", "--run-id", "--seed") and i + 1 < len(user_args):
        opts[a] = user_args[i + 1]
        i += 2
    elif a == "--auto":
        auto = True
        i += 1
    else:
        i += 1

cap_dir = Path(opts["--capture-dir"])
w, h = 1280, 720
row = bytearray([0])
for x in range(w):
    row.extend(((x * 37) & 0xFF, 64, 128, 255))
raw = bytes(row) * h

def chunk(tag, payload):
    crc = zlib.crc32(tag + payload) & 0xFFFFFFFF
    return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", crc)

png = (
    b"\\x89PNG\\r\\n\\x1a\\n"
    + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
    + chunk(b"IDAT", zlib.compress(raw))
    + chunk(b"IEND", b"")
)
(cap_dir / "screenshot_01.png").write_bytes(png)

manifest = {
    "run_id": opts["--run-id"],
    "scene": "smoke",
    "seed": int(opts["--seed"]),
    "mode": "auto" if auto else "interactive",
    "viewport": [w, h],
    "godot_version": "4.7.1-stable (test)",
    "step_count": 2,
    "inputs": [
        {"action": "auto_step_1", "step": 1},
        {"action": "auto_step_2", "step": 2},
    ],
    "screenshots": ["screenshot_01.png"],
    "screenshot_hashes": {"screenshot_01.png": hashlib.sha256(png).hexdigest()},
    "status": "passed",
}
(cap_dir / "godot_run.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
print("fake godot ok")
'''


class PlaytestLabTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.repo = Path(temporary.name)

        (self.repo / "scripts").mkdir(parents=True)
        (self.repo / "game" / "playtests").mkdir(parents=True)
        shutil.copy(ROOT / "justfile", self.repo / "justfile")
        shutil.copytree(ROOT / "just", self.repo / "just")
        shutil.copy(ROOT / "scripts" / "playtest_lab.py", self.repo / "scripts" / "playtest_lab.py")
        shutil.copy(ROOT / "scripts" / "run-godot.sh", self.repo / "scripts" / "run-godot.sh")
        shutil.copy(ROOT / "game" / "playtests" / "smoke_playtest.tscn", self.repo / "game" / "playtests" / "smoke_playtest.tscn")
        (self.repo / ".gitignore").write_text("/game/reports/\n", encoding="utf-8")

        self.env = {
            **{key: value for key, value in os.environ.items() if not key.startswith("GIT_")},
            "NO_COLOR": "1",
        }
        subprocess.run(["git", "init", "--quiet"], cwd=self.repo, env=self.env, check=True)
        subprocess.run(["git", "config", "user.email", "test@example.com"], cwd=self.repo, env=self.env, check=True)
        subprocess.run(["git", "config", "user.name", "Test"], cwd=self.repo, env=self.env, check=True)
        subprocess.run(["git", "add", "."], cwd=self.repo, env=self.env, check=True)
        subprocess.run(["git", "commit", "--quiet", "-m", "init"], cwd=self.repo, env=self.env, check=True)

        self.fake_godot = self.repo / "fake_godot"
        self.fake_godot.write_text(FAKE_GODOT_SCRIPT, encoding="utf-8")
        self.fake_godot.chmod(0o755)

    def run_lab(self, *args: str) -> subprocess.CompletedProcess:
        return subprocess.run(
            ["just", "lab", *args],
            cwd=self.repo,
            env={**self.env, "GODOT_BIN": str(self.fake_godot)},
            capture_output=True,
            text=True,
            timeout=20,
        )

    def capture_baseline(self, out_dir: Path | None = None, seed: str = "123") -> Path:
        args = ["capture", "smoke", "--seed", seed]
        if out_dir is not None:
            args.extend(["--out-dir", str(out_dir)])
        res = self.run_lab(*args)
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
        for line in res.stdout.splitlines():
            if line.startswith("证据目录："):
                return Path(line.split("：", 1)[1].strip())
        self.fail(f"未输出证据目录：{res.stdout}")

    def test_production_capture_and_verify_pass(self):
        ev_dir = self.capture_baseline()
        res = self.run_lab("verify", str(ev_dir))
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("human_review=pending", res.stdout)
        self.assertTrue((ev_dir / "godot_run.json").is_file())
        self.assertTrue((ev_dir / "human_review.json").is_file())
        self.assertTrue((ev_dir / ".gdignore").is_file())

    def test_rejects_reusing_out_dir(self):
        out_dir = self.repo / "game" / "reports" / "custom-out"
        self.capture_baseline(out_dir=out_dir, seed="123")
        orig = (out_dir / "evidence.json").read_bytes()
        rerun = self.run_lab("capture", "smoke", "--seed", "789", "--out-dir", str(out_dir))
        self.assertNotEqual(rerun.returncode, 0)
        self.assertIn("拒绝覆盖", rerun.stderr)
        self.assertEqual((out_dir / "evidence.json").read_bytes(), orig)

    def test_rejects_reserved_passthrough_flags(self):
        res = self.run_lab("capture", "smoke", "--seed", "123", "--", "--seed", "456")
        self.assertEqual(res.returncode, 2)
        self.assertIn("禁止通过透传参数覆盖保留参数", res.stderr)

    def test_rejects_missing_required_fields_and_mismatched_godot_run(self):
        ev_dir = self.capture_baseline()
        ev_path = ev_dir / "evidence.json"
        orig = ev_path.read_bytes()

        for field in ("scene", "seed", "mode", "viewport", "human_review", "extra_args"):
            data = json.loads(orig)
            data.pop(field)
            ev_path.write_text(json.dumps(data), encoding="utf-8")
            res = self.run_lab("verify", str(ev_dir))
            self.assertEqual(res.returncode, 1, f"expected failure when {field} removed")

        ev_path.write_bytes(orig)
        gr_path = ev_dir / "godot_run.json"
        gr_orig = gr_path.read_bytes()
        gr_data = json.loads(gr_orig)
        gr_data["seed"] = 999
        gr_path.write_text(json.dumps(gr_data), encoding="utf-8")
        res = self.run_lab("verify", str(ev_dir))
        self.assertEqual(res.returncode, 1)
        self.assertIn("godot_run.json", res.stderr)

        gr_path.write_bytes(gr_orig)
        for bad_raw in (b"[]\n", b"null\n", b"\xff\xfe"):
            gr_path.write_bytes(bad_raw)
            data = json.loads(orig)
            data["godot_run_sha256"] = hashlib.sha256(bad_raw).hexdigest()
            ev_path.write_text(json.dumps(data), encoding="utf-8")
            res = self.run_lab("verify", str(ev_dir))
            self.assertEqual(res.returncode, 1)
            self.assertNotIn("Traceback", res.stderr)

        gr_path.write_bytes(gr_orig)
        for key, val, expected_msg in (
            ("status", "failed", "运行未通过"),
            ("godot_version", "4.6.0.stable", "Godot 版本不匹配"),
            ("engine_version_string", "4.6.0-stable", "引擎版本与清单不一致"),
            ("inputs", [{}], "操作输入记录"),
        ):
            data = json.loads(orig)
            data[key] = val
            if key == "inputs":
                gr_mod = json.loads(gr_orig)
                gr_mod["inputs"] = val
                gr_path.write_bytes(json.dumps(gr_mod).encode("utf-8"))
                data["godot_run_sha256"] = hashlib.sha256(gr_path.read_bytes()).hexdigest()
            ev_path.write_text(json.dumps(data), encoding="utf-8")
            res = self.run_lab("verify", str(ev_dir))
            self.assertEqual(res.returncode, 1)
            self.assertIn(expected_msg, res.stderr)
            gr_path.write_bytes(gr_orig)

    def test_rejects_non_pending_human_review(self):
        ev_dir = self.capture_baseline()
        hr_path = ev_dir / "human_review.json"
        hr_data = json.loads(hr_path.read_text(encoding="utf-8"))
        hr_data["status"] = "approved"
        hr_path.write_text(json.dumps(hr_data), encoding="utf-8")
        res = self.run_lab("verify", str(ev_dir))
        self.assertEqual(res.returncode, 1)
        self.assertIn("human_review.json", res.stderr)

    def test_rejects_blank_corrupted_and_unsupported_png_formats(self):
        ev_dir = self.capture_baseline()
        ev_path = ev_dir / "evidence.json"
        shot_path = ev_dir / "screenshot_01.png"

        for label, payload, expected_msg in (
            ("solid", make_png(1280, 720, solid=True), "空白或纯色"),
            ("all_transparent", make_png(1280, 720, all_transparent=True), "全透明空白"),
            ("corrupt", b"not a png", "无效的 PNG"),
            ("grayscale", make_png(1280, 720, color_type=0), "不支持的 PNG"),
            ("interlaced", make_png(1280, 720, interlace=1), "不支持的 PNG"),
            ("wrong_size", make_png(8, 8, solid=False), "截图尺寸与视口不符"),
        ):
            shot_path.write_bytes(payload)
            data = json.loads(ev_path.read_text(encoding="utf-8"))
            data["screenshots"][0]["sha256"] = hashlib.sha256(payload).hexdigest()
            ev_path.write_text(json.dumps(data), encoding="utf-8")
            res = self.run_lab("verify", str(ev_dir))
            self.assertEqual(res.returncode, 1, f"expected failure for {label}")
            self.assertIn(expected_msg, res.stderr)

    def test_rejects_empty_log_header_mismatch_and_list_evidence(self):
        ev_dir = self.capture_baseline()
        ev_path = ev_dir / "evidence.json"
        orig_ev = ev_path.read_bytes()
        log_path = ev_dir / "run.log"
        orig_log = log_path.read_bytes()

        log_path.write_text("", encoding="utf-8")
        res_empty = self.run_lab("verify", str(ev_dir))
        self.assertEqual(res_empty.returncode, 1)
        self.assertIn("运行日志为空", res_empty.stderr)

        log_path.write_bytes(orig_log)
        bad_header_log = orig_log.decode("utf-8").replace("tree=", "tree=deadbeef", 1).encode("utf-8")
        log_path.write_bytes(bad_header_log)
        data = json.loads(orig_ev)
        data["log"]["sha256"] = hashlib.sha256(bad_header_log).hexdigest()
        data["log"]["bytes"] = len(bad_header_log)
        ev_path.write_text(json.dumps(data), encoding="utf-8")
        res_hdr = self.run_lab("verify", str(ev_dir))
        self.assertEqual(res_hdr.returncode, 1)
        self.assertIn("首行元信息", res_hdr.stderr)

        log_path.write_bytes(orig_log)
        header_only = "\n".join(
            line for line in orig_log.decode("utf-8").splitlines()
            if line.startswith("[playtest_lab]")
        ) + "\n"
        log_path.write_text(header_only, encoding="utf-8")
        data = json.loads(orig_ev)
        data["log"]["sha256"] = hashlib.sha256(log_path.read_bytes()).hexdigest()
        data["log"]["bytes"] = log_path.stat().st_size
        ev_path.write_text(json.dumps(data), encoding="utf-8")
        res = self.run_lab("verify", str(ev_dir))
        self.assertEqual(res.returncode, 1)
        self.assertIn("缺少当次进程实际输出", res.stderr)

        for bad_ev in (b"[]\n", b"\xff\xfe"):
            ev_path.write_bytes(bad_ev)
            res_list = self.run_lab("verify", str(ev_dir))
            self.assertEqual(res_list.returncode, 1)
            self.assertNotIn("Traceback", res_list.stderr)

    def test_rejects_untracked_runtime_code_and_worktree_drift(self):
        ev_dir = self.capture_baseline()
        tracked_scene = self.repo / "game" / "playtests" / "smoke_playtest.tscn"
        tracked_scene.write_text(tracked_scene.read_text(encoding="utf-8") + "\n", encoding="utf-8")
        res_tracked = self.run_lab("verify", str(ev_dir))
        self.assertEqual(res_tracked.returncode, 1)
        self.assertIn("证据已过期", res_tracked.stderr)

        subprocess.run(["git", "checkout", "--", "game/playtests/smoke_playtest.tscn"], cwd=self.repo, env=self.env, check=True)
        untracked = self.repo / "game" / "untracked_runtime.gd"
        untracked.write_text("extends Node\n", encoding="utf-8")
        res = self.run_lab("verify", str(ev_dir))
        self.assertEqual(res.returncode, 1)
        self.assertIn("未跟踪运行时代码", res.stderr)

    def test_hook_git_env_does_not_leak_into_outer_repo(self):
        with tempfile.TemporaryDirectory() as outer_dir:
            outer = Path(outer_dir)
            clean_env = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
            subprocess.run(["git", "init", "--quiet"], cwd=outer, env=clean_env, check=True)
            subprocess.run(["git", "config", "user.email", "outer@example.com"], cwd=outer, env=clean_env, check=True)
            subprocess.run(["git", "config", "user.name", "Outer"], cwd=outer, env=clean_env, check=True)
            (outer / "outer.txt").write_text("outer\n", encoding="utf-8")
            subprocess.run(["git", "add", "outer.txt"], cwd=outer, env=clean_env, check=True)
            subprocess.run(["git", "commit", "--quiet", "-m", "outer init"], cwd=outer, env=clean_env, check=True)

            before_head = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=outer, env=clean_env, text=True).strip()
            before_tree = subprocess.check_output(["git", "write-tree"], cwd=outer, env=clean_env, text=True).strip()
            before_cfg = subprocess.check_output(["git", "config", "--local", "--list"], cwd=outer, env=clean_env, text=True)

            hook_env = {
                **clean_env,
                "GIT_DIR": str(outer / ".git"),
                "GIT_WORK_TREE": str(outer),
                "GIT_INDEX_FILE": str(outer / ".git" / "index"),
            }
            res = subprocess.run(
                [
                    sys.executable,
                    "-B",
                    "-m",
                    "unittest",
                    "scripts.tests.assets_test.AssetsTest.test_checkout_sync_verify_and_import_use_pinned_bytes",
                    "scripts.tests.playtest_lab_test.PlaytestLabTest.test_production_capture_and_verify_pass",
                ],
                cwd=ROOT,
                env=hook_env,
                capture_output=True,
                text=True,
                timeout=30,
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            self.assertEqual(
                subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=outer, env=clean_env, text=True).strip(),
                before_head,
            )
            self.assertEqual(
                subprocess.check_output(["git", "write-tree"], cwd=outer, env=clean_env, text=True).strip(),
                before_tree,
            )
            self.assertEqual(
                subprocess.check_output(["git", "config", "--local", "--list"], cwd=outer, env=clean_env, text=True),
                before_cfg,
            )


if __name__ == "__main__":
    unittest.main()
