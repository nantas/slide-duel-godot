"""马克杯：宽平底、十二边杯壁和外伸的圆角方柄。"""

from __future__ import annotations

from math import radians
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import box, export, material, revolve, solid_part


# 外壁、杯口圆角、内壁和杯底的 (半径, 高度) 截面。
BODY = [
    (0, -0.0945), (0.076, -0.0945), (0.079, -0.091), (0.079, -0.086),
    (0.0855, -0.079), (0.0855, 0.089), (0.081, 0.0945), (0.071, 0.0945),
    (0.067, 0.089), (0.067, -0.065), (0.058, -0.075), (0, -0.075),
]


# 从杯轴量到握柄外缘。根部仍嵌入杯壁，握孔与外弧分别收进 2 mm 和 3.5 mm。
GRIP_REACH = 0.156
GRIP_ROOT = 0.0705


def build(parts):
    cream = material('cream', (1.0, 0.943, 0.82), 0.30)
    body = revolve(BODY, 12)
    # 把手中间留透空，横放时能认出先磕地的外弧。
    slab = box(GRIP_REACH - GRIP_ROOT, 0.100, 0.032).bevel('vertical', 0.034, 3)
    slab = slab.bevel('top_rim', 0.005).bevel('bottom_rim', 0.005)
    slab = slab.rot(90, 0, 0).move((GRIP_REACH + GRIP_ROOT) / 2, 0, 0)
    notch = box(0.080, 0.058, 0.044).bevel('vertical', 0.018, 3).rot(90, 0, 0).move(0.093, 0, 0)
    for name, shape in [('body', body), ('handle', slab.cut(notch).cut(body))]:
        mesh = solid_part(name, shape, cream).data
        mesh.shade_smooth()
        # 让相邻 30° 的侧面连续，杯底、口沿和把手倒角各自收光。
        mesh.set_sharp_from_angle(angle=radians(35))


if __name__ == '__main__':
    export(build)
