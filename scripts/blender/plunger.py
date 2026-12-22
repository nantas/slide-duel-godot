"""马桶搋子：厚壁吸盘下翻出软唇，窄木柄在握持端收圆。"""

from __future__ import annotations

from math import radians
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import export, material, revolve, solid_part


# 从吸盘内顶沿内壁走到底部的密封圈，再经外翻唇、鼓肩回到木柄插座。
CUP = [
    (0, -0.134), (0.027, -0.134), (0.051, -0.145), (0.068, -0.163),
    (0.076, -0.183), (0.079, -0.203), (0.082, -0.210), (0.090, -0.210),
    (0.094, -0.207), (0.095, -0.201), (0.095, -0.193), (0.092, -0.188),
    (0.084, -0.185), (0.084, -0.175), (0.079, -0.156), (0.067, -0.139),
    (0.051, -0.128), (0.033, -0.122), (0.030, -0.117), (0.030, -0.100),
    (0.026, -0.095), (0, -0.095),
]
HANDLE = [
    (0, -0.109), (0.015, -0.109), (0.015, 0.162), (0.017, 0.184),
    (0.017, 0.197), (0.015, 0.204), (0.010, 0.209), (0.005, 0.210), (0, 0.210),
]


def build(parts):
    cup = revolve(CUP, 16)
    rubber = solid_part('rubber_cup', cup, material('rubber_cup', (0.62, 0.27, 0.16), 0.88)).data
    rubber.shade_smooth()
    # 唇边、颈部转折保留折线，鼓肩与杯壁沿圆周柔化。
    rubber.set_sharp_from_angle(angle=radians(36))
    handle = revolve(HANDLE, 12).cut(cup)
    wood = solid_part('handle', handle, material('handle', (0.89, 0.78, 0.60), 0.91)).data
    wood.shade_smooth()
    wood.set_sharp_from_angle(angle=radians(40))


if __name__ == '__main__':
    export(build)
