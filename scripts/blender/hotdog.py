"""热狗的两个局部网格。槽底和两侧沿 X 贯通，芥末与香肠共用刚体。"""

from __future__ import annotations

from math import cos, pi, sin, sqrt
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import export, part


def bun(position):
    # (Z, Y) 毫米截面。端部仅收窄外皮，保留内侧 49 mm 槽宽和底面高度。
    profile = [
        (-29, -27), (29, -27), (35, -26), (39, -23), (41, -18), (42, -9),
        (42, 12), (41, 19), (38, 24), (34, 27), (30, 26), (27, 23),
        (25, 18), (24.5, 12), (24.5, -9), (-24.5, -9), (-24.5, 12),
        (-25, 18), (-27, 23), (-30, 26), (-34, 27), (-38, 24), (-41, 19),
        (-42, 12), (-42, -9), (-41, -18), (-39, -23), (-35, -26),
    ]
    rings = [(60, 1), (69, 0.97), (75, 0.88), (79, 0.74), (81, 0.55), (82, 0.32)]
    vertices, faces, crumb = [], [], set()
    count = len(profile)
    for x, scale in [(-x, s) for x, s in reversed(rings)] + rings:
        start = len(vertices)
        for index, (z, y) in enumerate(profile):
            side = 24.5 if z > 0 else -24.5
            vertices.append((x / 1000, ((y + 9) * scale - 9) / 1000, (side + (z - side) * scale) / 1000))
            if start:
                i = start + index
                j = start + (index + 1) % count
                if 10 <= index < 19:
                    crumb.add(len(faces))
                faces.append((i - count, i, j, j - count))
    faces.extend([tuple(range(count)), tuple(reversed(range(start, start + count)))])
    part('bun', position, vertices, faces, [
        ('crust', (0.82, 0.31, 0.054), 0.76), ('crumb', (1.0, 0.755, 0.405), 0.91),
    ], crumb)


def tube(vertices, faces, rings, sides):
    start = len(vertices)
    for x, y, z, radius in rings:
        base = len(vertices)
        for index in range(sides):
            angle = 2 * pi * index / sides
            vertices.append((x, y + radius * cos(angle), z + radius * sin(angle)))
            if base > start:
                i = base + index
                j = base + (index + 1) % sides
                faces.append((i - sides, j - sides, j, i))
    faces.extend([tuple(reversed(range(start, start + sides))), tuple(range(base, base + sides))])


def sausage(position):
    vertices, faces = [], []
    # 半球端帽末端留一个小平面，避免极点出现零面积面。
    cap = [(0.068 + 0.022 * sin(i * pi / 20), 0, 0, 0.022 * cos(i * pi / 20)) for i in range(10)]
    cap.append((0.09, 0, 0, 0.0008))
    tube(vertices, faces, [(-x, y, z, r) for x, y, z, r in reversed(cap)] + cap, 32)
    first = len(faces)
    wave = []
    for i in range(129):
        z = 0.0105 * sin(8 * pi * i / 128)
        y = sqrt(0.022 ** 2 - z ** 2) + 0.0035
        wave.append((0.136 * (i / 128 - 0.5), y, z, 0.004))
    tube(vertices, faces, wave, 12)
    part('sausage', position, vertices, faces, [
        ('frankfurter', (0.67, 0.061, 0.026), 0.4), ('mustard', (1.0, 0.665, 0.012), 0.31),
    ], range(first, len(faces)))


def build(parts):
    bun(parts['bun']['position'])
    sausage(parts['sausage']['position'])


if __name__ == '__main__':
    export(build)
