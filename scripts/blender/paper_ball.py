"""纸团：不等宽的折面围住斜褶，三片薄纸角从折缝里翻出来。"""

from __future__ import annotations

from math import cos, radians, sin
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import export, loft, material, solid_part, union


SIZE = (0.175, 0.170, 0.166)
CENTER = (0.0115, 0.0092, 0.0092)
# 沿周向交替排布宽面与窄褶。每褶两边一高一低，褶底折回纸团内部。
PLEATS = [
    # 方位角、半宽角、左棱半径、折深、右棱半径
    (12, 9, 0.078, 0.011, 0.084), (76, 8, 0.086, 0.025, 0.075),
    (158, 13, 0.080, 0.016, 0.087), (230, 8, 0.074, 0.024, 0.085),
    (287, 11, 0.089, 0.024, 0.074), (329, 6, 0.073, 0.017, 0.084),
]
# 截面高度、摊开比例、扭角、偏移和各道褶的收紧程度。
SECTIONS = [
    (-0.076, 0.45, -13, -0.006, 0.004, (0, 0.2, 0, 0.4, 0, 0.1)),
    (-0.044, 0.87, -7, -0.009, 0.005, (0.3, 1, 0.4, 0.9, 0.1, 0.8)),
    (0.008, 1.00, 10, 0.003, -0.007, (1, 0.4, 1, 0.7, 1, 0.5)),
    (0.053, 0.85, -2, 0.006, 0.005, (0.5, 0.2, 0.9, 0.1, 0.8, 0.2)),
    (0.074, 0.41, -18, -0.005, 0.010, (0.1, 0, 0.2, 0, 0.5, 0.1)),
]
# 翻角的根部埋入宽面，尖端留出薄纸边。沿用各面独立的朝向。
FLAPS = [
    ((18, -8, 44), (0.001, -0.011, 0.069)),
    ((75, 30, -16), (-0.024, -0.073, -0.001)),
    ((-75, -47, -54), (0.050, 0.049, -0.011)),
]


def section(z, scale, twist, cx, cy, depths):
    ring = []
    for (angle, width, left, depth, right), pinch in zip(PLEATS, depths):
        valley = min(left, right) - pinch * depth
        for delta, radius in [(-width, left), (0, valley), (width, right)]:
            a = radians(angle + twist + delta)
            ring.append((cx + scale * radius * cos(a), cy + scale * radius * sin(a)))
    return z, ring


def build(parts):
    core = loft([section(*row) for row in SECTIONS])
    # 纸角沿局部 Z 轴从厚根收成薄尖，翻到宽面上再并入纸团。
    def flap_section(z, width, front, back, ridge):
        return z, [(front, -width), (back, -width), (back, width), (front, width), (front - ridge, 0)]

    flap = loft([
        flap_section(-0.038, 0.025, 0.006, 0.026, 0.005),
        flap_section(-0.006, 0.038, -0.006, 0.014, 0.011),
        flap_section(0.038, 0.003, -0.011, -0.008, 0.001),
    ]).rot(0, 90, 0)
    wad = union(core, *(flap.rot(*rotation).move(*offset) for rotation, offset in FLAPS))
    paper = wad.rot(19, -23, -7).fit(SIZE, CENTER)
    solid_part('paper_ball', paper, material('paper', (0.973, 0.980, 0.988), 0.94))


if __name__ == '__main__':
    export(build)
