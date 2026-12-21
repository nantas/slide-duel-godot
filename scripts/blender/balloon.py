"""气球：十二边旋转体，底部收出打结的气嘴。"""

from __future__ import annotations

from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import export, material, revolve, solid_part


# (半径, 高度) 截面，自底部气嘴到顶点。
PROFILE = [
    (0.000, -0.180), (0.024, -0.180), (0.031, -0.173), (0.012, -0.154),
    (0.016, -0.148), (0.011, -0.142), (0.076, -0.107), (0.138, -0.045),
    (0.165, 0.036), (0.138, 0.114), (0.076, 0.161), (0.000, 0.180),
]


def build(parts):
    balloon = revolve(PROFILE, 12)
    solid_part('balloon', balloon, material('balloon', (0.8510, 0.3569, 0.5412), 0.92))


if __name__ == '__main__':
    export(build)
