"""仅由离线 Blender 运行的建模与导出工具。

实体建模（`box`、`revolve`、布尔运算等）使用 Blender 的米制 Z-up 坐标，导出时转为 glTF 的 Y-up：
glTF 坐标为 (x, z, -y)。热狗和双截棍的顶点表沿用 glTF 坐标，由 `to_blender` 转换。
"""

from __future__ import annotations

from collections import deque
import json
from math import cos, isfinite, radians, sin, tau
import sys

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector


# 共面贴合时，精确布尔求交只剩数值误差级的薄片。按体积与等效厚度 2V/S 区分真实重叠。
OVERLAP_VOLUME = 1e-12
OVERLAP_THICKNESS = 1e-5
DEGENERATE_AREA = 1e-12
# 导出为 float32 后面积会再缩小，先翻转略大于退化阈值的狭长三角形。
SLIVER_AREA = 1e-10
SLIVER_VOLUME = 1e-11
WELD_DISTANCE = 1e-8
UV_TILE = 0.25
_SOLID_PARTS = []
_MATERIALS = {}


def to_blender(point):
    x, y, z = point
    return x, -z, y


def srgb_to_linear(value):
    return value / 12.92 if value <= 0.04045 else ((value + 0.055) / 1.055) ** 2.4


def material(name, color, roughness, metallic=0.0):
    """按名称复用的纯色材质。`color` 为 sRGB，写入 Blender 前转为线性值。"""
    if name in _MATERIALS:
        return _MATERIALS[name]
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    inputs = mat.node_tree.nodes.get('Principled BSDF').inputs
    inputs['Base Color'].default_value = (*(srgb_to_linear(c) for c in color), 1)
    inputs['Roughness'].default_value = roughness
    inputs['Metallic'].default_value = metallic
    _MATERIALS[name] = mat
    return mat


def _planar(face):
    origin, normal = face.verts[0].co, face.normal
    return all(abs((v.co - origin).dot(normal)) < 1e-9 for v in face.verts)


