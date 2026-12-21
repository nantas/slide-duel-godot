"""橡胶球。经纬切面按 15° 等分，球带由游戏内材质绘制。"""

from __future__ import annotations

from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from math import cos, pi, sin

from _export_lib import export, material, revolve, solid_part


RADIUS = 0.0815
SEGMENTS = 24


def build(parts):
    angles = [2 * pi * i / SEGMENTS for i in range(1, SEGMENTS // 2)]
    profile = [(RADIUS * sin(angle), RADIUS * cos(angle)) for angle in angles]
    ball = revolve([(0, RADIUS), *profile, (0, -RADIUS)], SEGMENTS)
    solid_part('ball', ball, material('rubber', (0.9765, 0.4510, 0.0863), 0.58))


if __name__ == '__main__':
    export(build)
