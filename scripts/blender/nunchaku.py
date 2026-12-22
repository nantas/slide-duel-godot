"""双截棍的八棱木柄向吊环渐收，两根木柄共用椭圆链节模板。"""

from __future__ import annotations

from math import cos, hypot, pi, radians, sin, tau
from pathlib import Path
import sys

import bpy

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import export, material, to_blender


def mesh(name, vertices, faces, materials, parent=None):
    data = bpy.data.meshes.new(name)
    data.from_pydata([to_blender(v) for v in vertices], [], faces)
    for mat in materials:
        data.materials.append(mat)
    obj = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    return obj


def stick(name, position, wood, walnut, silver):
    part = bpy.data.objects.new(name, None)
    part.location = to_blender(position)
    bpy.context.scene.collection.objects.link(part)
    # 自由端用短银帽和宽木带，链端的长银帽向吊环收肩。
    # 截面依次为高度、内切圆半径（毫米）和到下一截面的材质编号。
    profile = [
        (-134, 24, 2), (-126, 31, 2), (-114, 31, 2), (-111, 29, 0),
        (-96, 29, 1), (-72, 29, 0), (66, 26, 1), (81, 26, 0),
        (94, 27, 2), (99, 31, 2), (118, 31, 2), (130, 25, 2), (134, 20, 2),
    ]
    vertices, faces = [], []
    for row, (height, apothem, _) in enumerate(profile):
        radius = apothem / (1000 * cos(pi / 8))
        for i in range(8):
            theta = (i + 0.5) * tau / 8
            vertices.append((radius * cos(theta), height / 1000, radius * sin(theta)))
            if row:
                a, b = (row - 1) * 8 + i, (row - 1) * 8 + (i + 1) % 8
                faces.append((a, a + 8, b + 8, b))
    faces.extend([tuple(range(8)), tuple(reversed(range(len(vertices) - 8, len(vertices))))])
    obj = mesh('Octagon', vertices, faces, [wood, walnut, silver], part)
    obj.data.shade_smooth()
    obj.data.set_sharp_from_angle(angle=radians(32))
    for face in obj.data.polygons:
        face.material_index = profile[face.index // 8][2]

    path = [(0.013, 0.133, 1, 0)]
    for i in range(9):
        theta = pi * i / 8
        path.append((0.013 * cos(theta), 0.147 + 0.013 * sin(theta), cos(theta), sin(theta)))
    path.append((-0.013, 0.133, -1, 0))
    eyelet = tube('Eyelet', path, 0.006, silver, part)
    eyelet.data.shade_smooth()


def tube(name, path, radius, mat, parent=None, closed=False):
    """沿 XY 平面路径扫出八边形截面的金属环。"""
    vertices, faces = [], []
    for row, (x, y, nx, ny) in enumerate(path):
        scale = radius / hypot(nx, ny)
        for i in range(8):
            theta = tau * i / 8
            vertices.append((x + nx * scale * cos(theta), y + ny * scale * cos(theta), radius * sin(theta)))
            if closed or row + 1 < len(path):
                a, b = row * 8, (row + 1) % len(path) * 8
                j = (i + 1) % 8
                faces.append((a + i, b + i, b + j, a + j))
    return mesh(name, vertices, faces, [mat], parent)


def build(parts):
    wood = material('Honey wood', (0.86, 0.55, 0.23), 0.48)
    walnut = material('Walnut bands', (0.43, 0.23, 0.13), 0.52)
    silver = material('Silver caps', (0.80, 0.85, 0.91), 0.34, 0.72)
    steel = material('Link steel', (154 / 255, 168 / 255, 186 / 255), 0.38, 0.68)
    for name, spec in parts.items():
        stick(name, spec['position'], wood, walnut, silver)
    ellipse = [(0.0155 * cos(t), 0.010 * sin(t), 0.010 * cos(t), 0.0155 * sin(t))
               for t in (tau * i / 16 for i in range(16))]
    link = tube('chain_link', ellipse, 0.0045, steel, closed=True)
    link.location = to_blender((0, 0.134, 0))


if __name__ == '__main__':
    export(build)
