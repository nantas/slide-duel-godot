"""海绵：亮黄单块与 45° 宽倒角。孔洞由游戏内的像素贴图表现，几何保持单块。"""

from __future__ import annotations

from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import box, export, material, solid_part


def build(parts):
    body = box(0.22, 0.15, 0.09).bevel('all', 0.019)
    solid_part('body', body, material('sponge', (0.980, 0.808, 0.082), 0.93))


if __name__ == '__main__':
    export(build)
