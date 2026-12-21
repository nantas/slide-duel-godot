"""用 Blender 无界面导出全部 3D 模型，或只用 Python 标准库校验清单和 GLB。

清单登记两类模型：`assembly` 是带刚体、碰撞体与约束装配契约的多体样例，`display` 是
顶点已烘焙到物品坐标系的单材质部件模型。两类都核对来源、许可、导出版本、部件、材质、尺寸、
中心和 SHA-256。`display` 另外要求 UV 与法线，并逐件检查封闭流形、单壳和退化三角形。
"""

from __future__ import annotations

import argparse
import hashlib
from itertools import combinations
import json
import math
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[1]
GAME = ROOT / 'game'
MANIFEST = GAME / 'assets/duel_assets.json'
VERSION = '5.3.1'
SIZE_TOLERANCE = 0.004
CENTER_TOLERANCE = 0.006
# 展示模型逐件对照登记的部件包围盒，容差小于整件的尺寸容差。
PART_TOLERANCE = 0.002
DEGENERATE_AREA = 1e-12
EPSILON = 1e-7
ORIGIN = [0, 0, 0]


def require(condition, message):
    if not condition:
        raise ValueError(message)


def vector(values):
    require(isinstance(values, (list, tuple)) and len(values) == 3 and all(
        type(x) in (int, float) and math.isfinite(x) for x in values
    ), f'无效坐标 {values!r}')
    return values


def aligned(actual, expected, tolerance, label):
    error = max(abs(a - b) for a, b in zip(vector(actual), vector(expected)))
    require(error <= tolerance, f'{label}不符：{actual}，规格 {expected}')


def add(a, b):
    return tuple(x + y for x, y in zip(vector(a), vector(b)))


def read_glb(path):
    data = path.read_bytes()
    magic, version, size, length, kind = struct.unpack_from('<4sIII4s', data)
    require((magic, version, size, kind) == (b'glTF', 2, len(data), b'JSON'), '无效 GLB 2.0 文件头')
    doc = json.loads(data[20:20 + length])
    size, kind = struct.unpack_from('<I4s', data, 20 + length)
    binary = data[28 + length:]
    require(kind == b'BIN\0' and len(binary) == size and len(doc['buffers']) == 1, '无效 GLB 二进制块')
    buffer = doc['buffers'][0]
    require('uri' not in buffer and 0 <= size - buffer['byteLength'] < 4, '需要单一内置顶点缓冲区')
    return doc, binary, hashlib.sha256(data).hexdigest()


def positions(doc, binary, index):
    # 直接读取 POSITION，不能信任 accessor 的 min/max 摘要。
    accessor = doc['accessors'][index]
    view = doc['bufferViews'][accessor['bufferView']]
    require(accessor['type'] == 'VEC3' and accessor['componentType'] == 5126 and 'sparse' not in accessor
            and view['buffer'] == 0, '仅支持未压缩的浮点 POSITION')
    offset, count = accessor.get('byteOffset', 0), accessor['count']
    start, stride = view.get('byteOffset', 0), view.get('byteStride', 12)
    require(start >= 0 and offset >= 0 and count > 0 and stride >= 12
            and offset + (count - 1) * stride + 12 <= view['byteLength']
            and start + view['byteLength'] <= len(binary), 'POSITION 越界')
    for i in range(count):
        yield vector(struct.unpack_from('<3f', binary, start + offset + i * stride))


def triangles(doc, binary, primitive):
    require(primitive.get('mode', 4) == 4 and 'indices' in primitive, '仅支持带索引的三角形网格')
    accessor = doc['accessors'][primitive['indices']]
    view = doc['bufferViews'][accessor['bufferView']]
    formats = {5121: 'B', 5123: 'H', 5125: 'I'}
    require(accessor['type'] == 'SCALAR' and accessor['componentType'] in formats and accessor['count'] % 3 == 0
            and 'byteStride' not in view and view['buffer'] == 0, '索引格式无效')
    code = formats[accessor['componentType']]
    start = view.get('byteOffset', 0) + accessor.get('byteOffset', 0)
    size = struct.calcsize(code)
    require(start + accessor['count'] * size <= len(binary), '索引越界')
    values = struct.unpack_from(f"<{accessor['count']}{code}", binary, start)
    return [values[i:i + 3] for i in range(0, len(values), 3)]


