"""热狗的两个刚体。面包沿 X 轴开槽，芥末随红肠一起滚动。"""

from __future__ import annotations

from math import cos, radians, sin, tau
from pathlib import Path
import sys

import bpy

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import export, part, srgb_to_linear


def color(rgb):
    return tuple(srgb_to_linear(c / 255) for c in bytes.fromhex(rgb))


def bun(position):
    # 从底面向上绕过一侧的烤皮，回到内瓤。截面为 (Z, Y)，单位毫米。
    arch = [(8, -27), (22, -24), (34, -18)]
    crust = arch + [(42, -9), (42, 9), (40, 20), (35, 26)]
    wall = crust + [(31, 27), (27, 24), (24.5, 17), (24.5, -9)]
    profile = wall + [(-z, y) for z, y in reversed(wall)]
    # 两头向槽底收拢，保留 49 mm 槽宽和 2.5 mm 装配间隙。
    end = [(51, 1), (66, 0.90), (76, 0.64), (82, 0.26)]
    vertices, faces, crumb = [], [], set()
    count = len(profile)
    for x, scale in [(-x, s) for x, s in reversed(end)] + end:
        start = len(vertices)
        for index, (z, y) in enumerate(profile):
            # 槽宽以内只收高度，避免窄底在首尾向两侧分叉。
            side = max(-24.5, min(z, 24.5))
            height = (y + 9) * scale - 9
            depth = side + (z - side) * scale
            vertices.append((x / 1000, height / 1000, depth / 1000))
            if start:
                i = start + index
                j = start + (index + 1) % count
                if len(crust) <= index < count - len(crust) - 1:
                    crumb.add(len(faces))
                faces.append((i - count, i, j, j - count))
    faces.extend([tuple(range(count)), tuple(reversed(range(start, start + count)))])
    part('bun', position, vertices, faces, [
        ('crust', color('F39B37'), 0.72), ('crumb', color('FFE2A1'), 0.86),
    ], crumb)
    mesh = bpy.data.meshes['bun']
    mesh.set_sharp_from_angle(angle=radians(43))
    # 拱底各折面、槽底和两端的切面保持平整。
    for face in mesh.polygons:
        edge = face.index % count
        if (face.index >= len(faces) - 2 or edge == len(wall) - 1
                or edge < len(arch) or edge >= count - 1 - len(arch)):
            face.use_smooth = False


def tube(vertices, faces, rings, sides):
    start = len(vertices)
    for ring in rings:
        base = len(vertices)
        vertices.extend((x / 1000, y / 1000, z / 1000) for x, y, z in ring)
        if base > start:
            for index in range(sides):
                i = base + index
                j = base + (index + 1) % sides
                faces.append((i - sides, j - sides, j, i))
    faces.extend([tuple(reversed(range(start, start + sides))), tuple(range(base, base + sides))])


def sausage(position):
    vertices, faces = [], []
    # 半球两端留小平面，圆周的四个极点对齐胶囊碰撞体。
    cap = [(68, 22), (76.4, 20.3), (83.6, 15.6), (88.3, 8.4), (90, 2)]
    rings = []
    for x, r in [(-x, r) for x, r in reversed(cap)] + cap:
        rings.append([(x, r * cos(i * tau / 16), r * sin(i * tau / 16)) for i in range(16)])
    tube(vertices, faces, rings, 16)

    # 绕肠轴摆动三次。斜段加宽，弯头收窄，截面下沿埋入红肠，两头逐渐收尖。
    first = len(faces)
    wave = []
    for i in range(-2, 39):
        phase = i * tau / 12
        scale = (1, 0.78, 0.28)[max(0, abs(i - 18) - 18)]
        x = (i - 18) * 3.4
        angle = 0.49 * sin(phase)
        width = (0.20 + 0.13 * cos(phase) ** 2) * scale
        ring = []
        for j in range(8):
            theta = j * tau / 8
            radius = 21 + scale * (2.5 + 6 * cos(theta))
            around = angle + width * sin(theta)
            ring.append((x, radius * cos(around), radius * sin(around)))
        wave.append(ring)
    tube(vertices, faces, wave, 8)
    part('sausage', position, vertices, faces, [
        ('frankfurter', color('DA4934'), 0.40), ('mustard', color('FFDC24'), 0.34),
    ], range(first, len(faces)))


def build(parts):
    bun(parts['bun']['position'])
    sausage(parts['sausage']['position'])


if __name__ == '__main__':
    export(build)
