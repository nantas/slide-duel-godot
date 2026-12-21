"""离线检查分镜和轨迹，预演视频只随 PR 附件交付。"""

import hashlib
import json
from pathlib import Path
import subprocess
import unittest


SAMPLES = Path(__file__).parents[2] / "experimental/duel-opening"


class OpeningPrevisTest(unittest.TestCase):
    def test_videos_are_not_tracked(self):
        tracked = subprocess.check_output(["git", "ls-files", "-z"], cwd=SAMPLES.parent, timeout=15)
        videos = [p for p in tracked.split(b"\0") if p.lower().endswith((b".mp4", b".mov", b".webm"))]
        self.assertEqual(videos, [], "预演视频请作为 PR 附件上传")

    def test_reviewed_storyboard(self):
        self.assertEqual(
            hashlib.sha256((SAMPLES / "board.jpg").read_bytes()).hexdigest(),
            "b21a1d47b7c123fcb106ba98ec7cecbea14fc4d5eb99e0cba043b0cf960d561b",
        )

    def test_race_samples_match_the_two_films(self):
        trace = json.loads((SAMPLES / "ball.json").read_text(encoding="utf-8"))
        self.assertEqual(trace["ids"], ["rubber_ball", "soap"])
        runtime = SAMPLES.parents[1] / "game/levels/duel/opening_race.json"
        self.assertEqual(json.loads(runtime.read_text(encoding="utf-8")), trace)
        self.assertEqual(trace["fps"], 60)
        self.assertEqual(len(trace["frames"]), 460)
        for step, pair in enumerate(trace["frames"]):
            with self.subTest(step=step):
                self.assertEqual(len(pair), 2)
                for pose in pair:
                    self.assertEqual(len(pose), 8)
                    self.assertAlmostEqual(sum(q * q for q in pose[3:7]), 1, places=5)
                    self.assertAlmostEqual(pose[7], pose[2] / 0.25, places=5)
        self.assertEqual([round(p[7], 1) for p in trace["frames"][-1]], [23.8, 19.5])