def check_closed_shell(name, points, faces):
    """按位置焊接顶点后，每条棱须恰被两个反向三角形共用，且只有一个连通壳。"""
    require(all(0 <= i < len(points) for face in faces for i in face), f'{name} 索引越界')
    welded = {}
    keys = [welded.setdefault(tuple(p), len(welded)) for p in points]
    edges = {}
    parent = list(range(len(welded)))

    def root(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    for face in faces:
        a, b, c = (points[i] for i in face)
        u, v = [y - x for x, y in zip(a, b)], [y - x for x, y in zip(a, c)]
        require(math.sqrt(sum(x * x for x in _cross(u, v))) / 2 > DEGENERATE_AREA, f'{name} 含退化三角形')
        ids = [keys[i] for i in face]
        for x, y in zip(ids, ids[1:] + ids[:1]):
            edges[x, y] = edges.get((x, y), 0) + 1
            parent[root(x)] = root(y)
    require(all(count == 1 and edges.get((b, a)) == 1 for (a, b), count in edges.items()),
            f'{name} 不是封闭流形')
    require(len({root(i) for i in range(len(welded))}) == 1, f'{name} 含分离壳')


def display_bounds(doc, binary, spec):
    nodes = doc['nodes']
    roots = doc['scenes'][doc['scene']]['nodes']
    parts = spec['parts']
    names = [nodes[i]['name'] for i in roots]
    require(len(names) == len(parts) and set(names) == set(parts), f'顶层部件不符：{names}，需要 {list(parts)}')
    require(len(nodes) == len(roots), '展示模型不能含子节点')
    bounds = {}
    for root in roots:
        node = nodes[root]
        name, part = node['name'], parts[node['name']]
        require('mesh' in node and not node.get('children') and not {'matrix', 'translation', 'rotation', 'scale'} & set(node),
                f'{name} 须为顶点已烘焙的单个网格')
        primitives = doc['meshes'][node['mesh']]['primitives']
        require(len(primitives) == 1, f'{name} 须为单材质单表面')
        primitive = primitives[0]
        material = doc['materials'][primitive['material']]
        require(material['name'] == part['material'], f"{name} 材质不符：{material['name']}，需要 {part['material']}")
        # 白色等于 glTF 默认底色，导出器会省略 baseColorFactor。
        require(not material.get('pbrMetallicRoughness', {}).get('baseColorTexture'), f'{name} 缺少纯色材质')
        require({'POSITION', 'NORMAL', 'TEXCOORD_0'} <= set(primitive['attributes']), f'{name} 缺少 UV 或法线')
        points = list(positions(doc, binary, primitive['attributes']['POSITION']))
        check_closed_shell(name, points, triangles(doc, binary, primitive))
        axes = list(zip(*points))
        low, high = [min(axis) for axis in axes], [max(axis) for axis in axes]
        aligned([b - a for a, b in zip(low, high)], part['dimensions'], PART_TOLERANCE, f'{name} 尺寸')
        aligned(midpoint((low, high)), part['center'], PART_TOLERANCE, f'{name} 中心')
        bounds[name] = low, high
    return bounds


def mesh_bounds(doc, binary, spec):
    nodes = doc['nodes']
    roots = doc['scenes'][doc['scene']]['nodes']
    visuals = spec.get('visual_parts', {})
    require(isinstance(visuals, dict) and not visuals.keys() & spec['parts'].keys()
            and all('mass' not in v and 'colliders' not in v for v in visuals.values()), '视觉模板不能作为物理部件')
    parts = {**spec['parts'], **visuals}
    names = [nodes[i]['name'] for i in roots]
    require(len(names) == len(parts) and set(names) == set(parts), f'顶层部件不符：{names}，需要 {list(parts)}')
    visited, bounds = set(), {}
    for root in roots:
        name = nodes[root]['name']
        part = parts[name]
        if name in visuals:
            require('mesh' in nodes[root] and not nodes[root].get('children'), f'{name} 模板需要单个网格')
        stack, vertices, materials = [root], [], set()
        while stack:
            index = stack.pop()
            require(0 <= index < len(nodes) and index not in visited, f'{name} 节点越界、重复或成环')
            visited.add(index)
            node = nodes[index]
            # 只允许顶级部件的初始平移。子节点的反向变换不能抵消父节点的错误。
            require('matrix' not in node and node.get('scale', [1] * 3) == [1] * 3
                    and node.get('rotation', [0, 0, 0, 1]) == [0, 0, 0, 1], f'{name} 存在未应用的层级变换')
            aligned(node.get('translation', ORIGIN), part['position'] if index == root else ORIGIN,
                    EPSILON, f'{name} 层级变换')
            stack.extend(node.get('children', []))
            if 'mesh' in node:
                for primitive in doc['meshes'][node['mesh']]['primitives']:
                    material = doc['materials'][primitive['material']]
                    require('baseColorFactor' in material['pbrMetallicRoughness'], f'{name} 缺少纯色材质')
                    materials.add(material['name'])
                    vertices.extend(positions(doc, binary, primitive['attributes']['POSITION']))
        require(vertices and materials == set(part['materials']), f'{name} 缺少网格或材质')
        axes = list(zip(*vertices))
        low, high = (add(part['position'], [fn(axis) for axis in axes]) for fn in (min, max))
        aligned([b - a for a, b in zip(low, high)], part['dimensions'], SIZE_TOLERANCE, f'{name} 尺寸')
        if name in visuals:
            aligned(midpoint((low, high)), part['position'], EPSILON, f'{name} 模板中心')
        bounds[name] = low, high
    require(len(visited) == len(nodes), '存在场景外的节点')
    return bounds


def envelope(boxes):
    low, high = zip(*boxes)
    return [min(axis) for axis in zip(*low)], [max(axis) for axis in zip(*high)]


def midpoint(box):
    return [(a + b) / 2 for a, b in zip(*box)]


def collider_bounds(part, shape):
    center = add(part['position'], shape['offset'])
    if shape['shape'] == 'box':
        extent = [size / 2 for size in vector(shape['size'])]
        require(min(extent) > 0, '碰撞子盒尺寸无效')
    elif shape['shape'] == 'ball':
        require(0 < shape['radius'] < math.inf, '球形碰撞尺寸无效')
        extent = [shape['radius']] * 3
    else:
        require(shape['shape'] == 'capsule' and shape['axis'] == 'x', '只支持碰撞盒、球和 X 轴胶囊')
        radius, height = shape['radius'], shape['height']
        require(0 < 2 * radius <= height < math.inf, '胶囊碰撞尺寸无效')
        extent = [height / 2, radius, radius]
    return add(center, [-v for v in extent]), add(center, extent)


def _dot(a, b):
    return sum(x * y for x, y in zip(vector(a), vector(b)))


def _cross(a, b):
    return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]