class Solid:
    """封闭网格的不可变包装。每个操作返回新实体，原实体可继续复用。"""

    def __init__(self, mesh):
        self.mesh = mesh

    @classmethod
    def from_bmesh(cls, bm):
        # 先固定非平面四边形的对角线，布尔求解与最终导出才使用同一曲面。
        bm.normal_update()
        bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if not _planar(f)], quad_method='BEAUTY')
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        mesh = bpy.data.meshes.new('solid')
        bm.to_mesh(mesh)
        bm.free()
        return cls(mesh)

    def _bmesh(self):
        bm = bmesh.new()
        bm.from_mesh(self.mesh)
        return bm

    def transform(self, matrix):
        mesh = self.mesh.copy()
        mesh.transform(matrix)
        if matrix.to_3x3().determinant() < 0:
            bm = bmesh.new()
            bm.from_mesh(mesh)
            bmesh.ops.reverse_faces(bm, faces=bm.faces)
            bm.to_mesh(mesh)
            bm.free()
        return Solid(mesh)

    def move(self, x, y, z):
        return self.transform(Matrix.Translation((x, y, z)))

    def rot(self, rx, ry, rz):
        """角度制欧拉角，依次绕世界 X、Y、Z 轴旋转。"""
        return self.transform(Euler((radians(rx), radians(ry), radians(rz)), 'XYZ').to_matrix().to_4x4())

    def scale(self, sx, sy=None, sz=None):
        sy = sx if sy is None else sy
        sz = sx if sz is None else sz
        return self.transform(Matrix.Diagonal((sx, sy, sz, 1)))

    def mirror(self, axis):
        factors = [1, 1, 1]
        factors['xyz'.index(axis)] = -1
        return self.scale(*factors)

    def bounds(self):
        points = [v.co for v in self.mesh.vertices]
        return [min(p[i] for p in points) for i in range(3)], [max(p[i] for p in points) for i in range(3)]

    def align(self, axis, mode, value):
        index = 'xyz'.index(axis)
        low, high = self.bounds()
        current = {'min': low[index], 'max': high[index], 'center': (low[index] + high[index]) / 2}[mode]
        offset = [0, 0, 0]
        offset[index] = value - current
        return self.move(*offset)

    def fit(self, size, center):
        """按实测包围盒缩放并居中，用于体素重建等尺寸不可预知的造型。"""
        low, high = self.bounds()
        factors = [s / (b - a) for s, a, b in zip(size, low, high)]
        middle = [(a + b) / 2 for a, b in zip(low, high)]
        solid = self.move(*(-m for m in middle)).scale(*factors)
        return solid.move(*center)

    def bevel(self, edges, width, segments=1):
        """倒角选定棱边。`edges` 为 all、vertical、top_rim 或 bottom_rim。"""
        bm = self._bmesh()
        z_min = min(v.co.z for v in bm.verts)
        z_max = max(v.co.z for v in bm.verts)

        def chosen(edge):
            a, b = (v.co for v in edge.verts)
            if edges == 'all':
                return True
            if edges == 'vertical':
                return abs(a.x - b.x) < 1e-9 and abs(a.y - b.y) < 1e-9
            level = z_max if edges == 'top_rim' else z_min
            return abs(a.z - level) < 1e-9 and abs(b.z - level) < 1e-9

        geom = [e for e in bm.edges if chosen(e)]
        if not geom:
            raise ValueError(f'没有可倒角的 {edges} 棱边')
        bmesh.ops.bevel(bm, geom=geom, offset=width, offset_type='OFFSET', segments=segments,
                        profile=0.5, affect='EDGES', clamp_overlap=True)
        return Solid.from_bmesh(bm)

    def _modified(self, kind, **settings):
        obj = bpy.data.objects.new('work', self.mesh.copy())
        bpy.context.scene.collection.objects.link(obj)
        operands = []
        modifier = obj.modifiers.new('work', kind)
        for key, value in settings.items():
            if isinstance(value, Solid):
                operand = bpy.data.objects.new('operand', value.mesh.copy())
                bpy.context.scene.collection.objects.link(operand)
                operands.append(operand)
                value = operand
            setattr(modifier, key, value)
        depsgraph = bpy.context.evaluated_depsgraph_get()
        mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(depsgraph))
        for item in [obj, *operands]:
            data = item.data
            bpy.data.objects.remove(item)
            bpy.data.meshes.remove(data)
        mesh.materials.clear()
        return Solid(mesh)

    def _boolean(self, other, operation):
        result = self._modified('BOOLEAN', operation=operation, solver='MANIFOLD', object=other)
        # 共面切割会留下零厚度的残片壳，按体积剔除。
        bm = result._bmesh()
        bm.verts.index_update()
        for shell in _components(bm):
            faces = {f for v in shell for f in v.link_faces}
            volume = sum(f.calc_center_median().dot(f.normal) * f.calc_area() for f in faces) / 3
            if abs(volume) < SLIVER_VOLUME:
                bmesh.ops.delete(bm, geom=shell, context='VERTS')
        bm.to_mesh(result.mesh)
        bm.free()
        return result

    def add(self, other):
        return self._boolean(other, 'UNION')

    def cut(self, other):
        return self._boolean(other, 'DIFFERENCE')

    def intersect(self, other):
        return self._boolean(other, 'INTERSECT')

    def remesh(self, voxel_size):
        return self._modified('REMESH', mode='VOXEL', voxel_size=voxel_size)

    def decimate(self, faces):
        triangles = sum(len(p.vertices) - 2 for p in self.mesh.polygons)
        return self._modified('DECIMATE', decimate_type='COLLAPSE', ratio=min(1.0, faces / triangles))


def union(*solids):
    result = solids[0]
    for solid in solids[1:]:
        result = result.add(solid)
    return result


def half(solid, side):
    """取 x=0 一侧的闭壳。`side` 为 -1 或 1。"""
    return solid.intersect(box(1, 1, 1).move(side * 0.5, 0, 0))


def box(sx, sy, sz):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    bmesh.ops.scale(bm, vec=(sx, sy, sz), verts=bm.verts)
    return Solid.from_bmesh(bm)


def _ring(bm, points):
    return [bm.verts.new(p) for p in points]


def _bridge(bm, lower, upper):
    count = len(lower)
    for i in range(count):
        j = (i + 1) % count
        bm.faces.new((lower[i], lower[j], upper[j], upper[i]))


