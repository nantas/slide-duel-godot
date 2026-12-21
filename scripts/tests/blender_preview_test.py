"""从正式镜头清单、双轨快照和模型清单验证预演入口。常规检查无需 GPU。"""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
SAMPLES = ROOT / "experimental/duel-opening"
sys.path.insert(0, str(ROOT / "scripts"))
import blender_preview as preview


class PreviewTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name).resolve()
        self.out = self.folder / "output"

    def fail_cli(self, *args, message, out=None):
        result = subprocess.run(
            ["just", "assets", "preview", *args, "--out", out or self.out],
            cwd=ROOT, capture_output=True, text=True, timeout=20,
            env={**os.environ, "BLENDER_BIN": "/no-such-tool/blender"},
        )
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn(message, result.stderr)
        self.assertFalse((self.out / "manifest.json").exists())

    def test_model_and_output_guard(self):
        self.fail_cli("missing", message="未登记")
        self.fail_cli("mug", out=ROOT / "frames", message="仓库外")
        link = self.folder / "checkout"
        link.symlink_to(ROOT, target_is_directory=True)
        self.fail_cli("mug", out=link / "frames", message="仓库外")
        self.out.mkdir()
        old = self.out / "preview.mp4"
        old.write_bytes(b"old")
        self.fail_cli("mug", message="不覆盖旧片")
        self.assertEqual(old.read_bytes(), b"old")

    def test_preflight_validates_the_installed_glb(self):
        for name in ("scripts/blender/mug.py", "scripts/blender/_export_lib.py", "game/assets/duel_assets.json",
                     "game/assets/duel_local/models/mug.glb"):
            path = self.folder / name
            path.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / name, path)
        model = self.folder / "game/assets/duel_local/models/mug.glb"
        model.write_bytes(model.read_bytes()[:100])
        with patch.multiple(preview.assets, ROOT=self.folder, GAME=self.folder / "game",
                            MANIFEST=self.folder / "game/assets/duel_assets.json"):
            with self.assertRaisesRegex(ValueError, "GLB"):
                preview.prepare("mug", None)

    def test_missing_tool_leaves_no_partial_output(self):
        self.fail_cli("hotdog", message="No such file")
        self.assertEqual(list(self.folder.iterdir()), [])

    def test_shared_clock_and_final_scores(self):
        job, inputs = preview.prepare(None, SAMPLES / "race.json")
        self.assertEqual(len(job["shots"]["views"]), 2)
        self.assertEqual(inputs["source_frames"], 460)
        self.assertEqual(len(job["steps"]), 241)
        self.assertEqual([job["steps"][i] for i in (25, 63, 97, 156)], [0, 52, 135, 456])
        self.assertEqual(job["steps"][157:], [459] * 84)
        self.assertEqual([round(n, 1) for n in inputs["last_scores"]], [23.8, 19.5])
        job["shots"]["clock"] = {"mode": "realtime", "release": 1}
        self.assertEqual(preview.sample_steps(job["shots"], job["trace"])[:4], [0, 0, 2, 4])

    def test_anchor_score_is_independent_of_body_origin_and_clamped_to_track(self):
        shots = json.loads((SAMPLES / "race.json").read_bytes())
        trace = json.loads((SAMPLES / "ball.json").read_bytes())
        # DuelBody.telemetry 记录变换后的计分锚点。根节点可偏离锚点或越过计分范围。
        pose = trace["frames"][0][0]
        pose[7] = (pose[2] + 0.025) / 0.25
        path = self.folder / "race.json"
        path.write_text(json.dumps(shots))
        for z, score in ((-0.01, 0), (8.76, 35)):
            with self.subTest(z=z):
                last = trace["frames"][-1][0]
                last[2], last[7] = z, score
                (self.folder / "ball.json").write_text(json.dumps(trace))
                job, inputs = preview.prepare(None, path)
                self.assertEqual(job["trace"]["frames"][0][0][7], pose[7])
                self.assertEqual(inputs["last_scores"][0], score)
        for invalid in (-0.1, 35.1):
            pose[7] = invalid
            with self.assertRaisesRegex(ValueError, "刻度"):
                preview.sample_steps(shots, trace)

    def test_invalid_trajectory_and_camera_overrides(self):
        shots = json.loads((SAMPLES / "race.json").read_bytes())
        path = self.folder / "shots.json"
        path.write_text(json.dumps(shots))
        self.fail_cli("--shots", path, message="ball.json")
        trace = json.loads((SAMPLES / "ball.json").read_bytes())
        trace["frames"][123][0][6] = 7
        (self.folder / "ball.json").write_text(json.dumps(trace))
        self.fail_cli("--shots", path, message="123")
        shots["views"][1]["clock"] = shots["clock"]
        path.write_text(json.dumps(shots))
        self.fail_cli("--shots", path, message="共用")
        shots["views"][0]["name"] = "../escape"
        path.write_text(json.dumps(shots))
        self.fail_cli("--shots", path, message="机位名")

    def test_wrong_blender_version_is_rejected_before_encoding(self):
        record = self.folder / "render.json"
        record.write_text(json.dumps({"blender": "5.3.0"}))
        with self.assertRaisesRegex(ValueError, "5.3.1.*5.3.0"):
            preview.read_timings(record, preview.studio("mug"))

    def test_missing_and_wrong_size_frames(self):
        shots = preview.studio("mug")
        folder = self.folder / "frames/studio"
        folder.mkdir(parents=True)
        with self.assertRaisesRegex(ValueError, "缺帧.*000000"):
            preview.check_frames(self.folder, shots)
        png = ROOT / "game/assets/duel_local/textures/mic_grille.png"
        shutil.copyfile(png, folder / "000000.png")
        with self.assertRaisesRegex(ValueError, "画幅"):
            preview.check_frames(self.folder, shots)

    def test_encoding_failure_cannot_publish(self):
        shots = json.loads((SAMPLES / "warmup.json").read_bytes())
        temp_png = ROOT / "game/assets/duel_local/textures/mic_grille.png"
        with patch.object(preview, "render", side_effect=subprocess.CalledProcessError(1, "ffmpeg")), \
                patch.object(sys, "argv", ["preview", "--shots", str(SAMPLES / "warmup.json"), "--out", str(self.out)]):
            with self.assertRaisesRegex(SystemExit, "ffmpeg"):
                preview.main()
        self.assertFalse(self.out.exists())
        folder = self.folder / "frames" / shots["views"][0]["name"]
        folder.mkdir(parents=True)
        for frame in shots["board"]:
            shutil.copyfile(temp_png, folder / f"{frame:06d}.png")
        with patch.dict(os.environ, PATH=str(self.folder)):
            with self.assertRaisesRegex(FileNotFoundError, "ffmpeg"):
                preview.encode(self.folder, shots)
