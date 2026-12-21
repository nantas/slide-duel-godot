"""原型占位块：落地的灰色底座和居中的橙色顶盖。"""

from __future__ import annotations

from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import box, export, material, solid_part


def build(parts):
    base = box(0.5, 0.5, 0.4).move(0, 0, 0.2)
    top_cap = box(0.3, 0.3, 0.1).move(0, 0, 0.45)
    solid_part('base', base, material('base', (0.6, 0.6, 0.62), 0.6, 0.2))
    solid_part('top_cap', top_cap, material('top_cap', (0.85, 0.45, 0.2), 0.4))


if __name__ == '__main__':
    export(build)
