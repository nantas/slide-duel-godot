"""橡胶球。细分正八面体，三轴的六个极点落在物理球面上。球带由游戏内材质绘制。"""

from __future__ import annotations

from math import pi, sin
from pathlib import Path
import sys

import bmesh

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import Solid, export, material, solid_part


RADIUS = 0.0815


def build(parts):
    # 每条棱四等分。正弦映射让大圆上的弧度等分，避免面片在六个极点附近挤窄。
    mesh = bmesh.new()
    bmesh.ops.create_uvsphere(mesh, u_segments=4, v_segments=2, radius=1)
    bmesh.ops.subdivide_edges(mesh, edges=list(mesh.edges), cuts=3, use_grid_fill=True)
    for vertex in mesh.verts:
        vertex.co = tuple(sin(axis * pi / 2) for axis in vertex.co)
        vertex.co = vertex.co.normalized() * RADIUS
    ball = Solid.from_bmesh(mesh)
    shell = solid_part('ball', ball, material('rubber', (0.9765, 0.4510, 0.0863), 0.58))
    # 让高光沿球面连续滑过，轮廓仍由原来的 128 个三角面决定。
    shell.data.shade_smooth()


if __name__ == '__main__':
    export(build)
