"""小猪存钱罐。Z 向上，脸朝 -Y。沿头尾轴放样，侧腹和背部形成滚动弧。"""

from __future__ import annotations

from math import radians
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import box, export, loft, material, revolve, solid_part, tube, union


# 从正面沿右侧描到底腹，再镜像。背顶留投币口，腹底让四只短脚先着地。
SIDE = [(0.026, 0.090), (0.071, 0.077), (0.104, 0.046), (0.118, 0.004),
        (0.108, -0.037), (0.079, -0.067), (0.037, -0.081)]
BELLY = SIDE + [(-x, z) for x, z in reversed(SIDE)]
# 截面位置为朝鼻尖的距离，单位为米。中段保持等宽，脸颊和后臀各自收拢。
BODY = [(-0.102, 0.48), (-0.081, 0.84), (-0.045, 1), (0.043, 1), (0.081, 0.85), (0.097, 0.62)]
EAR = [(-0.032, -0.014), (0.016, -0.026), (0.027, 0.010),
       (0.019, 0.030), (0.008, 0.032), (-0.022, 0.010)]
FEET = [(side * 0.041, y, 0) for y in (-0.038, 0.038) for side in (-1, 1)]
TAIL = [
    (0, 0.092, -0.005), (0, 0.113, -0.009), (0.016, 0.118, -0.014),
    (0.029, 0.118, -0.002), (0.023, 0.118, 0.013), (0.008, 0.118, 0.016),
    (0.004, 0.118, 0.008),
]
NOSE = [(0.027, -0.032), (0.046, -0.018), (0.051, 0.004), (0.040, 0.024), (0.021, 0.032)]
SNOUT = NOSE + [(-x, z) for x, z in reversed(NOSE)]


def tapered(outline, layers):
    return loft([(depth, [(x * scale, y * scale) for x, y in outline]) for depth, scale in layers])


def pair(solid):
    return solid.mirror('x'), solid


def build(parts):
    body = tapered(BELLY, BODY).rot(90, 0, 0)
    foot = revolve([(0.019, -0.0975), (0.023, -0.090), (0.024, -0.053)], 8).rot(0, 0, 22.5)
    tail = tube(TAIL, 0.0055, sides=6).align('y', 'max', 0.12363)
    # 耳朵只在外缘转一次面，正面不再套第二圈嵌件。
    ear = tapered(EAR, [(-0.019, 0.65), (0.006, 1), (0.014, 0.84)])
    ear = ear.rot(71, 0, 23).move(0.072, -0.058, 0).align('z', 'max', 0.09871)
    shell = union(body, *pair(ear), tail, *(foot.move(*at) for at in FEET))

    snout = tapered(SNOUT, [(0.085, 0.92), (0.117, 1), (0.124, 0.89)])
    snout = snout.rot(90, 0, 0).move(0, 0, -0.021)
    shell = shell.cut(snout)
    # 暗色鼻孔比鼻面低一毫米，保留侧视厚度。
    inset = [(0.008, 0.117), (0.008, 0.123)]
    hole = revolve(inset + [(0.008, 0.127)], 8).scale(1, 1.44, 1)
    hole = hole.rot(90, -6, 0).move(0.018, 0, -0.021)
    nostrils = pair(revolve(inset, 8).scale(1, 1.44, 1).rot(90, -6, 0).move(0.018, 0, -0.021))
    snout = snout.cut(union(*pair(hole)))

    # 背部只留一道暗缝，槽沿不突出滚动弧。
    opening = box(0.015, 0.065, 0.012).bevel('vertical', 0.004).move(0, 0, 0.091)
    shell = shell.cut(opening)
    slot = box(0.015, 0.065, 0.004).bevel('vertical', 0.004).move(0, 0, 0.087)
    pink = material('body_pink', (1.0, 0.59, 0.66), 0.34)
    dark = material('detail_dark', (0.23, 0.10, 0.18), 0.31)
    white = material('eye_white', (1, 1, 1), 0.30)
    # 连续滚动面共享法线，槽壁、耳尖和蹄底保留硬转折。
    coat = solid_part('shell', shell, pink)
    coat.data.shade_smooth()
    coat.data.set_sharp_from_angle(angle=radians(44))
    solid_part('snout', snout, material('snout_pink', (1.0, 0.69, 0.73), 0.31))
    solid_part('details_5', slot, dark)
    eye = revolve([(0.0135, 0), (0.0135, 0.002), (0.011, 0.004)], 10).scale(1, 1.15, 1)
    spot = revolve([(0.0046, 0.004), (0.0046, 0.005)], 8).move(-0.003, 0.004, 0)
    for i, suffix in enumerate(('', '_2')):
        center = ((2 * i - 1) * 0.044, -0.097, 0.020)
        solid_part('details' + suffix, eye.rot(90, 0, 0).move(*center), dark)
        solid_part('highlights' + suffix, spot.rot(90, 0, 0).move(*center), white)
        solid_part(f'details_{i + 3}', nostrils[i], dark)


if __name__ == '__main__':
    export(build)
