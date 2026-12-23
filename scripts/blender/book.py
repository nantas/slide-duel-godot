"""精装书：两块宽平封板、圆脊、外露燕尾书签和齐平嵌入的黄星。"""

from __future__ import annotations

from math import radians
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import box, export, extrude2d, material, solid_part, union


# 五个短切角让星尖在小尺寸下仍有色块。尖端朝书顶（+Y）。
STAR = [
    (-0.004, 0.070), (0.004, 0.070), (0.023, 0.029), (0.067, 0.023),
    (0.069, 0.016), (0.037, -0.015), (0.045, -0.059), (0.039, -0.064),
    (0, -0.043), (-0.039, -0.064), (-0.045, -0.059), (-0.037, -0.015),
    (-0.069, 0.016), (-0.067, 0.023), (-0.023, 0.029),
]
BOOKMARK = [(0.072, -0.094), (0.120, -0.094), (0.109, -0.075), (0.120, -0.056), (0.072, -0.056)]
FACE_Z = 0.024


def board(z):
    panel = box(0.207, 0.336, 0.008).bevel('vertical', 0.009, 3)
    return panel.bevel('top_rim', 0.002).bevel('bottom_rim', 0.002).move(-0.0015, 0, z)


def build(parts):
    spine = box(0.020, 0.048, 0.336).bevel('vertical', 0.007, 3)
    spine = spine.bevel('top_rim', 0.002).bevel('bottom_rim', 0.002).rot(90, 0, 0).move(-0.110, 0, 0)
    cover = union(board(-0.020), board(0.020), spine)
    pages = box(0.196, 0.320, 0.032).bevel('all', 0.0015).move(-0.002, 0, 0)
    bookmark = extrude2d(BOOKMARK, -0.0025, 0.0025)
    # 星徽和封板共用同一接触面。挖槽后保留整块封底。
    star = extrude2d(STAR, FACE_Z - 0.003, FACE_Z)
    mesh = solid_part('cover', cover.cut(star), material('cover', (0.16, 0.46, 0.96), 0.42)).data
    mesh.shade_smooth()
    mesh.set_sharp_from_angle(angle=radians(35))
    solid_part('pages', pages.cut(bookmark), material('pages', (1.0, 0.952, 0.82), 0.82))
    solid_part('bookmark', bookmark, material('bookmark', (1.0, 0.225, 0.235), 0.62))
    solid_part('star', star, material('star', (1.0, 0.824, 0.105), 0.40))


if __name__ == '__main__':
    export(build)
