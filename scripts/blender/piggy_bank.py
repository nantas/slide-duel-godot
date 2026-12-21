"""小猪存钱罐：椭球躯干带四只短蹄、前折耳和卷尾，正面嵌入猪鼻、眼睛与高光、鼻孔、腮红和顶部投币口。

源坐标为 Z-up，脸朝 -Y。贴面细节取自略微放大的躯干外皮，因此贴合躯干曲面；躯干切除这些细节占用的体积。
"""

from __future__ import annotations

from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from math import cos, pi, sin

from _export_lib import box, cylinder, export, extrude2d, loft, material, revolve, solid_part, tube, union


RX, RZ = 0.118, 0.093
LIFT = 0.0045
FOOT = [(0, -0.0975), (0.014, -0.0975), (0.019, -0.094), (0.021, -0.083), (0.023, -0.060), (0, -0.060)]
EAR = [
    (0.049, [(0.086, -0.061), (0.094, -0.066), (0.099, -0.059), (0.092, -0.053)]),
    (0.068, [(0.058, -0.068), (0.096, -0.068), (0.103, -0.044), (0.067, -0.034)]),
    (0.084, [(0.040, -0.046), (0.080, -0.056), (0.088, -0.027), (0.052, -0.019)]),
    (0.094, [(0.046, -0.033), (0.068, -0.042), (0.075, -0.024), (0.053, -0.016)]),
]
EAR_FOLD = [(-0.091, 0.054), (-0.097, 0.070), (-0.082, 0.085), (-0.054, 0.086), (-0.048, 0.079), (-0.066, 0.073), (-0.081, 0.063)]
# 卷尾偏向 +Y，使整体 Y 中心保持为 0。
TAIL = [
    (0, 0.095, -0.004), (0.003, 0.110, -0.008), (0.013, 0.117, -0.014), (0.024, 0.1185, -0.013),
    (0.031, 0.1182, -0.004), (0.028, 0.1175, 0.007), (0.018, 0.1165, 0.012), (0.009, 0.1165, 0.006),
    (0.010, 0.117, -0.003),
]
SNOUT = [
    (0, -0.1225), (0.036, -0.1225), (0.046, -0.1205), (0.053, -0.1155), (0.057, -0.1075),
    (0.057, -0.0965), (0.052, -0.0845), (0.040, -0.0765), (0, -0.0765),
]
# 右眼带向外的睫毛短划，正视图中 local -X 经 rot(90, 0, 180) 翻到 +X 外沿。
EYE = [(0.008, 0.016), (-0.008, 0.016), (-0.008, 0.036), (-0.014, 0.036), (-0.014, 0.041), (-0.008, 0.041), (-0.008, 0.049), (0.008, 0.049)]
GLINT = [(-0.001, 0.036), (-0.007, 0.036), (-0.007, 0.042), (-0.001, 0.042)]
NOSTRIL = [(0.014, -0.034), (0.017, -0.037), (0.024, -0.037), (0.027, -0.034), (0.027, -0.016), (0.024, -0.013), (0.017, -0.013), (0.014, -0.016)]


def front_stamp(points, outer, inner):
    """在 XZ 正视图绘制轮廓，沿 -Y 拉伸。rot(90, 0, 180) 把局部 (x, y, z) 映射为 (-x, z, y)。"""
    return extrude2d(points, outer, inner).rot(90, 0, 180)


def pair(solid):
    """返回关于 x=0 对称的一对实体，-X 侧在前。"""
    low, high = solid.bounds()
    return (solid, solid.mirror('x')) if low[0] + high[0] < 0 else (solid.mirror('x'), solid)


def build(parts):
    profile = [(0, -RZ)] + [(RX * cos(k * pi / 12), RZ * sin(k * pi / 12)) for k in range(-5, 6)] + [(0, RZ)]
    core = revolve(profile, 16).scale(1, 0.8814, 1)

    def skin(factor):
        return core.scale(factor).move(0, 0, LIFT)

    body = core.move(0, 0, LIFT)
    foot = revolve(FOOT, 10).scale(1, 0.92, 1)
    feet = [foot.move(sx * x, y, 0) for x, y in ((0.038, -0.033), (0.039, 0.037)) for sx in (-1, 1)]
    ear = loft(EAR)
    inner_ear = front_stamp(EAR_FOLD, -0.084, -0.028).intersect(ear.move(0, -0.0018, 0))
    shell = union(body, ear, ear.mirror('x'), *feet, tube(TAIL, 0.0052))

    snout = revolve(SNOUT, 16).scale(1, 0.70, 1).rot(90, 0, 180).move(0, 0, -0.024)
    eyes = pair(front_stamp(EYE, -0.130, -0.045).rot(0, 0, 22).intersect(skin(1.019)))
    glints = pair(front_stamp(GLINT, -0.130, -0.045).rot(0, 0, 22).intersect(skin(1.026)))
    nostrils = pair(front_stamp(NOSTRIL, -0.1240, -0.1200))
    slot = box(0.026, 0.068, 0.034).bevel('all', 0.0006).move(0, 0.022, 0.095).intersect(skin(1.013))
    # 腮红圆柱沿 46° 侧前方法线插入，在外皮上截出正圆。
    cheek = cylinder(0.0125, 0.050, 12, 'y').move(0, -0.105, -0.006).rot(0, 0, 46)
    cheeks = pair(cheek.intersect(skin(1.015)))
    ear_folds = pair(inner_ear)
    highlights = union(*glints)
    details = union(*eyes, *nostrils, slot)

    ear_inner = material('ear_inner', (0.68, 0.20, 0.32), 0.86)
    solid_part('ear_fold', ear_folds[0], ear_inner)
    solid_part('ear_fold_2', ear_folds[1], ear_inner)
    shell = shell.cut(snout).cut(union(*ear_folds)).cut(details).cut(union(*cheeks)).cut(highlights)
    solid_part('shell', shell, material('body_pink', (1.0, 0.58, 0.70), 0.83))
    solid_part('snout', snout.cut(details), material('snout_pink', (1.0, 0.68, 0.77), 0.84))
    eye_white = material('eye_white', (1, 1, 1), 0.89)
    solid_part('highlights', glints[0], eye_white)
    solid_part('highlights_2', glints[1], eye_white)
    dark = material('detail_dark', (0.31, 0.12, 0.21), 0.92)
    for name, solid in zip(('details', 'details_2', 'details_3', 'details_4', 'details_5'), (*eyes, *nostrils, slot)):
        solid_part(name, solid.cut(highlights), dark)
    cheek_pink = material('cheek_pink', (0.89, 0.36, 0.50), 0.90)
    solid_part('cheeks', cheeks[0], cheek_pink)
    solid_part('cheeks_2', cheeks[1], cheek_pink)


if __name__ == '__main__':
    export(build)
