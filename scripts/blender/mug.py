"""马克杯：十二边杯身和带镂空的方形把手，把手嵌入杯壁的部分已切除。"""

from __future__ import annotations

from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import box, export, material, revolve, solid_part


# 外壁、杯口圆角、内壁和杯底的 (半径, 高度) 截面。
BODY = [
    (0, -0.0945), (0.072, -0.0945), (0.075, -0.084), (0.0855, -0.078), (0.0855, 0.090),
    (0.082, 0.0945), (0.070, 0.0945), (0.066, 0.090), (0.066, -0.070), (0.061, -0.077), (0, -0.077),
]


def build(parts):
    cream = material('cream', (0.960784314, 0.941176471, 0.901960784), 0.93)
    body = revolve(BODY, 12)
    slab = box(0.0845, 0.032, 0.10).move(0.11725, 0, 0).bevel('all', 0.006)
    notch = box(0.055, 0.04, 0.052).move(0.1025, 0, 0).bevel('all', 0.004)
    solid_part('body', body, cream)
    solid_part('handle', slab.cut(notch).cut(body), cream)


if __name__ == '__main__':
    export(build)
