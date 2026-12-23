"""动圈麦克风：圆网罩和凸起的银环，锥柄末端收进带插口的圆帽。"""

from __future__ import annotations

from math import radians
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import export, material, revolve, solid_part


# (半径, 高度)。网罩球心在 109 mm 高处，侧滚时由银环和尾帽支撑。
GRILLE = [
    (0.030, 0.074), (0.038, 0.083), (0.044, 0.096), (0.046, 0.109),
    (0.044, 0.122), (0.038, 0.135), (0.027, 0.146), (0.014, 0.153), (0, 0.155),
]
BAND = [(0.046, 0.103), (0.048, 0.105), (0.048, 0.113), (0.046, 0.115)]
COLLAR = [(0.026, 0.055), (0.028, 0.057), (0.028, 0.063), (0.033, 0.070), (0.033, 0.074)]
HANDLE = [(0.018, -0.135), (0.020, -0.084), (0.025, 0.010), (0.026, 0.055)]
BASE_CAP = [
    (0.010, -0.150), (0.010, -0.155), (0.013, -0.155), (0.018, -0.150),
    (0.020, -0.143), (0.020, -0.137), (0.018, -0.135),
]


def build(parts):
    grille, band, collar, handle, cap = (revolve(p, 16) for p in (GRILLE, BAND, COLLAR, HANDLE, BASE_CAP))
    surfaces = [
        ('grille', grille, (0.61, 0.68, 0.76), 0.48, 0.36),
        ('band', band.cut(grille), (0.91, 0.96, 1.0), 0.26, 0.48),
        ('collar', collar, (0.77, 0.85, 0.93), 0.33, 0.36),
        ('handle', handle, (0.14, 0.19, 0.30), 0.44, 0.0),
        ('base_cap', cap, (0.30, 0.38, 0.48), 0.34, 0.28),
    ]
    for name, shape, color, roughness, metal in surfaces:
        mesh = solid_part(name, shape, material(name, color, roughness, metal)).data
        mesh.shade_smooth()
        # 圆周连续，保留银环、领圈与插口的折线。
        mesh.set_sharp_from_angle(angle=radians(30))


if __name__ == '__main__':
    export(build)