def revolve(profile, segments):
    """绕 Z 轴旋转 (r, z) 截面。半径为 0 的端点收为极点，首个顶点位于 +X。"""
    bm = bmesh.new()
    rows = []
    for r, z in profile:
        if r == 0:
            rows.append([bm.verts.new((0, 0, z))])
        else:
            rows.append(_ring(bm, [(r * cos(tau * k / segments), r * sin(tau * k / segments), z)
                                   for k in range(segments)]))
    for lower, upper in zip(rows, rows[1:]):
        if len(lower) == 1 and len(upper) == 1:
            raise ValueError('截面不能连续经过轴线')
        if len(lower) == 1 or len(upper) == 1:
            pole, ring = (lower[0], upper) if len(lower) == 1 else (upper[0], lower)
            for i in range(segments):
                bm.faces.new((pole, ring[i], ring[(i + 1) % segments]))
        else:
            _bridge(bm, lower, upper)
    for row in (rows[0], rows[-1]):
        if len(row) > 1:
            bm.faces.new(row)
    return Solid.from_bmesh(bm)


def cylinder(radius, height, segments, axis='z'):
    solid = revolve([(0, -height / 2), (radius, -height / 2), (radius, height / 2), (0, height / 2)], segments)
    return {'z': solid, 'y': solid.rot(-90, 0, 0), 'x': solid.rot(0, 90, 0)}[axis]


def extrude2d(points, z0, z1):
    """把 XY 平面多边形沿 Z 拉伸到 [z0, z1]。"""
    return loft([(z0, points), (z1, points)])


def loft(sections):
    """按 Z 高度依次连接顶点数相同的截面，两端封面。"""
    bm = bmesh.new()
    rows = [_ring(bm, [(x, y, z) for x, y in ring]) for z, ring in sections]
    for lower, upper in zip(rows, rows[1:]):
        _bridge(bm, lower, upper)
    bm.faces.new(rows[0])
    bm.faces.new(rows[-1])
    return Solid.from_bmesh(bm)


def tube(points, radius, sides=12):
    """沿折线扫掠圆截面，用平行移动标架避免截面扭转，两端封面。"""
    path = [Vector(p) for p in points]
    tangents = []
    for i in range(len(path)):
        a, b = path[max(i - 1, 0)], path[min(i + 1, len(path) - 1)]
        tangents.append((b - a).normalized())
    normal = tangents[0].orthogonal().normalized()
    bm = bmesh.new()
    rows = []
    for i, (point, tangent) in enumerate(zip(path, tangents)):
        if i:
            normal = (normal - tangent * normal.dot(tangent)).normalized()
        binormal = tangent.cross(normal)
        rows.append(_ring(bm, [point + radius * (cos(tau * k / sides) * normal + sin(tau * k / sides) * binormal)
                               for k in range(sides)]))
    for lower, upper in zip(rows, rows[1:]):
        _bridge(bm, lower, upper)
    bm.faces.new(rows[0])
    bm.faces.new(rows[-1])
    return Solid.from_bmesh(bm)


def _unwrap(bm):
    # 按面法线主轴做盒式投影。游戏内贴图使用三平面映射，UV 只供导入器和工具链使用。
    layer = bm.loops.layers.uv.verify()
    for face in bm.faces:
        axis = max(range(3), key=lambda i: abs(face.normal[i]))
        u, v = [(1, 2), (0, 2), (0, 1)][axis]
        for loop in face.loops:
            loop[layer].uv = (loop.vert.co[u] / UV_TILE, loop.vert.co[v] / UV_TILE)


def _flip_slivers(bm):
    # 布尔结果的多边形含共线顶点时，三角化会产生零面积三角形。翻转其最长边即可消除。
    for _ in range(len(bm.faces)):
        slivers = [f for f in bm.faces if f.calc_area() <= SLIVER_AREA]
        if not slivers:
            return
        for face in slivers:
            edges = sorted(face.edges, key=lambda e: e.calc_length(), reverse=True)
            if any(bmesh.ops.rotate_edges(bm, edges=[edge], use_ccw=False)['edges'] for edge in edges[:1]):
                break
        else:
            return


def solid_part(name, solid, mat):
    """登记一个顶点已烘焙到物品坐标系的单材质部件，平直着色并展开 UV。"""
    bm = bmesh.new()
    bm.from_mesh(solid.mesh)
    # 布尔求解在对称面上可能留下相距约 1e-10 m 的重复顶点，先焊接再三角化。
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=WELD_DISTANCE)
    bmesh.ops.triangulate(bm, faces=bm.faces, quad_method='BEAUTY', ngon_method='BEAUTY')
    _flip_slivers(bm)
    bm.normal_update()
    _unwrap(bm)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)
    mesh.shade_flat()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    _SOLID_PARTS.append(obj)
    return obj


