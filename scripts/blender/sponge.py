"""海绵：三段软边围住宽底和四块平侧面，孔洞由游戏内贴图表现。"""

from __future__ import annotations

from math import radians
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import box, export, material, solid_part


def build(parts):
    # 不在底面挖孔。保留 188 × 118 mm 平底与 58 mm 高的直立侧面。
    body = box(0.22, 0.15, 0.09).bevel('all', 0.016, segments=3)
    mesh = solid_part('body', body, material('sponge', (0.980, 0.808, 0.082), 0.93)).data
    mesh.shade_smooth()
    mesh.set_sharp_from_angle(angle=radians(38))


if __name__ == '__main__':
    export(build)
