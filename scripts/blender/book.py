"""精装书：上下封板与倒角书脊组成钴蓝封皮，内缩书页、燕尾书签和凸起的像素星徽。"""

from __future__ import annotations

from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import box, export, extrude2d, material, solid_part, union


# 15×15 像素五角星轮廓，以像素格为单位，尖端朝书顶（+Y）。
STAR_PIXELS = [
    (-1.5, 7.5), (1.5, 7.5), (1.5, 4.5), (2.5, 4.5), (2.5, 3.5), (3.5, 3.5), (3.5, 2.5), (7.5, 2.5),
    (7.5, -0.5), (5.5, -0.5), (5.5, -1.5), (4.5, -1.5), (4.5, -4.5), (5.5, -4.5), (5.5, -7.5), (2.5, -7.5),
    (2.5, -6.5), (1.5, -6.5), (1.5, -4.5), (-1.5, -4.5), (-1.5, -6.5), (-2.5, -6.5), (-2.5, -7.5), (-5.5, -7.5),
    (-5.5, -4.5), (-4.5, -4.5), (-4.5, -1.5), (-5.5, -1.5), (-5.5, -0.5), (-7.5, -0.5), (-7.5, 2.5), (-3.5, 2.5),
    (-3.5, 3.5), (-2.5, 3.5), (-2.5, 4.5), (-1.5, 4.5),
]
PIXEL = 0.0085
STAR_CENTER = (-0.002, 0.0)
# 书签从下方书口（+X）探出，末端剪出燕尾缺口。
BOOKMARK = [(0.072, -0.090), (0.120, -0.090), (0.109, -0.075), (0.120, -0.060), (0.072, -0.060)]


def board(z):
    return box(0.216, 0.336, 0.008).bevel('all', 0.002).move(-0.006, 0, z)


def build(parts):
    spine = box(0.022, 0.336, 0.046).bevel('all', 0.0065).move(-0.109, 0, -0.001)
    cover = union(board(-0.020), board(0.018), spine)
    pages = box(0.200, 0.320, 0.032).bevel('all', 0.0014).move(-0.006, 0, -0.001)
    bookmark = extrude2d(BOOKMARK, -0.0035, 0.0015)
    outline = [(STAR_CENTER[0] + x * PIXEL, STAR_CENTER[1] + y * PIXEL) for x, y in STAR_PIXELS]
    # 星徽高出封面 2 mm，底部嵌入封板的部分已切除。
    star = extrude2d(outline, 0.0205, 0.0240)
    solid_part('cover', cover, material('cover', (0.231, 0.510, 0.965), 0.92))
    solid_part('pages', pages.cut(cover).cut(bookmark), material('pages', (0.969, 0.945, 0.890), 0.94))
    solid_part('bookmark', bookmark, material('bookmark', (0.937, 0.267, 0.267), 0.92))
    solid_part('star', star.cut(cover), material('star', (0.980, 0.800, 0.082), 0.90))


if __name__ == '__main__':
    export(build)