def validate_attachments(spec):
    attachments = spec.get('attachments', {})
    require(isinstance(attachments, (dict, list)), 'attachments 须为对象或数组')
    entries = attachments.items() if isinstance(attachments, dict) else enumerate(attachments)
    for name, attachment in entries:
        require(isinstance(attachment, dict), f'{name} attachment 必须是对象')
        origin = vector(attachment.get('origin'))
        axis = vector(attachment.get('axis'))
        secondary = vector(attachment.get('secondary_axis'))
        require(abs(_dot(axis, axis) - 1.0) <= EPSILON and abs(_dot(secondary, secondary) - 1.0) <= EPSILON,
                f'{name} attachment 轴必须归一化')
        require(abs(_dot(axis, secondary)) <= EPSILON, f'{name} attachment 轴必须正交')
        normal = _cross(axis, secondary)
        third = vector(attachment.get('third_axis', normal))
        require(all(abs(a - b) <= EPSILON for a, b in zip(normal, third)),
                f'{name} attachment 必须是右手坐标系')
        _ = origin


def check_clearance(spec, bounds):
    require(0 < spec['clearance'] < math.inf, '初始间隙无效')
    boxes = {name: [collider_bounds(part, c) for c in part['colliders']] for name, part in spec['parts'].items()}
    # 凹形部件不能取整体外接盒。单个凸形碰撞体额外包住表面的装饰网格（如芥末）。
    occupied = {name: [envelope([shapes[0], bounds[name]])] if len(shapes) == 1 else shapes
                for name, shapes in boxes.items()}
    gaps = []
    raw_exemptions = spec.get('constraint_clearance_exemptions', [])
    require(isinstance(raw_exemptions, list), 'constraint_clearance_exemptions 须为数组')
    require(all(isinstance(pair, (list, tuple)) and len(pair) == 2 and pair[0] != pair[1]
                and pair[0] in spec['parts'] and pair[1] in spec['parts'] for pair in raw_exemptions),
            'constraint_clearance_exemptions 须引用两个不同的已登记部件')
    exemptions = {frozenset(pair) for pair in raw_exemptions}
    for a, b in combinations(occupied, 2):
        if frozenset((a, b)) in exemptions:
            continue
        for low_a, high_a in occupied[a]:
            for low_b, high_b in occupied[b]:
                gap = max(max(low_a[i] - high_b[i], low_b[i] - high_a[i]) for i in range(3))
                require(gap + EPSILON >= spec['clearance'], f'{a} 与 {b} 初始重叠或间隙不足：{gap:g} m')
                gaps.append(round(gap, 7))
    for name, shapes in boxes.items():
        collision = envelope(shapes)
        aligned(midpoint(collision), midpoint(bounds[name]), CENTER_TOLERANCE, f'{name} 碰撞中心')
        # 香肠的上沿由无碰撞的芥末形成，其余外沿需与网格对齐。
        aligned(collision[0], bounds[name][0], SIZE_TOLERANCE, f'{name} 碰撞下界')
        upper = add(collision[1], spec['parts'][name].get('visual_overhang', ORIGIN))
        aligned(upper, bounds[name][1], SIZE_TOLERANCE, f'{name} 碰撞上界')
    combined = envelope([box for shapes in boxes.values() for box in shapes])
    aligned(midpoint(combined), midpoint(envelope(bounds.values())), CENTER_TOLERANCE, '组合碰撞中心')
    return gaps


