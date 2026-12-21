"""企鹅不倒翁。Z 向上，脸朝 -Y。白肚皮沿眉弧收成心形，双鳍朝前下方弯曲。"""

from __future__ import annotations

from math import cos, pi, sin
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import cylinder, export, extrude2d, loft, material, revolve, solid_part, union


# 配重上沿有一道凸起的扣圈，圈下的浅槽分隔底座和身体。
BASE = [
    (0, -0.120), (0.017, -0.120), (0.030, -0.117), (0.047, -0.110), (0.062, -0.100),
    (0.074, -0.088), (0.084, -0.074), (0.090, -0.062), (0.089, -0.060), (0.087, -0.059),
    (0.087, -0.057), (0, -0.057),
]
RIM = [(0, -0.057), (0.089, -0.057), (0.090, -0.055), (0.090, -0.051), (0.088, -0.049), (0, -0.049)]
BODY = [
    (0, -0.049), (0.087, -0.049), (0.090, -0.042), (0.091, -0.030), (0.089, -0.015),
    (0.085, 0.000), (0.080, 0.017), (0.077, 0.034), (0.076, 0.052), (0.074, 0.069),
    (0.069, 0.084), (0.060, 0.097), (0.048, 0.107), (0.034, 0.1145), (0.018, 0.119), (0, 0.120),
]
# 白色嵌片从腹部最宽处收进腰线，顶部在两眼间下探。
BIB = [
    (0, -0.048), (0.027, -0.047), (0.048, -0.044), (0.059, -0.038), (0.063, -0.029),
    (0.063, -0.018), (0.060, -0.007), (0.053, 0.010), (0.052, 0.022), (0.056, 0.042),
    (0.055, 0.059), (0.050, 0.073), (0.042, 0.082), (0.032, 0.086), (0.023, 0.085),
    (0.015, 0.081), (0.007, 0.074), (0, 0.071),
]
# 椭圆截面按 (高度, 左右偏移, 前后偏移, X 半径, Y 半径) 排列，鳍尖离开身体。
FIN = [
    (-0.042, 0.098, -0.018, 0.005, 0.008), (-0.039, 0.098, -0.017, 0.009, 0.014),
    (-0.032, 0.097, -0.015, 0.013, 0.019), (-0.022, 0.094, -0.012, 0.016, 0.022),
    (-0.008, 0.089, -0.008, 0.019, 0.024), (0.011, 0.081, -0.002, 0.020, 0.024),
    (0.030, 0.074, 0.002, 0.019, 0.023), (0.044, 0.068, 0.003, 0.016, 0.019),
    (0.054, 0.062, 0.004, 0.011, 0.014), (0.059, 0.060, 0.004, 0.006, 0.009),
]
# 喙的上瓣较宽，沿咬合线往里收再接下瓣。
BEAK = [
    (0, -0.013), (0.009, -0.011), (0.015, -0.007), (0.017, -0.004), (0.016, -0.002),
    (0.020, -0.001), (0.020, 0.002), (0.016, 0.007), (0.010, 0.011), (0, 0.012),
]


def build(parts):
    base = revolve(BASE, 24).scale(0.90, 0.0925 / 0.090, 1)
    rim = revolve(RIM, 24).scale(0.90, 0.0925 / 0.090, 1)
    body = revolve(BODY, 24).scale(0.90, 1, 1)
    outline = BIB + [(-x, z) for x, z in reversed(BIB[1:-1])]
    stamp = extrude2d(outline, -0.107, -0.034).rot(90, 0, 180)
    belly = body.scale(1.012, 1.016, 1).intersect(stamp)
    fin = loft([(z, [(x + rx * cos(k * pi / 6), y + ry * sin(k * pi / 6)) for k in range(12)])
                for z, x, y, rx, ry in FIN])
    fins = fin.mirror('x'), fin
    beak = revolve(BEAK, 16).scale(1, 0.78, 1).move(0, -0.0769, 0.033)
    bead = revolve([(sin(pi * i / 8), cos(pi * i / 8)) for i in range(8)] + [(0, -1)], 16)
    eyes, glints = [], []
    for side in (-1, 1):
        center = (side * 0.029, -0.0685, 0.055)
        eye = bead.scale(0.0118, 0.006, 0.014).rot(-8, side * 4, side * 25)
        eyes.append(eye.move(*center))
        spot = cylinder(0.0038, 0.010, 12, 'y').move(side * 0.002 - 0.002, -0.007, 0.004)
        glints.append(eye.scale(1.08).intersect(spot).move(*center))

    face = union(*eyes, *glints, beak)
    shell = body.cut(belly).cut(union(*fins)).cut(face)
    gold = material('beak', (1.0, 0.65, 0.16), 0.38)
    solid_part('base_blue', base, material('base_blue', (0.27, 0.40, 0.80), 0.36))
    solid_part('base_rim', rim, gold)
    solid_part('body', shell, material('body_black', (0.115, 0.145, 0.30), 0.40))
    solid_part('belly', belly.cut(face), material('belly_white', (1.0, 0.965, 0.90), 0.42))
    solid_part('beak', beak, gold)
    fin_blue = material('fin_blue', (0.21, 0.24, 0.51), 0.38)
    black = material('eye_black', (0.09, 0.075, 0.16), 0.31)
    white = material('eye_highlight', (1, 1, 1), 0.30)
    for i, suffix in enumerate(('', '_2')):
        solid_part('fin' + suffix, fins[i], fin_blue)
        solid_part('eyes' + suffix, eyes[i].cut(glints[i]), black)
        solid_part('highlights' + suffix, glints[i], white)


if __name__ == '__main__':
    export(build)
