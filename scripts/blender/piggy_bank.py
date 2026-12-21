"""小猪存钱罐。Z 向上，脸朝 -Y。陶瓷壳上嵌入折耳、釉面眼睛、腮红和投币口。"""

from __future__ import annotations

from math import cos, pi, sin
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import box, cylinder, export, loft, material, revolve, solid_part, tube, union


# 饱满的下颊，顶部收缓以承托投币口。截面为 (半径, 高度)，单位米。
BODY = [
    (0, -0.086), (0.026, -0.084), (0.048, -0.079), (0.071, -0.070), (0.090, -0.057),
    (0.105, -0.041), (0.114, -0.022), (0.118, -0.002), (0.117, 0.016), (0.111, 0.036),
    (0.100, 0.054), (0.085, 0.070), (0.067, 0.082), (0.047, 0.090), (0.025, 0.094), (0, 0.095),
]
# 耳廓由根部宽、耳尖外倾的圆角三角形逐层缩放。内耳下凹，保留一道厚边。
EAR = [
    (-0.030, -0.017), (-0.020, -0.023), (0.009, -0.025), (0.022, -0.022), (0.028, -0.015),
    (0.028, 0.000), (0.024, 0.017), (0.019, 0.024), (0.012, 0.026), (0.003, 0.024),
    (-0.014, 0.014), (-0.026, 0.003), (-0.031, -0.006),
]
FOOT = [(0, -0.085), (0.021, -0.085), (0.022, -0.080), (0.025, -0.058), (0, -0.058)]
HOOF = [(0, -0.0975), (0.014, -0.0975), (0.019, -0.096), (0.021, -0.092), (0.021, -0.085), (0, -0.085)]
FEET = [(side * x, y, 0) for x, y in ((0.038, -0.033), (0.039, 0.037)) for side in (-1, 1)]
TAIL = [
    (0, 0.095, -0.004), (0.003, 0.110, -0.008), (0.013, 0.117, -0.014), (0.024, 0.1185, -0.013),
    (0.031, 0.1182, -0.004), (0.028, 0.1175, 0.007), (0.018, 0.1165, 0.012), (0.009, 0.1165, 0.006),
    (0.010, 0.117, -0.003),
]
# 鼻盘中央略凹，外圈的釉边是全件的最前点。
SNOUT = [
    (0, 0.079), (0.041, 0.079), (0.050, 0.089), (0.055, 0.105), (0.054, 0.113),
    (0.050, 0.119), (0.044, 0.123), (0.039, 0.124), (0.034, 0.122), (0, 0.122),
]
NOSTRIL = [(0, 0.113), (0.0075, 0.113), (0.0075, 0.119), (0.009, 0.1225), (0.009, 0.13), (0, 0.13)]


def ear(layers):
    shape = loft([(depth, [(x * scale, z * scale) for x, z in EAR]) for depth, scale in layers])
    return shape.rot(74, 0, 24).move(0.073, -0.046, 0.070)


def pair(solid):
    return solid.mirror('x'), solid


def build(parts):
    body = revolve(BODY, 24).scale(1, 0.885, 1)
    foot = revolve(FOOT, 12)
    hoof = revolve(HOOF, 12)
    toe_gap = box(0.009, 0.018, 0.009).rot(0, 45, 0).move(0, -0.022, -0.098)
    hoof = hoof.cut(toe_gap)
    tail = tube(TAIL, 0.0052).align('y', 'max', 0.12363)
    outer = ear([(-0.020, 0.55), (-0.010, 0.91), (0.002, 1), (0.011, 0.94), (0.015, 0.80)])
    lining = [(0.003, 0.45), (0.008, 0.54), (0.011, 0.59)]
    pocket = ear(lining + [(0.015, 0.68), (0.019, 0.68)])
    folds = pair(ear(lining))
    shell = union(body, *pair(outer), tail, *(foot.move(*at) for at in FEET))
    shell = shell.cut(union(*pair(pocket)))

    snout = revolve(SNOUT, 20).scale(1, 0.71, 1).rot(90, 0, 0).move(0, 0, -0.018)
    hole = revolve(NOSTRIL, 12).scale(1, 1.52, 1).rot(90, -7, 0).move(0.019, 0, -0.018)
    nostrils = pair(hole.intersect(box(0.080, 0.010, 0.080).move(0, -0.114, -0.018)))
    shell = shell.cut(snout)
    snout = snout.cut(union(*pair(hole)))

    bead = revolve([(sin(pi * i / 8), cos(pi * i / 8)) for i in range(8)] + [(0, -1)], 16)
    eye = bead.scale(0.014, 0.008, 0.017).rot(-14, 5, 20)
    eyes = pair(eye.move(0.043, -0.091, 0.028))
    # 两只眼的反光均朝画面左上，贴着眼球曲面。
    glints = []
    for side, surface in zip((-1, 1), pair(eye.scale(1.07))):
        spot = cylinder(0.0046, 0.012, 12, 'y').move(side * 0.002 - 0.003, -0.009, 0.005)
        glints.append(surface.intersect(spot).move(side * 0.043, -0.091, 0.028))
    cheek = cylinder(0.016, 0.048, 16, 'y').scale(1, 1, 0.63).move(0, -0.105, -0.003).rot(0, 0, 43)
    cheeks = pair(cheek.intersect(body.scale(1.013)))
    shell = shell.cut(union(*eyes, *glints, *cheeks))

    # 圆角投币口的宽边随背部曲率下弯，暗色槽底比釉边低 4 毫米。
    rim = box(0.034, 0.082, 0.040).bevel('vertical', 0.013, 4).move(0, 0.009, 0.092)
    rim = rim.intersect(body.move(0, 0, 0.00407))
    opening = box(0.018, 0.067, 0.040).bevel('vertical', 0.008, 4).move(0, 0.009, 0.090)
    slot = rim.intersect(opening).intersect(body.move(0, 0, -0.0005))
    shell = shell.cut(rim)

    pink = material('body_pink', (1.0, 0.59, 0.66), 0.34)
    rose = material('cheek_pink', (0.95, 0.34, 0.44), 0.42)
    inner = material('ear_inner', (0.79, 0.24, 0.34), 0.45)
    dark = material('detail_dark', (0.23, 0.10, 0.18), 0.31)
    white = material('eye_white', (1, 1, 1), 0.30)
    solid_part('shell', shell, pink)
    solid_part('snout', snout, material('snout_pink', (1.0, 0.74, 0.74), 0.31))
    solid_part('slot_rim', rim.cut(opening), rose)
    solid_part('details_5', slot, dark)
    for i, suffix in enumerate(('', '_2')):
        solid_part('ear_fold' + suffix, folds[i], inner)
        solid_part('cheeks' + suffix, cheeks[i], rose)
        solid_part('details' + suffix, eyes[i].cut(glints[i]), dark)
        solid_part('highlights' + suffix, glints[i], white)
        solid_part(f'details_{i + 3}', nostrils[i], dark)
    for i, at in enumerate(FEET, 1):
        solid_part(f'hoof_{i}', hoof.move(*at), inner)


if __name__ == '__main__':
    export(build)
