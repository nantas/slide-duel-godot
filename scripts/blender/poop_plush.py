"""便便抱枕：三层叠起的粉色软垫与向左卷起的软冰淇淋尖，中层正面嵌入蓝色笑脸、纽扣眼、白色内唇和薄荷腮红。

源坐标为 Z-up，脸朝 -Y。笑脸从略微放大的中层外皮上截取，躯干切除脸部占用的体积。
"""

from __future__ import annotations

from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from math import cos, pi, sin

from _export_lib import export, extrude2d, loft, material, revolve, solid_part, union


TIER1 = [
    (0, -0.1075), (0.075, -0.1075), (0.097, -0.1030), (0.112, -0.0920), (0.118, -0.0740),
    (0.114, -0.0560), (0.096, -0.0440), (0.076, -0.0370), (0.052, -0.0320), (0, -0.0300),
]
TIER2 = [
    (0, -0.0370), (0.058, -0.0350), (0.074, -0.0320), (0.089, -0.0230), (0.095, -0.0070),
    (0.093, 0.0110), (0.078, 0.0240), (0.055, 0.0320), (0.036, 0.0370), (0, 0.0390),
]
TIER3 = [
    (0, 0.0220), (0.044, 0.0240), (0.054, 0.0270), (0.066, 0.0350), (0.070, 0.0460),
    (0.065, 0.0580), (0.050, 0.0690), (0.030, 0.0760), (0, 0.0790),
]
# 冰淇淋尖的椭圆截面 (高度, 中心 X, 中心 Y, X 半径, Y 半径)，逐层收细并偏向 -X。
TIP = [
    (0.0620, 0.000, 0.000, 0.044, 0.041), (0.0710, 0.004, 0.001, 0.038, 0.035),
    (0.0800, 0.007, 0.001, 0.029, 0.027), (0.0890, 0.004, 0.000, 0.020, 0.019),
    (0.0970, -0.004, -0.001, 0.014, 0.013), (0.1035, -0.013, -0.002, 0.009, 0.0085),
    (0.1065, -0.018, -0.002, 0.0055, 0.005), (0.1075, -0.020, -0.002, 0.0025, 0.0025),
]
# D 形笑脸外沿，两端嘴角上翘。
MOUTH = [
    (-0.041, 0.010), (-0.038, 0.013), (-0.034, 0.008), (0.034, 0.008), (0.038, 0.013), (0.041, 0.010),
    (0.042, 0.001), (0.040, -0.010), (0.035, -0.020), (0.027, -0.028), (0.017, -0.033), (0.008, -0.035),
    (0.000, -0.0355), (-0.008, -0.035), (-0.017, -0.033), (-0.027, -0.028), (-0.035, -0.020),
    (-0.040, -0.010), (-0.042, 0.001),
]
SMILE = [
    (-0.0335, 0.002), (0.0335, 0.002), (0.0325, -0.008), (0.0285, -0.017), (0.0220, -0.023),
    (0.0130, -0.027), (0.0000, -0.0285), (-0.0130, -0.027), (-0.0220, -0.023), (-0.0285, -0.017),
    (-0.0325, -0.008),
]
# 单位半径的十二边圆珠截面，缩放成纽扣眼和腮红。
BEAD = [(0, -1), (0.50, -0.866), (0.866, -0.50), (1, 0), (0.866, 0.50), (0.50, 0.866), (0, 1)]


def front_stamp(points, inner=-0.025):
    """在 XZ 正视图绘制轮廓，沿 -Y 穿过中层前沿。"""
    return extrude2d(points, -0.115, inner).rot(90, 0, 180)


def bead(scale, rotation, position):
    right = revolve(BEAD, 12).scale(*scale).rot(*rotation).move(*position)
    return right.mirror('x'), right


def build(parts):
    tier1 = revolve(TIER1, 16).scale(1, 0.9322, 1)
    tier2 = revolve(TIER2, 16).scale(1, 0.9368, 1)

    def tier2_skin(factor):
        return tier2.scale(factor).move(0, 0, -0.0050)

    tier3 = revolve(TIER3, 16).scale(1, 0.9357, 1)
    tip = loft([(z, [(cx + rx * cos(k * pi / 8), cy + ry * sin(k * pi / 8)) for k in range(16)])
                for z, cx, cy, rx, ry in TIP])
    plush = union(tier1, tier2.move(0, 0, -0.0050), tier3, tip)

    mouth = front_stamp(MOUTH).intersect(tier2_skin(1.028))
    eyes = bead((0.0056, 0.0038, 0.0056), (32, 0, 12), (0.017, -0.0705, 0.0180))
    # 白色内唇比蓝色外沿向内多伸 1 mm，穿透外沿背面，避免两者背面共面。
    smile = front_stamp(SMILE, -0.024).intersect(tier2_skin(1.038))
    cheeks = bead((0.0102, 0.0040, 0.0054), (30, 0, 34), (0.0415, -0.0668, 0.0130))
    blush = union(*cheeks)

    body = plush.cut(union(mouth, *eyes)).cut(smile).cut(blush)
    solid_part('body', body, material('plush_pink', (1.0, 0.62, 0.88), 0.97))
    face_blue = material('face_blue', (0.17, 0.30, 0.78), 0.91)
    solid_part('face', mouth.cut(smile).cut(blush), face_blue)
    solid_part('face_2', eyes[0].cut(smile).cut(blush), face_blue)
    solid_part('face_3', eyes[1].cut(smile).cut(blush), face_blue)
    solid_part('smile', smile, material('mouth_white', (1, 1, 1), 0.94))
    cheek_mint = material('cheek_mint', (0.88, 0.96, 0.64), 0.95)
    solid_part('cheeks', cheeks[0], cheek_mint)
    solid_part('cheeks_2', cheeks[1], cheek_mint)


if __name__ == '__main__':
    export(build)
