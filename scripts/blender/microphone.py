"""麦克风：十二边网罩与凸起银色腰带、领圈、锥形手柄和带凹槽的底帽。"""

from __future__ import annotations

from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import export, material, revolve, solid_part


GRILLE = [
    (0, 0.071), (0.030, 0.071), (0.038, 0.077), (0.044, 0.091), (0.046, 0.108),
    (0.044, 0.123), (0.037, 0.137), (0.025, 0.148), (0.013, 0.153), (0, 0.155),
]
BAND = [(0, 0.104), (0.046, 0.104), (0.048, 0.106), (0.048, 0.113), (0.046, 0.115), (0, 0.115)]
COLLAR = [(0, 0.059), (0.025, 0.059), (0.029, 0.061), (0.036, 0.068), (0.038, 0.073), (0.036, 0.077), (0, 0.077)]
HANDLE = [(0, -0.148), (0.017, -0.148), (0.0185, -0.142), (0.026, 0.056), (0.0245, 0.062), (0, 0.062)]
# 倒角底帽内凹出接口槽。
BASE_CAP = [
    (0, -0.151), (0.012, -0.151), (0.013, -0.155), (0.016, -0.155),
    (0.019, -0.152), (0.019, -0.142), (0.018, -0.139), (0, -0.139),
]


def build(parts):
    grille, band, collar, handle, base_cap = (revolve(p, 12) for p in (GRILLE, BAND, COLLAR, HANDLE, BASE_CAP))
    solid_part('grille', grille.cut(collar), material('grille', (0.62, 0.65, 0.69), 0.72, 0.36))
    solid_part('band', band.cut(grille), material('band', (0.86, 0.88, 0.90), 0.62, 0.24))
    solid_part('collar', collar, material('collar', (0.93, 0.92, 0.88), 0.76, 0.10))
    solid_part('handle', handle.cut(collar).cut(base_cap), material('handle', (0.16, 0.18, 0.21), 0.89))
    solid_part('base_cap', base_cap, material('base_cap', (0.23, 0.25, 0.28), 0.76, 0.28))


if __name__ == '__main__':
    export(build)
