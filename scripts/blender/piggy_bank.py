"""小猪存钱罐。Z 向上，脸朝 -Y。方肚陶瓷壳、外翻耳、内凹鼻孔和卷尾。"""

from __future__ import annotations

from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import box, export, loft, material, revolve, solid_part, tube, union


# 水平截面以米计。前额和两颊各占一面，侧边收短，腹部最宽。
QUARTER = [(0.064, -0.101), (0.100, -0.082), (0.118, -0.045)]
RIGHT = QUARTER + [(x, -y) for x, y in reversed(QUARTER)]
OUTLINE = RIGHT + [(-x, y) for x, y in reversed(RIGHT)]
BODY = [(-0.074, 0.58), (-0.058, 0.85), (-0.024, 1), (0.041, 0.94), (0.073, 0.72), (0.088, 0.47)]
# 耳尖向外，两侧高低不同。凹陷的内耳和厚边共用同一个轮廓。
EAR = [(-0.033, -0.012), (-0.022, -0.025), (0.020, -0.022), (0.030, -0.012),
       (0.023, 0.023), (0.013, 0.029), (0.004, 0.027), (-0.022, 0.008)]
FOOT = [(0.022, -0.085), (0.026, -0.054)]
HOOF = [(0.018, -0.0975), (0.022, -0.094), (0.022, -0.085)]
FEET = [(side * 0.045, y, 0) for y in (-0.043, 0.043) for side in (-1, 1)]
TAIL = [
    (0, 0.093, -0.004), (0.003, 0.110, -0.008), (0.013, 0.117, -0.014), (0.024, 0.1185, -0.013),
    (0.031, 0.1182, -0.004), (0.028, 0.1175, 0.007), (0.018, 0.1165, 0.012), (0.009, 0.1165, 0.006),
    (0.010, 0.117, -0.003),
]
NOSE = [(0.028, -0.037), (0.048, -0.025), (0.055, -0.010), (0.055, 0.010),
        (0.043, 0.028), (0.023, 0.037)]
SNOUT = NOSE + [(-x, z) for x, z in reversed(NOSE)]


def tapered(outline, layers):
    return loft([(depth, [(x * scale, y * scale) for x, y in outline]) for depth, scale in layers])


def ear(layers):
    return tapered(EAR, layers).rot(74, 0, 24).move(0.075, -0.059, 0.0686283)


def pair(solid):
    return solid.mirror('x'), solid


def build(parts):
    body = tapered(OUTLINE, BODY)
    foot = revolve(FOOT, 8).rot(0, 0, 22.5)
    hoof = revolve(HOOF, 8).rot(0, 0, 22.5)
    toe_gap = box(0.010, 0.018, 0.010).rot(0, 45, 0).move(0, -0.022, -0.098)
    hoof = hoof.cut(toe_gap)
    tail = tube(TAIL, 0.0055, sides=6).align('y', 'max', 0.12363)
    outer = ear([(-0.021, 0.60), (0.008, 1), (0.014, 0.87)])
    lining = [(0.004, 0.53), (0.010, 0.61)]
    pocket = ear(lining + [(0.018, 0.72)])
    folds = pair(ear(lining))
    shell = union(body, *pair(outer), tail, *(foot.move(*at) for at in FEET))
    shell = shell.cut(union(*pair(pocket)))

    snout = tapered(SNOUT, [(0.086, 0.90), (0.117, 1), (0.124, 0.86)])
    snout = snout.rot(90, 0, 0).move(0, 0, -0.020)
    # 鼻孔内留一段浅色的斜面，暗色嵌片沉入三毫米。
    inset = [(0.009, 0.113), (0.009, 0.121)]
    hole = revolve(inset + [(0.012, 0.126)], 8).scale(1, 1.44, 1).rot(90, -6, 0).move(0.020, 0, -0.020)
    nostrils = pair(revolve(inset, 8).scale(1, 1.44, 1).rot(90, -6, 0).move(0.020, 0, -0.020))
    shell = shell.cut(snout)
    snout = snout.cut(union(*pair(hole)))

    # 眼珠落在正面的同一斜平面，眼白贴在削平的珠面上。
    eye = revolve([(0.014, 0), (0.014, 0.003), (0.011, 0.006)], 10).scale(1, 1.20, 1)
    spot = revolve([(0.0048, 0.006), (0.0048, 0.007)], 8).move(-0.003, 0.004, 0)
    eyes, glints = [], []
    for side in (-1, 1):
        center = (side * 0.048, -0.0965249, 0.024)
        eyes.append(eye.rot(84.67, 0, 0).move(*center))
        glints.append(spot.rot(84.67, 0, 0).move(*center))
    cheek = revolve([(0.016, -0.005), (0.016, 0.004)], 8).scale(1, 0.57, 1)
    cheek = cheek.rot(84, 0, 28).move(0.080, -0.090, -0.005)
    cheeks = pair(cheek.intersect(body.scale(1.014)))
    shell = shell.cut(union(*cheeks))

    rim = box(0.034, 0.080, 0.005).bevel('vertical', 0.009).move(0, 0.003, 0.0905)
    opening = box(0.018, 0.065, 0.018).bevel('vertical', 0.005).move(0, 0.003, 0.090)
    slot = opening.intersect(body)
    shell = shell.cut(opening)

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
        solid_part('details' + suffix, eyes[i], dark)
        solid_part('highlights' + suffix, glints[i], white)
        solid_part(f'details_{i + 3}', nostrils[i], dark)
    for i, at in enumerate(FEET, 1):
        solid_part(f'hoof_{i}', hoof.move(*at), inner)


if __name__ == '__main__':
    export(build)
