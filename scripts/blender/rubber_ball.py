"""橡胶球：22.5° 等分的八段极截面旋转为十二边低多边形球。"""

from __future__ import annotations

from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from math import cos, pi, sin

from _export_lib import export, material, revolve, solid_part


RADIUS = 0.0815


def build(parts):
    profile = [(RADIUS * sin(pi * i / 8), RADIUS * cos(pi * i / 8)) for i in range(9)]
    profile[0] = (0, RADIUS)
    profile[-1] = (0, -RADIUS)
    ball = revolve(profile, 12)
    solid_part('ball', ball, material('rubber', (0.9765, 0.4510, 0.0863), 0.92))


if __name__ == '__main__':
    export(build)
