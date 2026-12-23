"""企鹅不倒翁。Z 向上，脸朝 -Y。水滴形外壳、心形白腹和前掠的翼片。"""

from __future__ import annotations

from math import radians
from pathlib import Path
import sys

from mathutils.bvhtree import BVHTree
from mathutils.geometry import barycentric_transform

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import export, extrude2d, loft, material, revolve, solid_part, union


# 配重弧底向上展开到最宽处。金边与上下两段共用同一个十二边截面。
BASE = [(0.017, -0.120), (0.047, -0.112), (0.071, -0.095), (0.086, -0.074), (0.090, -0.057)]
RIM = [(0.090, -0.057), (0.090, -0.052)]
# 高度、半宽、半深，单位米。前胸逐渐展开成两眼的落脚面，后背一直保持弧形。
BODY = [
    (-0.052, 0.081, 0.0925), (-0.032, 0.082, 0.091), (-0.008, 0.078, 0.086),
    (0.029, 0.066, 0.0745), (0.081, 0.062, 0.0685), (0.106, 0.047, 0.050), (0.120, 0.022, 0.023),
]
WAIST = [(0.50, -0.8660254), (0.8660254, -0.50), (1, 0), (0.8660254, 0.50), (0.50, 0.8660254)]
CHEEK = [(0.62, -1), (0.92, -0.55), (1, 0), (0.89, 0.51), (0.53, 0.87)]
# 白腹上沿向两眼之间下探，收腰处与翼根保持间距。
BIB = [
    (0, -0.047), (0.043, -0.046), (0.062, -0.038), (0.066, -0.022), (0.055, 0.011),
    (0.050, 0.029), (0.053, 0.065), (0.045, 0.081), (0.032, 0.088), (0.020, 0.087), (0, 0.073),
]
# 截面中心由肩向前下方展开。翼尖与腹部留空，正面可见两侧凹口。
FIN = [
    (-0.035, 0.102, -0.022, 0.005, 0.009), (-0.025, 0.100, -0.018, 0.010, 0.018),
    (0.006, 0.092, -0.009, 0.013, 0.023), (0.038, 0.073, 0.000, 0.015, 0.021),
    (0.052, 0.061, 0.002, 0.009, 0.012),
]
WING_SECTION = [(0.38, -1), (1, -0.42), (1, 0.45), (0.38, 1), (-0.65, 0.76), (-1, 0), (-0.65, -0.76)]
# 喙的中脊前伸，下颚短于上颚。
BEAK = [(0.021, -0.064), (0.022, -0.077), (0.008, -0.0925),
        (-0.008, -0.0925), (-0.022, -0.077), (-0.021, -0.064)]


def soften(obj):
    obj.data.shade_smooth()
    obj.data.set_sharp_from_angle(angle=radians(44))


def shell_normals(source, *objects):
    # 在切分前的整壳上插值。两色边界和翼根处的新顶点也能接续同一片高光。
    triangles = source.loop_triangles
    surface = BVHTree.FromPolygons([v.co for v in source.vertices], [t.vertices for t in triangles],
                                   all_triangles=True)
    for obj in objects:
        mesh = obj.data
        mesh.shade_smooth()
        normals = []
        for vertex in mesh.vertices:
            point, _, index, distance = surface.find_nearest(vertex.co)
            if distance > 1e-6:
                normals.append(vertex.normal)
                continue
            a, b, c = (source.vertices[i] for i in triangles[index].vertices)
            normal = barycentric_transform(point, a.co, b.co, c.co, a.normal, b.normal, c.normal)
            normals.append(normal.normalized())
        mesh.normals_split_custom_set_from_vertices(normals)


def build(parts):
    base = revolve(BASE, 12).scale(0.90, 0.0925 / 0.090, 1)
    rim = revolve(RIM, 12).scale(0.90, 0.0925 / 0.090, 1)
    sections = []
    for z, rx, ry in BODY:
        blend = max(0, min(1, (z + 0.052) / 0.081))
        right = [(x + (u - x) * blend, y + (v - y) * blend) for (x, y), (u, v) in zip(WAIST, CHEEK)]
        outline = [(0, -1)] + right + [(0, 1)] + [(-x, y) for x, y in reversed(right)]
        sections.append((z, [(x * rx, y * ry) for x, y in outline]))
    body = loft(sections)
    outline = BIB + [(-x, z) for x, z in reversed(BIB[1:-1])]
    stamp = extrude2d(outline, -0.100, -0.035).rot(90, 0, 180)
    belly = body.intersect(stamp)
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

    shell = body.cut(stamp).cut(union(*fins))
    gold = material('beak', (1.0, 0.65, 0.16), 0.38)
    soften(solid_part('base_blue', base, material('base_blue', (0.27, 0.40, 0.80), 0.36)))
    solid_part('base_rim', rim, gold)
    coat = solid_part('body', shell, material('body_black', (0.115, 0.145, 0.30), 0.40))
    bib = solid_part('belly', belly.cut(beak), material('belly_white', (1.0, 0.965, 0.90), 0.42))
    shell_normals(body.mesh, coat, bib)
    solid_part('beak', beak, gold)
    fin_blue = material('fin_blue', (0.21, 0.24, 0.51), 0.38)
    black = material('eye_black', (0.09, 0.075, 0.16), 0.31)
    white = material('eye_highlight', (1, 1, 1), 0.30)
    for i, suffix in enumerate(('', '_2')):
        soften(solid_part('fin' + suffix, fins[i], fin_blue))
        solid_part('eyes' + suffix, eyes[i], black)
        solid_part('highlights' + suffix, glints[i], white)


if __name__ == '__main__':
    export(build)
