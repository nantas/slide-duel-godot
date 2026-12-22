"""气球：饱满的粉色薄膜，底端收成一圈绳结和外翻的气嘴。"""

from __future__ import annotations

from math import radians
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import export, material, revolve, solid_part


# (半径, 高度)。气嘴内凹，结的上下都收紧，薄膜从下端向外鼓起。
NECK = [
    (0.012, -0.172), (0.019, -0.180), (0.024, -0.180), (0.026, -0.176),
    (0.012, -0.162), (0.018, -0.159), (0.018, -0.153), (0.012, -0.149),
]
BODY = [
    (0.044, -0.134), (0.088, -0.108), (0.128, -0.074), (0.155, -0.033),
    (0.165, 0.014), (0.159, 0.064), (0.136, 0.111), (0.098, 0.149),
    (0.052, 0.172), (0, 0.180),
]


def build(parts):
    balloon = revolve(NECK + BODY, 16)
    mesh = solid_part('balloon', balloon, material('balloon', (1.0, 0.40, 0.62), 0.29)).data
    mesh.shade_smooth()
    # 膜面共享法线，扎口的急转处保留硬边。
    mesh.set_sharp_from_angle(angle=radians(32))


if __name__ == '__main__':
    export(build)