def _components(bm):
    seen, shells = set(), []
    for start in bm.verts:
        if start.index in seen:
            continue
        shell = [start]
        queue = deque(shell)
        seen.add(start.index)
        while queue:
            vert = queue.popleft()
            for edge in vert.link_edges:
                other = edge.other_vert(vert)
                if other.index not in seen:
                    seen.add(other.index)
                    queue.append(other)
                    shell.append(other)
        shells.append(shell)
    return shells


def check_solid_parts():
    """部件须为单个封闭流形，无退化面，部件之间不重叠。"""
    errors = []
    for obj in _SOLID_PARTS:
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bm.verts.index_update()
        if any(not all(isfinite(c) for c in v.co) for v in bm.verts):
            errors.append(f'{obj.name} 含非有限顶点')
        if any(not e.is_manifold for e in bm.edges) or any(not v.is_manifold for v in bm.verts):
            errors.append(f'{obj.name} 不是封闭流形')
        if any(not e.is_contiguous for e in bm.edges):
            errors.append(f'{obj.name} 法线方向不一致')
        if any(f.calc_area() <= DEGENERATE_AREA for f in bm.faces):
            errors.append(f'{obj.name} 含退化面')
        shells = len(_components(bm))
        if shells != 1:
            errors.append(f'{obj.name} 含 {shells} 个分离壳')
        if bm.calc_volume(signed=True) <= 0:
            errors.append(f'{obj.name} 体积非正或法线朝内')
        bm.free()
    for i, a in enumerate(_SOLID_PARTS):
        for b in _SOLID_PARTS[i + 1:]:
            if not _boxes_touch(a, b):
                continue
            overlap = Solid(a.data).intersect(Solid(b.data))
            bm = bmesh.new()
            bm.from_mesh(overlap.mesh)
            volume = abs(bm.calc_volume()) if bm.faces else 0.0
            area = sum(f.calc_area() for f in bm.faces)
            bm.free()
            bpy.data.meshes.remove(overlap.mesh)
            if volume > OVERLAP_VOLUME and 2 * volume / area > OVERLAP_THICKNESS:
                errors.append(f'{a.name} 与 {b.name} 重叠 {volume:.3g} m³，等效厚度 {2 * volume / area:.3g} m')
    if errors:
        raise ValueError('；'.join(errors))


def _boxes_touch(a, b):
    boxes = []
    for obj in (a, b):
        points = [v.co for v in obj.data.vertices]
        boxes.append(([min(p[i] for p in points) for i in range(3)], [max(p[i] for p in points) for i in range(3)]))
    (la, ha), (lb, hb) = boxes
    return all(la[i] <= hb[i] and lb[i] <= ha[i] for i in range(3))


def part(name, position, vertices, faces, materials, secondary):
    """热狗使用的双材质局部网格。顶点和位置均为 glTF 坐标。"""
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([to_blender(v) for v in vertices], [], faces)
    mesh.update()
    for label, color, roughness in materials:
        mat = bpy.data.materials.new(label)
        mat.use_nodes = True
        inputs = mat.node_tree.nodes.get('Principled BSDF').inputs
        inputs['Base Color'].default_value = (*color, 1)
        inputs['Roughness'].default_value = roughness
        mesh.materials.append(mat)
    for polygon in mesh.polygons:
        polygon.material_index = int(polygon.index in secondary)
        polygon.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    obj.location = to_blender(position)
    bpy.context.scene.collection.objects.link(obj)


def export(build):
    output, contract = sys.argv[sys.argv.index('--') + 1:]
    spec = json.loads(contract)
    if bpy.app.version_string != spec['version']:
        raise ValueError(f"需要 Blender {spec['version']}，当前为 {bpy.app.version_string}")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene['anchor'] = [float(value) for value in spec['anchor']]
    scene['blender_version'] = bpy.app.version_string
    build(spec['parts'])
    check_solid_parts()
    result = bpy.ops.export_scene.gltf(
        filepath=output, export_format='GLB', export_yup=True, export_extras=True,
        export_animations=False, export_image_format='NONE', export_copyright=spec['license'],
    )
    if 'FINISHED' not in result:
        raise RuntimeError(f'glTF 导出失败：{result}')
