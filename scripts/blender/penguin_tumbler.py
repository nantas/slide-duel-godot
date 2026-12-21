"""企鹅不倒翁。Z 向上，脸朝 -Y。水滴形外壳、心形白腹和前掠的翼片。"""

from __future__ import annotations

from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import export, extrude2d, loft, material, revolve, solid_part, union


# 配重底座和金边共用十二边截面，最下方的小平面保证站姿稳定。
BASE = [(0.017, -0.120), (0.049, -0.109), (0.076, -0.086), (0.090, -0.062), (0.087, -0.057)]
RIM = [(0.089, -0.057), (0.090, -0.055), (0.090, -0.051), (0.087, -0.049)]
# 高度、半宽、半深，单位米。腰线上方鼓起，收肩后沿一个长面连到眉弓。
BODY = [
    (-0.049, 0.078, 0.087), (-0.032, 0.082, 0.090), (-0.014, 0.080, 0.088),
    (0.029, 0.066, 0.073), (0.081, 0.062, 0.067), (0.108, 0.044, 0.047), (0.120, 0.021, 0.023),
]
RIGHT = [(0.63, -1), (0.925, -0.54), (1, 0), (0.925, 0.54), (0.63, 1)]
# 扣入圆座的下沿收窄正面，往上过渡到平整的脸颊。
WAIST = [(0.31, -1), (0.79, -0.59), (1, 0), (0.79, 0.59), (0.31, 1)]
# 白腹上沿向两眼之间下探，收腰处与翼根保持间距。
BIB = [
    (0, -0.047), (0.043, -0.046), (0.062, -0.038), (0.066, -0.022), (0.055, 0.011),
    (0.050, 0.029), (0.053, 0.065), (0.045, 0.081), (0.032, 0.088), (0.020, 0.087), (0, 0.073),
]
# 截面中心由肩向前下方展开。翼尖与腹部留空，正面可见两侧凹口。
FIN = [
    (-0.034, 0.102, -0.045, 0.005, 0.008), (-0.021, 0.100, -0.033, 0.010, 0.019),
    (0.005, 0.091, -0.013, 0.014, 0.026), (0.042, 0.070, 0.000, 0.016, 0.023),
    (0.056, 0.059, 0.002, 0.010, 0.013),
]
WING_SECTION = [(0.55, -1), (1, -0.43), (1, 0.50), (0.44, 1), (-0.58, 0.85), (-1, 0), (-0.40, -0.86)]
# 喙的中脊前伸，下颚短于上颚。
BEAK = [(0.021, -0.064), (0.022, -0.077), (0.008, -0.0925),
        (-0.008, -0.0925), (-0.022, -0.077), (-0.021, -0.064)]


def build(parts):
    base = revolve(BASE, 12).scale(0.90, 0.0925 / 0.090, 1)
    rim = revolve(RIM, 12).scale(0.90, 0.0925 / 0.090, 1)
    sections = []
    for i, (z, rx, ry) in enumerate(BODY):
        right = WAIST if i == 0 else RIGHT
        outline = right + [(-x, y) for x, y in reversed(right)]
        sections.append((z, [(x * rx, y * ry) for x, y in outline]))
    body = loft(sections)
    outline = BIB + [(-x, z) for x, z in reversed(BIB[1:-1])]
    stamp = extrude2d(outline, -0.100, -0.035).rot(90, 0, 180)
    belly = body.move(0, -0.0015, 0).intersect(stamp)
    fin = loft([(z, [(x + rx * a, y + ry * b) for a, b in WING_SECTION]) for z, x, y, rx, ry in FIN])
    fins = fin.mirror('x'), fin
    beak = loft([(z, [(x * scale, (y + 0.070) * scale - 0.070) for x, y in BEAK])
                 for z, scale in [(0.017, 0.34), (0.026, 0.94), (0.030, 1), (0.042, 0.36)]])

    eye = revolve([(0.011, 0), (0.011, 0.002), (0.009, 0.005)], 10).scale(1, 1.21, 1)
    spot = revolve([(0.004, 0.005), (0.004, 0.006)], 8).move(-0.0025, 0.003, 0)
    eyes, glints = [], []
    for side in (-1, 1):
        center = (side * 0.027, -0.0715, 0.055)
        eyes.append(eye.rot(83.42, 0, 0).move(*center))
        glints.append(spot.rot(83.42, 0, 0).move(*center))

    shell = body.cut(belly).cut(union(*fins))
    gold = material('beak', (1.0, 0.65, 0.16), 0.38)
    solid_part('base_blue', base, material('base_blue', (0.27, 0.40, 0.80), 0.36))
    solid_part('base_rim', rim, gold)
    solid_part('body', shell, material('body_black', (0.115, 0.145, 0.30), 0.40))
    solid_part('belly', belly.cut(beak), material('belly_white', (1.0, 0.965, 0.90), 0.42))
    solid_part('beak', beak, gold)
    fin_blue = material('fin_blue', (0.21, 0.24, 0.51), 0.38)
    black = material('eye_black', (0.09, 0.075, 0.16), 0.31)
    white = material('eye_highlight', (1, 1, 1), 0.30)
    for i, suffix in enumerate(('', '_2')):
        solid_part('fin' + suffix, fins[i], fin_blue)
        solid_part('eyes' + suffix, eyes[i], black)
        solid_part('highlights' + suffix, glints[i], white)


if __name__ == '__main__':
    export(build)