def validate(path, spec):
    doc, binary, digest = read_glb(path)
    require(not doc.get('images') and not doc.get('textures'), '禁止内嵌位图或外部贴图')
    require(not doc.get('animations') and not doc.get('skins'), '只支持静态装配')
    require(doc['asset'].get('copyright') == spec['license'], 'GLB 许可缺失或不符')
    extras = doc['scenes'][doc['scene']].get('extras', {})
    require(extras.get('blender_version') == spec['version'], 'GLB 导出版本不符')
    aligned(extras.get('anchor', []), spec['anchor'], EPSILON, 'GLB 锚点')
    if spec['kind'] == 'display':
        bounds = display_bounds(doc, binary, spec)
        low, high = envelope(bounds.values())
        aligned([b - a for a, b in zip(low, high)], spec['dimensions'], SIZE_TOLERANCE, '组合尺寸')
        aligned(midpoint((low, high)), spec['center'], CENTER_TOLERANCE, '组合中心')
        require(spec.get('sha256') == digest, f'GLB SHA-256 不符，实测 {digest}')
        return {'parts': len(bounds), 'sha256': digest}
    bounds = mesh_bounds(doc, binary, spec)
    physical = {name: bounds[name] for name in spec['parts']}
    low, high = envelope(physical.values())
    aligned([b - a for a, b in zip(low, high)], spec['dimensions'], SIZE_TOLERANCE, '组合尺寸')
    aligned(midpoint((low, high)), spec['center'], CENTER_TOLERANCE, '组合中心')
    validate_attachments(spec)
    gaps = check_clearance(spec, physical)
    require(spec.get('sha256') == digest, f'GLB SHA-256 不符，实测 {digest}')
    return {'bounds': bounds, 'clearance': gaps, 'sha256': digest}


