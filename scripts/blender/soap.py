"""肥皂：宽平底、圆肩和一枚向右收尖的浅水滴压印。"""

from __future__ import annotations

from math import cos, pi, radians, sin
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import export, loft, material, solid_part


# 高度与从最大外廓向内收进的距离。底沿短，圆肩向上多收一段。
PROFILE = [
    (-0.035, 0.014), (-0.033, 0.007), (-0.028, 0.002), (-0.021, 0),
    (0.011, 0), (0.023, 0.003), (0.032, 0.012), (0.035, 0.023),
]


def outline(inset):
    # 四个圆角共用固定圆心，沿弧每 30° 取一点。
    radius = 0.037 - inset
    corners = [(0.0565, 0.027), (-0.0565, 0.027), (-0.0565, -0.027), (0.0565, -0.027)]
    return [(x + radius * cos(angle), y + radius * sin(angle))
            for i, (x, y) in enumerate(corners)
            for angle in (i * pi / 2 + k * pi / 6 for k in range(4))]


def drop(scale):
    # 左端饱满，右端收窄，俯视时能分辨半圈自旋。
    return [(scale * 0.054 * cos(a), scale * 0.023 * sin(a) * (1 - 0.64 * cos(a)))
            for a in (i * pi / 8 for i in range(16))]


def build(parts):
    body = loft([(z, outline(inset)) for z, inset in PROFILE])
    dish = loft([(0.029, drop(0.78)), (0.036, drop(1.04))])
    mesh = solid_part('soap', body.cut(dish), material('soap', (0.431, 0.906, 0.718), 0.92)).data
    mesh.shade_smooth()
    mesh.set_sharp_from_angle(angle=radians(38))
    # 压印顶边与底边留一笔折光，不让斜壁法线扩散到整个皂面。
    for face in mesh.polygons:
        if face.center.z > 0 and face.normal.z > 0.999:
            face.use_smooth = False


if __name__ == '__main__':
    export(build)
