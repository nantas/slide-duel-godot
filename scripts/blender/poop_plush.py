"""毛绒玩具：宽底垫、中层笑脸和偏向左边的软尖。正脸朝 -Y。"""

from __future__ import annotations

from math import cos, radians, sin, tau
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import export, extrude2d, loft, material, revolve, solid_part, union


# （高度，X 半径，Y 半径，中心 X）。三层共用收腰截面，避免多层相交产生碎面。
CUSHION = [
    (-0.1075, 0.083, 0.076, 0), (-0.101, 0.105, 0.099, 0),
    (-0.087, 0.116, 0.108, 0), (-0.070, 0.118, 0.110, 0),
    (-0.053, 0.109, 0.102, 0),
]
BELLY = [
    (-0.040, 0.080, 0.074, 0), (-0.027, 0.093, 0.087, 0),
    (-0.009, 0.098, 0.092, 0), (0.010, 0.095, 0.089, 0),
    (0.024, 0.083, 0.079, 0), (0.031, 0.060, 0.055, 0),
]
CURL = [
    (0.043, 0.072, 0.066, 0.004), (0.056, 0.070, 0.064, 0.006),
    (0.068, 0.058, 0.053, 0.009), (0.078, 0.035, 0.031, 0.011),
    (0.089, 0.024, 0.020, 0.004), (0.099, 0.017, 0.013, -0.011),
    (0.105, 0.010, 0.008, -0.025), (0.1075, 0.004, 0.003, -0.030),
]
# 笑脸和白色内唇共用肚皮的弧度，嘴角朝上翘。
MOUTH = [
    (-0.039, -0.007), (-0.035, -0.004), (-0.029, -0.009), (0.029, -0.009),
    (0.035, -0.004), (0.039, -0.007), (0.034, -0.021), (0.021, -0.032),
    (0, -0.036), (-0.021, -0.032), (-0.034, -0.021),
]
SMILE = [
    (-0.029, -0.014), (0.029, -0.014), (0.024, -0.022), (0.014, -0.028),
    (0, -0.030), (-0.014, -0.028), (-0.024, -0.022),
]
BEAD = [(0, -1), (0.707, -0.707), (1, 0), (0.707, 0.707), (0, 1)]


def skin(profile):
    angles = [tau * k / 16 for k in range(16)]
    return loft([(z, [(cx + rx * cos(a), ry * sin(a)) for a in angles]) for z, rx, ry, cx in profile])


def front_stamp(points, relief, inner):
    stamp = extrude2d(points, -0.115, inner).rot(90, 0, 180)
    return stamp.intersect(skin(BELLY).move(0, -relief, 0))


def bead(scale, rotation, position):
    right = revolve(BEAD, 10).scale(*scale).rot(*rotation).move(*position)
    return right.mirror('x'), right


def build(parts):
    plush = skin(CUSHION + BELLY + CURL)
    eyes = bead((0.0105, 0.006, 0.013), (16, 0, 17), (0.029, -0.084, 0.010))
    cheeks = bead((0.012, 0.004, 0.006), (0, 0, 31), (0.055, -0.0745, -0.006))
    mouth = front_stamp(MOUTH, 0.002, -0.065)
    # 内唇前后各多伸 1 mm，完整切穿蓝色外沿。
    smile = front_stamp(SMILE, 0.003, -0.064)
    body = plush.cut(union(mouth, *eyes, *cheeks)).cut(smile)
    shell = solid_part('body', body, material('plush_pink', (1.0, 0.62, 0.88), 0.97)).data
    shell.shade_smooth()
    shell.set_sharp_from_angle(angle=radians(48))
    face_blue = material('face_blue', (0.17, 0.30, 0.78), 0.91)
    solid_part('face', mouth.cut(smile), face_blue)
    solid_part('face_2', eyes[0], face_blue).data.shade_smooth()
    solid_part('face_3', eyes[1], face_blue).data.shade_smooth()
    solid_part('smile', smile, material('mouth_white', (1, 1, 1), 0.94))
    cheek_mint = material('cheek_mint', (0.88, 0.96, 0.64), 0.95)
    solid_part('cheeks', cheeks[0], cheek_mint).data.shade_smooth()
    solid_part('cheeks_2', cheeks[1], cheek_mint).data.shade_smooth()


if __name__ == '__main__':
    export(build)