def process(item, spec, build):
    require(re.fullmatch('[a-z][a-z0-9_]*', item) and spec['source'] == f'scripts/blender/{item}.py'
            and re.fullmatch(f'(assets/duel_local|shared)/models/{item}\\.glb', spec['target']), '源文件或目标路径不符')
    source, target = ROOT / spec['source'], GAME / spec['target']
    for path in (source, source.with_name('_export_lib.py')):
        require(path.is_file() and path.resolve() == path, f'缺少普通源文件：{path}')
    require(target.resolve() == target, '目标路径不能包含符号链接')
    require(spec['tool'] == 'Blender' and spec['version'] == VERSION, f'需要 Blender {VERSION}')
    require(spec.get('license', '').strip() and spec.get('provenance', '').strip(), '清单缺少许可或来源')
    require(spec.get('kind') in ('assembly', 'display'), 'kind 须为 assembly 或 display')
    aligned(spec['anchor'], ORIGIN, EPSILON, '计分锚点')
    if spec['kind'] == 'display':
        require(isinstance(spec['parts'], dict) and spec['parts'] and all(
            isinstance(part.get('material'), str) and part['material'] and not {'mass', 'colliders'} & set(part)
            for part in spec['parts'].values()), '展示部件须登记材质，且不能带刚体字段')
        return export(target, source, spec) if build else validate(target, spec)
    parts = spec['parts']
    require(parts and all(0 < part['mass'] < math.inf and part['colliders'] for part in parts.values()),
            '部件质量或碰撞描述无效')
    expected_shapes = spec.get('expected_collider_shapes', {})
    require(isinstance(expected_shapes, dict) and set(expected_shapes) == set(parts),
            '清单缺少 expected_collider_shapes')
    for part_name, shapes in expected_shapes.items():
        require([collider['shape'] for collider in parts[part_name]['colliders']] == shapes,
                f'{part_name} 的碰撞形状不符：需要 {shapes}')
    required_visual_parts = spec.get('required_visual_parts', [])
    require(isinstance(required_visual_parts, list)
            and set(required_visual_parts) == set(spec.get('visual_parts', {})),
            f"required_visual_parts 与视觉模板不符：{required_visual_parts}")
    return export(target, source, spec) if build else validate(target, spec)


def export(target, source, spec):
    with tempfile.TemporaryDirectory(prefix='.blender-', dir=target.parent) as folder:
        staged = Path(folder) / target.name
        subprocess.run([os.environ.get('BLENDER_BIN') or 'blender', '-b', '--factory-startup',
                        '--python-exit-code', '1', '-P', str(source), '--', str(staged), json.dumps(spec)],
                       cwd=ROOT, check=True, timeout=120)
        result = validate(staged, spec)
        os.replace(staged, target)
        return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    commands.add_parser('build').add_argument('item')
    commands.add_parser('build-all')
    commands.add_parser('check').add_argument('item', nargs='?')
    args = parser.parse_args()
    selected = getattr(args, 'item', None)
    try:
        models = json.loads(MANIFEST.read_bytes()).get('blender_models', {})
        require(isinstance(models, dict), 'blender_models 须为对象')
        if not models and not selected:
            print('清单未登记 Blender 模型。')
    except (ValueError, OSError, AttributeError) as error:
        sys.exit(f'{selected or MANIFEST}：{error}')
    failed = False
    for item in [selected] if selected is not None else models:
        try:
            require(item in models, '清单未登记此物品')
            result = process(item, models[item], args.command != 'check')
            print(f'{item} 已通过：{json.dumps(result)}')
        except (ValueError, OSError, LookupError, TypeError, AttributeError, OverflowError,
                subprocess.SubprocessError, struct.error) as error:
            failed = True
            print(f'{item} 校验失败：{error}', file=sys.stderr)
    return int(failed)


if __name__ == '__main__':
    sys.exit(main())
