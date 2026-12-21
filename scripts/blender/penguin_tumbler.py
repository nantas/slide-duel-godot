"""企鹅不倒翁：蓝色配重底座、黑色躯干与双鳍、白色肚皮护盾、双眼与高光和橙色喙。

源坐标为 Z-up，脸朝 -Y。肚皮从略微放大的躯干上截取，因此贴合躯干棱面。
"""

from __future__ import annotations

from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from math import cos, pi, sin

from _export_lib import export, extrude2d, loft, material, revolve, solid_part


BASE = [(0, -0.120), (0.024, -0.120), (0.047, -0.111), (0.069, -0.092), (0.085, -0.070), (0.090, -0.053), (0, -0.053)]
BODY = [
    (0, -0.053), (0.090, -0.053), (0.091, -0.037), (0.087, -0.015), (0.080, 0.012), (0.075, 0.044),
    (0.071, 0.073), (0.061, 0.095), (0.041, 0.113), (0.021, 0.119), (0, 0.120),
]
# 肚皮护盾正视轮廓。顶部两道眉弧在额头中央下探。
SHIELD = [
    (-0.075, -0.053), (0.075, -0.053), (0.073, -0.034), (0.066, -0.012), (0.055, 0.011), (0.051, 0.028),
    (0.051, 0.047), (0.050, 0.063), (0.045, 0.076), (0.037, 0.084), (0.027, 0.086), (0.018, 0.082),
    (0.009, 0.075), (0, 0.072), (-0.009, 0.075), (-0.018, 0.082), (-0.027, 0.086), (-0.037, 0.084),
    (-0.045, 0.076), (-0.050, 0.063), (-0.051, 0.047), (-0.051, 0.028), (-0.055, 0.011), (-0.066, -0.012),
    (-0.073, -0.034),
]
# 鳍的椭圆截面 (高度, 外移, X 半径, Y 半径)：向外下方偏移并在两端收圆。
WING = [
    (-0.044, 0.092, 0.005, 0.008), (-0.038, 0.094, 0.014, 0.016), (-0.023, 0.092, 0.018, 0.021),
    (0.000, 0.084, 0.019, 0.022), (0.023, 0.072, 0.017, 0.021), (0.043, 0.060, 0.014, 0.017),
    (0.058, 0.050, 0.008, 0.014),
]
EYE = [(0, -0.015), (0.006, -0.013), (0.009, -0.009), (0.011, 0), (0.009, 0.009), (0.006, 0.013), (0, 0.015)]
GLINT = [(0, -0.0026), (0.002, -0.0016), (0.0026, 0), (0.002, 0.0016), (0, 0.0026)]
BEAK = [(0, -0.012), (0.009, -0.010), (0.014, -0.006), (0.017, -0.001), (0.017, 0.001), (0.014, 0.007), (0.008, 0.011), (0, 0.012)]


def wing(side):
    return loft([(z, [(side * x + rx * cos(k * pi / 6), 0.003 + ry * sin(k * pi / 6)) for k in range(12)])
                 for z, x, rx, ry in WING])


def eye(side):
    return revolve(EYE, 8).scale(1, 0.54, 1).rot(0, side * 6, side * 25).move(side * 0.028, -0.066, 0.059)


def glint(side):
    return revolve(GLINT, 8).move(side * 0.028, -0.0716, 0.065)


def build(parts):
    base = revolve(BASE, 12).scale(0.90, 1.027777778, 1)
    body = revolve(BODY, 12).scale(0.90, 1, 1)
    # 正视轮廓经 rot(90, 0, 180) 立起，沿 -Y 穿过躯干前半。
    shield = extrude2d(SHIELD, -0.100, -0.010).rot(90, 0, 180)
    belly = body.scale(1.012, 1.011, 1).move(0, -0.0005, 0).intersect(shield)
    eyes = eye(-1).add(eye(1))
    highlights = glint(-1).add(glint(1))
    beak = revolve(BEAK, 12).scale(1, 0.79, 1).move(0, -0.079, 0.034)
    solid_part('base_blue', base, material('base_blue', (0.54, 0.64, 0.87), 0.90))
    shell = body.add(wing(-1)).add(wing(1)).cut(belly).cut(eyes).cut(beak)
    solid_part('body', shell, material('body_black', (0.15, 0.16, 0.19), 0.88))
    solid_part('belly', belly.cut(eyes).cut(beak), material('belly_white', (0.95, 0.96, 0.98), 0.89))
    eye_black = material('eye_black', (0.10, 0.11, 0.14), 0.84)
    solid_part('eyes', eye(-1).cut(highlights), eye_black)
    solid_part('eyes_2', eye(1).cut(highlights), eye_black)
    eye_highlight = material('eye_highlight', (1.0, 1.0, 1.0), 0.87)
    solid_part('highlights', glint(-1), eye_highlight)
    solid_part('highlights_2', glint(1), eye_highlight)
    solid_part('beak', beak, material('beak', (0.94, 0.67, 0.28), 0.85))


if __name__ == '__main__':
    export(build)
