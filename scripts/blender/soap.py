"""香皂：竖棱和上下沿倒角的薄荷绿皂块，顶面压出八边形浅碟。"""

from __future__ import annotations

from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import box, export, loft, material, solid_part


def octagon(half_x, half_y, corner):
    """X、Y 半宽与斜角缩进构成的八边形。"""
    return [
        (half_x - corner, half_y), (half_x, half_y - corner), (half_x, corner - half_y), (half_x - corner, -half_y),
        (corner - half_x, -half_y), (-half_x, corner - half_y), (-half_x, half_y - corner), (corner - half_x, half_y),
    ]


def build(parts):
    body = (box(0.187, 0.128, 0.070)
            .bevel('vertical', 0.022)
            .bevel('top_rim', 0.014)
            .bevel('bottom_rim', 0.014))
    # 浅碟自顶面下 9 mm 起扩口，越出顶面以切穿上沿。
    dish = loft([(0.026, octagon(0.049, 0.025, 0.012)), (0.036, octagon(0.060, 0.036, 0.015))])
    solid_part('soap', body.cut(dish), material('soap', (0.431, 0.906, 0.718), 0.92))


if __name__ == '__main__':
    export(build)
