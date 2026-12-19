"""移植 nantas/slide-duel 的八棱木棍、金属吊环和可复用的椭圆链节。"""

from __future__ import annotations

from math import cos, hypot, pi, sin, tau
from pathlib import Path
import sys

import bpy

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import export, to_blender


def material(name, rgb, roughness, metallic=0):
    linear = [((value / 255 + 0.055) / 1.055) ** 2.4 for value in bytes.fromhex(rgb)]
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    inputs = mat.node_tree.nodes.get('Principled BSDF').inputs
    inputs['Base Color'].default_value = (*linear, 1)
    inputs['Roughness'].default_value = roughness
    inputs['Metallic'].default_value = metallic
    return mat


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
    # 毫米截面的高度、内切圆半径和到下一截面的材质编号。
    profile = [
        (-134, 23, 2), (-124, 31, 2), (-109, 31, 2), (-108, 29, 0),
        (-91, 29, 1), (-80, 29, 0), (-71, 29, 1), (-60, 29, 0),
        (60, 29, 1), (71, 29, 0), (80, 29, 1), (91, 29, 0),
        (108, 29, 2), (109, 31, 2), (124, 31, 2), (134, 23, 2),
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
    for face in obj.data.polygons:
        face.material_index = profile[face.index // 8][2]

    path = [(0.013, 0.133, 1, 0)]
    for i in range(13):
        theta = pi * i / 12
        path.append((0.013 * cos(theta), 0.147 + 0.013 * sin(theta), cos(theta), sin(theta)))
    path.append((-0.013, 0.133, -1, 0))
    tube('Eyelet', path, 0.006, silver, part)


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
    wood = material('Honey wood', 'B8743B', 0.48)
    walnut = material('Walnut bands', '8C5225', 0.52)
    silver = material('Silver caps', 'C2CDD9', 0.34, 0.72)
    steel = material('Link steel', '9AA8BA', 0.38, 0.68)
    for name, spec in parts.items():
        stick(name, spec['position'], wood, walnut, silver)
    ellipse = [(0.0155 * cos(t), 0.010 * sin(t), 0.010 * cos(t), 0.0155 * sin(t))
               for t in (tau * i / 16 for i in range(16))]
    link = tube('chain_link', ellipse, 0.0045, steel, closed=True)
    link.location = to_blender((0, 0.134, 0))


if __name__ == '__main__':
    export(build)
