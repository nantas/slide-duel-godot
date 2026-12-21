"""在一个 Blender 5.3.1 进程内装配预演场景，用 EEVEE 逐帧渲染一个或两个机位。

用法：Blender -b --factory-startup --python-exit-code 1 --python scripts/preview_render.py -- <job.json>

job.json 由预演命令生成，含 shots（镜头清单）、models（模型 ID 到 GLB 绝对路径）、trace
（race 的双轨位姿或 null）与 steps（每个输出帧的物理步号或 null）。输出写入 job 所在目录：
frames/<机位名>/000000.png 起的连续帧，全部完成后写 render.json 记录版本与耗时。

坐标为 Blender 世界坐标（米，Z 向上）。table 原点在桌面中心，-Y 朝向观众；race 原点在
赛道起点唇口中线，-Y 为下行方向，轨 0 在 x=-0.75，轨 1 在 x=+0.75。清单字段见
experimental/duel-opening.md。
"""

import sys

sys.dont_write_bytecode = True

import json
import os
from math import atan, atan2, cos, pi, radians, sin, sqrt, tan
from pathlib import Path
import shutil
import time

import bpy
from mathutils import Quaternion, Vector

VERSION = (5, 3, 1)
FAR = 300.0
# 赛道弧面：半径、弧角与两条轨道中心，和试镜所用简化场地一致。
RADIUS = 3.05
ARC = radians(84)
ARC_END = RADIUS * sin(ARC)
DROP = RADIUS * (1 - cos(ARC))
LANES = (-0.75, 0.75)
LENGTH = 8.75
GRID = 0.25
SMOOTH = 4
COMMON = {'width', 'height', 'fps', 'frames', 'board', 'scene', 'items', 'views'}
EXTRA = {
    'studio': set(),
    'table': {'lighting'},
    'race': {'lighting', 'trajectory', 'clock', 'readout'},
}
DEFAULT_LIGHTS = {
    'table': [
        {'type': 'SUN', 'at': [-2, -3, 5], 'aim': [0, 0, 0], 'power': 2.25, 'size': 0.14, 'color': [1, 0.96, 0.91]},
        {'type': 'SUN', 'at': [3, 1, 2], 'aim': [0, 0, 0], 'power': 1.0, 'size': 0.22, 'color': [0.65, 0.8, 1]},
        {'type': 'AREA', 'at': [0, 0.26, 0.8], 'aim': [0, -0.48, 0.15], 'power': 24, 'size': 1.15, 'color': [0.48, 0.74, 1]},
        {'type': 'AREA', 'at': [-0.14, -1.35, 0.48], 'aim': [0, -0.5, 0.07], 'power': 11, 'size': 0.8, 'color': [1, 0.91, 0.84]},
    ],
    'race': [
        {'type': 'SUN', 'at': [-2, -3, 5], 'aim': [0, 0, 0], 'power': 2.25, 'size': 0.14, 'color': [1, 0.96, 0.91]},
        {'type': 'SUN', 'at': [3, 1, 2], 'aim': [0, 0, 0], 'power': 1.0, 'size': 0.22, 'color': [0.65, 0.8, 1]},
        {'type': 'AREA', 'at': [1, -4, 1], 'aim': [0, -3, -2.6], 'power': 65, 'size': 3, 'color': [0.71, 0.88, 1]},
        {'type': 'AREA', 'at': [-2, -1, 1], 'aim': [0, -2, -2], 'power': 42, 'size': 2, 'color': [0.95, 0.98, 1]},
    ],
}
NIGHT = [0.006, 0.014, 0.052]


def require(condition, message):
    if not condition:
        raise ValueError(message)


def smooth(t):
    t = min(1.0, max(0.0, t))
    return t * t * (3 - 2 * t)


def ramp(x, a, b):
    return smooth((x - a) / (b - a)) if b > a else float(x >= a)


def lerp(a, b, w):
    return a + (b - a) * w


# ---------- 通道：常量、关键帧与叠加的脉冲或过渡 ----------

def channel(spec, clock, default=0.0):
    """按清单通道求值。clock 为 (帧号, 物理步号或 None)，返回 float 或 Vector。"""
    if spec is None:
        spec = default
    if isinstance(spec, dict):
        require(set(spec) <= {'base', 'keys', 'moves'}, f'通道含未知键：{sorted(spec)}')
        value = keyed(spec['keys'], clock[0]) if 'keys' in spec else plain(spec.get('base', default))
        for move in spec.get('moves', []):
            require(set(move) == {'frames', 'by'} or set(move) == {'steps', 'by'}, f'无效 move：{move}')
            x = clock[0] if 'frames' in move else clock[1]
            require(x is not None, 'steps 仅可用于带轨迹步号的 race')
            marks = move.get('frames', move.get('steps'))
            weight = ramp(x, marks[0], marks[1])
            if len(marks) == 3:
                weight *= 1 - ramp(x, marks[1], marks[2])
            else:
                require(len(marks) == 2, f'move 需 2 或 3 个时刻：{marks}')
            value = value + plain(move['by']) * weight
        return value
    return plain(spec)


def plain(value):
    if isinstance(value, (int, float)):
        return float(value)
    require(isinstance(value, list) and len(value) == 3, f'通道值须为数字或三维向量：{value!r}')
    return Vector(value)


def keyed(keys, x):
    keys = [(k[0], plain(k[1]), plain(k[2]) if len(k) > 2 else None) for k in keys]
    require(keys and all(a[0] < b[0] for a, b in zip(keys, keys[1:])), 'keys 帧号须严格递增')
    if x <= keys[0][0]:
        return keys[0][1]
    for (a, p, m0), (b, q, m1) in zip(keys, keys[1:]):
        if x <= b:
            u = (x - a) / (b - a)
            value = p + (q - p) * smooth(u)
            if m0 is not None or m1 is not None:
                zero = p * 0
                m0 = zero if m0 is None else m0
                m1 = zero if m1 is None else m1
                value = value + (m0 * (1 - u) - m1 * u) * ((b - a) * u * (1 - u))
            return value
    return keys[-1][1]


# ---------- 场景基础 ----------

class Stage:
    def __init__(self, job):
        self.shots = job['shots']
        self.models = job['models']
        self.trace = job['trace']
        self.steps = job['steps']
        self.kind = self.shots['scene']
        self.width = self.shots['width']
        self.height = self.shots['height']
        self.items = []
        self.labels = []
        bpy.ops.wm.read_factory_settings(use_empty=True)
        scene = self.scene = bpy.context.scene
        scene.render.engine = 'BLENDER_EEVEE'
        scene.render.resolution_x = self.width
        scene.render.resolution_y = self.height
        scene.render.resolution_percentage = 100
        scene.render.fps = self.shots['fps']
        scene.render.image_settings.file_format = 'PNG'
        scene.render.image_settings.color_mode = 'RGB'
        scene.render.use_persistent_data = True
        scene.view_settings.view_transform = 'Standard'

    def setup_world(self, color, samples):
        scene = self.scene
        scene.eevee.taa_render_samples = samples
        scene.world = bpy.data.worlds.new('sky')
        if hasattr(scene.world, 'use_nodes'):
            scene.world.use_nodes = True
        scene.world.node_tree.nodes['Background'].inputs[0].default_value = (*color, 1)

    def material(self, name, color, glow=0.0):
        m = bpy.data.materials.new(name)
        if hasattr(m, 'use_nodes'):
            m.use_nodes = True
        node = m.node_tree.nodes['Principled BSDF']
        node.inputs['Base Color'].default_value = (*color, 1)
        node.inputs['Roughness'].default_value = 0.77
        node.inputs['Emission Color'].default_value = (*color, 1)
        node.inputs['Emission Strength'].default_value = glow
        return m

    def link(self, data, name='prop'):
        obj = bpy.data.objects.new(name, data)
        self.scene.collection.objects.link(obj)
        return obj

    def mesh(self, verts, faces, mat):
        data = bpy.data.meshes.new('mesh')
        data.from_pydata(verts, [], faces)
        data.materials.append(mat)
        return self.link(data)

    def box(self, dims, at, mat, rot=(0, 0, 0), bevel=0.0):
        a, b, c = (d / 2 for d in dims)
        corners = [(u * a, v * b, w * c) for w in (-1, 1) for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        faces = [(3, 2, 1, 0), (4, 5, 6, 7)] + [(i, (i + 1) % 4, (i + 1) % 4 + 4, i + 4) for i in range(4)]
        obj = self.mesh(corners, faces, mat)
        obj.location = at
        obj.rotation_euler = rot
        if bevel:
            mod = obj.modifiers.new('rim', 'BEVEL')
            mod.width = bevel
            mod.segments = 3
        return obj

    def light(self, spec):
        require(set(spec) == {'type', 'at', 'aim', 'power', 'size', 'color'}, f'灯光须含 type/at/aim/power/size/color：{spec}')
        data = bpy.data.lights.new('light', spec['type'])
        obj = self.link(data, 'light')
        obj.location = spec['at']
        obj.rotation_euler = (Vector(spec['aim']) - Vector(spec['at'])).to_track_quat('-Z', 'Y').to_euler()
        data.color = spec['color']
        data.energy = spec['power']
        if spec['type'] == 'AREA':
            data.shape = 'DISK'
            data.size = spec['size']
        elif spec['type'] == 'SUN':
            data.angle = spec['size']
        else:
            data.shadow_soft_size = spec['size']

    def import_item(self, key):
        """导入 GLB 并挂到空物体下，空物体在原点时模型保持原始尺度与位姿。"""
        require(key in self.models, f'job.models 缺少模型 {key}')
        bpy.ops.object.select_all(action='DESELECT')
        bpy.ops.import_scene.gltf(filepath=self.models[key])
        parts = list(bpy.context.selected_objects)
        require(parts, f'模型 {key} 未导入任何物体')
        root = self.link(None, 'item_' + key)
        for part in parts:
            if part.parent is None:
                part.parent = root
        return root

    def camera(self, name):
        data = bpy.data.cameras.new(name)
        data.sensor_fit = 'VERTICAL'
        data.clip_end = FAR
        return self.link(data, 'cam_' + name)


def aim(cam, eye, target, fov, roll=0.0, near=0.01):
    require(0 < fov < 180, f'垂直视野 fov 必须在 0 到 180 度之间，收到 {fov}')
    require(0 < near < FAR, f'近裁面须大于 0 且小于 {FAR}')
    direction = Vector(target) - Vector(eye)
    require(direction.length > 0, '机位与注视点不能重合')
    cam.location = eye
    quat = direction.to_track_quat('-Z', 'Y')
    if roll:
        quat = quat @ Quaternion((0, 0, 1), radians(roll))
    cam.rotation_mode = 'QUATERNION'
    cam.rotation_quaternion = quat
    cam.data.lens = cam.data.sensor_height / (2 * tan(radians(fov) / 2))
    cam.data.clip_start = near


def orbit_direction(azimuth, elevation):
    a, e = radians(azimuth), radians(elevation)
    return Vector((-sin(a) * cos(e), cos(a) * cos(e), sin(e)))


# ---------- 单件审校：前、右、后、左与右前上方 45° ----------

STUDIO_VIEWS = [(180, 12), (270, 12), (0, 12), (90, 12), (225, 32)]


def build_studio(stage):
    shots = stage.shots
    require(shots['frames'] == len(STUDIO_VIEWS), f'studio 固定 {len(STUDIO_VIEWS)} 帧')
    require(len(shots['items']) == 1 and set(shots['items'][0]) == {'id'}, 'studio 只接受一个仅含 id 的物品')
    require(len(shots['views']) == 1 and set(shots['views'][0]) == {'name'}, 'studio 只接受一个仅含 name 的机位')
    stage.setup_world([0.16, 0.17, 0.19], 16)
    root = stage.import_item(shots['items'][0]['id'])
    bpy.context.view_layer.update()
    points = [part.matrix_world @ Vector(corner) for part in root.children_recursive
              if part.type == 'MESH' for corner in part.bound_box]
    require(points, '模型不含网格')
    low = Vector([min(p[i] for p in points) for i in range(3)])
    high = Vector([max(p[i] for p in points) for i in range(3)])
    center = (low + high) / 2
    reach = max((high - low).length / 2, 1e-3)
    for spec in [
        {'type': 'SUN', 'at': [-2, -3, 4], 'aim': [0, 0, 0], 'power': 3.0, 'size': 0.2, 'color': [1, 0.97, 0.93]},
        {'type': 'SUN', 'at': [3, -1, 1.5], 'aim': [0, 0, 0], 'power': 1.2, 'size': 0.3, 'color': [0.8, 0.88, 1]},
        {'type': 'SUN', 'at': [0.5, 3, 2], 'aim': [0, 0, 0], 'power': 1.4, 'size': 0.3, 'color': [1, 1, 1]},
    ]:
        stage.light(spec)
    fov = 30.0
    distance = reach / sin(radians(fov) / 2) * 1.08
    view = shots['views'][0]['name']
    cam = stage.camera(view)
    stage.scene.camera = cam
    poses = []
    for azimuth, elevation in STUDIO_VIEWS:
        eye = center + orbit_direction(azimuth, elevation) * distance
        poses.append((eye, center))

    def pose(i):
        eye, target = poses[i]
        aim(cam, eye, target, fov, near=max(distance - reach * 2, 0.001))

    return {view: (cam, pose)}


# ---------- 桌面热身 ----------

def build_table(stage):
    shots = stage.shots
    m = stage.material
    navy = m('navy', (0.009, 0.028, 0.105), 0.12)
    blue = m('blue', (0.014, 0.094, 0.72), 0.14)
    edge = m('edge', (0.008, 0.026, 0.19), 0.14)
    gold = m('gold', (1, 0.57, 0.009), 0.46)
    sky = m('sky', (0.055, 0.59, 0.94), 0.32)
    white = m('white', (0.82, 0.93, 1), 0.38)
    mark = m('mark', (0.12, 0.32, 0.85), 0.18)
    box = stage.box
    box((1.48, 1.84, 0.08), (0, 0, -0.04), navy, bevel=0.02)
    box((1.48, 0.018, 0.002), (0, -0.14, 0.001), white)
    for k in (-1, 1):
        for y in (0.06, 0.31, 0.56):
            box((0.203, 0.026, 0.002), (k * 0.095, y, 0.002), sky, (0, 0, -k * 0.4))
        box((0.06, 1.86, 0.13), (k * 0.76, 0, -0.005), edge)
        box((0.06, 1.86, 0.009), (k * 0.76, 0, 0.06), gold)
    box((1.55, 0.065, 0.14), (0, 0.94, -0.005), blue)
    box((1.55, 0.065, 0.009), (0, 0.94, 0.07), gold)
    for i in range(-16, 17):
        box((0.042, 0.014, 0.004), (i * 0.05, -0.852, 0.002), mark if i % 4 else sky)
    for i in range(-11, 12):
        box((0.048, 0.06, 0.008), (i * 0.068, 0.24, 0.003), mark if i % 2 else edge)
    for item in shots['items']:
        require(set(item) <= {'id', 'at', 'rotate', 'scale'} and 'at' in item, f'table 物品须含 id 与 at：{item}')
        root = stage.import_item(item['id'])
        root.rotation_mode = 'XYZ'
        stage.items.append((root, item))

    def place(i):
        clock = (i, None)
        for root, item in stage.items:
            root.location = channel(item['at'], clock)
            root.rotation_euler = [radians(a) for a in channel(item.get('rotate'), clock, [0, 0, 0])]
            root.scale = channel(item.get('scale'), clock, [1, 1, 1])

    return place


# ---------- 双轨赛道 ----------

def floor_z(depth):
    """下行距离 depth 处的赛道面高度。"""
    return RADIUS - sqrt(RADIUS ** 2 - max(ARC_END - depth, 0) ** 2) - DROP


def track_point(length, height, x):
    """沿弧面走 length 米、离地 height 处的点，用于贴地机位。"""
    theta = max(0.0, ARC - length / RADIUS)
    return Vector((x, -ARC_END + (RADIUS - height) * sin(theta) - max(0.0, length - RADIUS * ARC),
                   RADIUS - DROP - (RADIUS - height) * cos(theta)))


def arc_length(point):
    return RADIUS * (ARC - max(0.0, atan2(ARC_END + point.y, RADIUS - DROP - point.z))) + max(0.0, -point.y - ARC_END)


def godot_position(sample):
    return Vector((sample[0], -sample[2], sample[1]))


def godot_rotation(sample):
    return Quaternion((sample[6], sample[3], -sample[5], sample[4])).normalized()


def build_race(stage):
    shots = stage.shots
    trace = stage.trace
    release = shots['clock']['release']
    m = stage.material
    blue = m('blue', (0.014, 0.094, 0.72), 0.14)
    navy = m('navy', (0.009, 0.028, 0.105), 0.12)
    edge = m('edge', (0.008, 0.026, 0.19), 0.14)
    gold = m('gold', (1, 0.57, 0.009), 0.46)
    sky = m('sky', (0.055, 0.59, 0.94), 0.32)
    white = m('white', (0.82, 0.93, 1), 0.38)
    mark = m('mark', (0.12, 0.32, 0.85), 0.18)
    orange = m('orange', (1, 0.19, 0.024), 0.38)
    label = m('label', (1, 1, 1), 2.0)

    def strip(x, w, z1, z2, h, mat):
        verts, faces = [], []
        n = max(1, int((z2 - z1) * 32))
        for j in range(n + 1):
            z = z1 + (z2 - z1) * j / n
            for sign in (-1, 1):
                verts.append((x + sign * w * 0.5, -z, floor_z(z) + h))
            if j:
                k = 2 * j
                faces.append((k - 2, k, k + 1, k - 1))
        return stage.mesh(verts, faces, mat)

    ticks = int(LENGTH / GRID)
    for lane, x in enumerate(LANES):
        accent = (sky, orange)[lane]
        strip(x, 1.25, 0, LENGTH, 0, blue)
        for sign in (-1, 1):
            strip(x + 0.657 * sign, 0.066, 0, LENGTH, 0.021, edge)
            strip(x + 0.606 * sign, 0.023, 0, LENGTH, 0.005, accent)
        for i in range(1, ticks):
            z = i * GRID
            th = 0.022 if i % 5 == 0 else 0.009
            strip(x, 1.19, z - th / 2, z + th / 2, 0.002, white if i % 5 == 0 else mark)
            for k in (-1, 1):
                strip(x + 0.497 * k, 0.191, z - 0.009, z + 0.009, 0.004, white)
            if i % 5 == 0:
                text = bpy.data.curves.new('tick', 'FONT')
                text.body = str(i)
                text.align_x = text.align_y = 'CENTER'
                text.size = 0.128
                text.materials.append(white)
                obj = stage.link(text)
                slope = atan((ARC_END - z) / sqrt(RADIUS ** 2 - (ARC_END - z) ** 2)) if z < ARC_END else 0
                obj.rotation_euler = (slope, 0, -pi / 2)
                obj.location = (x - 0.394, -z, floor_z(z) + 0.008)
        strip(x, 1.25, LENGTH - 0.45, LENGTH, 0.004, gold)
    strip(0, 0.19, 0, LENGTH, 0.016, navy)
    strip(0, 0.012, 0, LENGTH, 0.019, mark)
    stage.box((2.86, 0.105, 0.84), (0, -LENGTH - 0.055, -DROP + 0.28), gold)
    # 闸门：两扇门板在开闸前一帧起向两侧收起。
    for k in (-1, 1):
        for rail in LANES:
            stage.box((0.035, 0.72, 0.024), (rail + k * 0.618, -0.34, 0.01), sky, bevel=0.006)
            stage.box((0.025, 0.35, 0.022), (rail + k * 0.618, -0.49, 0.18), gold, bevel=0.005)
            stage.box((0.025, 0.025, 0.19), (rail + k * 0.618, -0.65, 0.09), edge)
    doors = []
    for rail in LANES:
        for k in (-1, 1):
            pivot = stage.link(None, 'door')
            pivot.location = (rail, -0.34, 0)
            parts = [stage.box((0.599, 0.69, 0.015), (k * 0.3, 0, -0.009), navy, bevel=0.005),
                     stage.box((0.009, 0.689, 0.004), (k * 0.006, 0, 0), sky)]
            parts += [stage.box((0.15, 0.023, 0.003), (k * 0.086, jj, 0.002), sky, (0, 0, k * 0.4))
                      for jj in (-0.22, -0.12, 0.12, 0.22)]
            for part in parts:
                part.parent = pivot
            doors.append((pivot, k, rail, parts))
    for item in shots['items']:
        require(set(item) <= {'id', 'stripes'}, f'race 物品只接受 id 与 stripes：{item}')
        root = stage.import_item(item['id'])
        root.rotation_mode = 'QUATERNION'
        if item.get('stripes'):
            paint_stripes(root)
        stage.items.append((root, item))
    readout = shots.get('readout')
    if readout is not None:
        require(set(readout) <= {'from', 'size', 'lift'} and 'from' in readout, f'readout 须含 from：{readout}')
        for _ in shots['items']:
            text = bpy.data.curves.new('readout', 'FONT')
            text.align_x = text.align_y = 'CENTER'
            text.size = readout.get('size', 0.12)
            text.extrude = 0.004
            text.materials.append(label)
            obj = stage.link(text, 'readout')
            obj.rotation_mode = 'QUATERNION'
            stage.labels.append(obj)
    frames = trace['frames']
    last = len(frames) - 1

    def sample(step, lane):
        return frames[min(last, max(0, int(step)))][lane]

    def center(step, lane):
        total = Vector()
        for n in range(-SMOOTH, SMOOTH + 1):
            total += godot_position(sample(step + n, lane)) * (1 + SMOOTH - abs(n))
        return total / (SMOOTH + 1) ** 2

    def place(i):
        step = stage.steps[i]
        opened = smooth((i - (release - 1)) / 10)
        for pivot, k, rail, parts in doors:
            pivot.location.x = rail + k * 0.599 * opened
            pivot.scale.x = max(1e-4, 1 - opened)
            for part in parts:
                part.hide_render = i >= release + 9
        stage.anchors = []
        for lane, (root, _) in enumerate(stage.items):
            raw = sample(step, lane)
            root.location = godot_position(raw)
            root.rotation_quaternion = godot_rotation(raw)
            stage.anchors.append(center(step, lane))
        if readout is not None:
            shown = i >= readout['from']
            for lane, obj in enumerate(stage.labels):
                obj.hide_render = not shown
                obj.data.body = f'{sample(step, lane)[7]:.1f}'
                obj.location = stage.anchors[lane] + Vector((0, 0, readout.get('lift', 0.17)))

    return place


def paint_stripes(root):
    """给纯色球体加两道浅色环带，近景中可看出滚动。只改本次场景里的材质副本。"""
    for part in root.children_recursive:
        if part.type != 'MESH' or not part.data.materials:
            continue
        mat = part.data.materials[0].copy()
        part.data.materials[0] = mat
        tree = mat.node_tree
        shader = tree.nodes.get('Principled BSDF')
        if shader is None or shader.inputs['Base Color'].is_linked:
            continue
        base = tuple(shader.inputs['Base Color'].default_value)
        coord = tree.nodes.new('ShaderNodeTexCoord')
        split = tree.nodes.new('ShaderNodeSeparateXYZ')
        tree.links.new(coord.outputs['Generated'], split.inputs[0])
        bands = tree.nodes.new('ShaderNodeValToRGB')
        tree.links.new(split.outputs['Y'], bands.inputs[0])
        colors = bands.color_ramp
        colors.interpolation = 'CONSTANT'
        colors.elements[0].color = base
        colors.elements[-1].color = base
        for at, color in ((0.37, (1, 0.88, 0.42, 1)), (0.399, base), (0.43, (1, 0.94, 0.78, 1)), (0.50, base)):
            colors.elements.new(at).color = color
        tree.links.new(bands.outputs[0], shader.inputs['Base Color'])


# ---------- 机位：分段 stage、跟随锚点与过渡 ----------

def anchor_point(stage, name):
    if name == 'world':
        return Vector()
    points = stage.anchors if stage.kind == 'race' else [root.location.copy() for root, _ in stage.items]
    if name == 'items':
        return sum(points, Vector()) / len(points)
    require(name.startswith('item:'), f'未知锚点 {name}')
    index = int(name[5:])
    require(0 <= index < len(points), f'锚点越界 {name}')
    return points[index]


def eval_stage(stage, spec, clock):
    """单个 stage 在当前帧的位姿。orbit 字段供同锚点 orbit 之间按参数插值。"""
    require(set(spec) <= {'from', 'blend', 'eye', 'target', 'fov', 'roll', 'near'} and {'eye', 'target'} <= set(spec),
            f'stage 须含 eye 与 target：{sorted(spec)}')
    pose = {
        'fov': channel(spec.get('fov'), clock, 50.0),
        'roll': channel(spec.get('roll'), clock, 0.0),
        'near': channel(spec.get('near'), clock, 0.01),
        'orbit': None,
    }
    eye = spec['eye']
    if 'orbit' in eye:
        orbit = eye['orbit']
        kind = 'width' if 'width' in orbit else 'distance'
        pose['orbit'] = {
            'anchor': eye['anchor'],
            'kind': kind,
            'azimuth': channel(orbit['azimuth'], clock),
            'elevation': channel(orbit['elevation'], clock),
            'reach': channel(orbit[kind], clock),
            'offset': channel(eye.get('offset'), clock, [0, 0, 0]),
        }
        pose['eye'] = orbit_eye(stage, pose['orbit'], pose['fov'])
    elif 'rail' in eye:
        require(stage.kind == 'race', 'rail 机位仅用于 race')
        rail = eye['rail']
        lane = rail['lane']
        require(type(lane) is int and 0 <= lane < len(LANES), f'无效轨号 {lane}')
        if 'behind' in rail:
            length = arc_length(stage.anchors[lane]) - channel(rail['behind'], clock)
        else:
            length = channel(rail['s'], clock)
        pose['eye'] = track_point(length, channel(rail['height'], clock), LANES[lane] + channel(rail.get('x'), clock))
    elif 'anchor' in eye:
        pose['eye'] = anchor_point(stage, eye['anchor']) + channel(eye.get('offset'), clock, [0, 0, 0])
    else:
        pose['eye'] = channel(eye['at'], clock)
    target = spec['target']
    if 'look' in target:
        look = target['look']
        yaw, pitch = radians(channel(look['yaw'], clock)), radians(channel(look['pitch'], clock))
        direction = Vector((cos(pitch) * sin(yaw), -cos(pitch) * cos(yaw), -sin(pitch)))
        pose['target'] = pose['eye'] + direction * channel(look.get('distance'), clock, 1.0)
    elif 'anchor' in target:
        pose['target'] = anchor_point(stage, target['anchor']) + channel(target.get('offset'), clock, [0, 0, 0])
    else:
        pose['target'] = channel(target['at'], clock)
    return pose


def orbit_eye(stage, orbit, fov):
    reach = orbit['reach']
    if orbit['kind'] == 'width':
        reach = reach / (stage.width / stage.height * 2 * tan(radians(fov) / 2))
    direction = orbit_direction(orbit['azimuth'], orbit['elevation'])
    return anchor_point(stage, orbit['anchor']) + orbit['offset'] + direction * reach


def view_pose(stage, stages, k, i):
    clock = (i, stage.steps[i] if stage.steps else None)
    spec = stages[k]
    pose = eval_stage(stage, spec, clock)
    blend = spec.get('blend', 0)
    if k == 0 or blend <= 0 or i >= spec['from'] + blend:
        return pose
    prev = view_pose(stage, stages, k - 1, i)
    w = smooth((i - spec['from']) / blend)
    mixed = {key: lerp(prev[key], pose[key], w) for key in ('fov', 'roll', 'near')}
    a, b = prev['orbit'], pose['orbit']
    if a and b and a['anchor'] == b['anchor'] and a['kind'] == b['kind']:
        mixed['orbit'] = {key: lerp(a[key], b[key], w) for key in ('azimuth', 'elevation', 'reach', 'offset')}
        mixed['orbit'].update(anchor=a['anchor'], kind=a['kind'])
        mixed['eye'] = orbit_eye(stage, mixed['orbit'], mixed['fov'])
    else:
        mixed['orbit'] = None
        mixed['eye'] = prev['eye'].lerp(pose['eye'], w)
    mixed['target'] = prev['target'].lerp(pose['target'], w)
    return mixed


def build_views(stage):
    rigs = {}
    for view in stage.shots['views']:
        require(set(view) == {'name', 'stages'}, f'机位须含 name 与 stages：{sorted(view)}')
        stages = view['stages']
        starts = [spec['from'] for spec in stages]
        require(starts and starts[0] == 0 and all(a < b for a, b in zip(starts, starts[1:])),
                f'机位 {view["name"]} 的 stage.from 须从 0 起严格递增')
        cam = stage.camera(view['name'])

        def pose(i, cam=cam, stages=stages, starts=starts):
            k = max(n for n, start in enumerate(starts) if start <= i)
            p = view_pose(stage, stages, k, i)
            aim(cam, p['eye'], p['target'], p['fov'], p['roll'], p['near'])

        rigs[view['name']] = (cam, pose)
    return rigs


def face_labels(stage, cam):
    for obj in stage.labels:
        obj.rotation_quaternion = cam.rotation_quaternion


def state_of(stage, cam):
    """当前可见状态的指纹；与上一帧相同时复制图片，省去重复渲染。"""
    values = [tuple(cam.matrix_world.col[n]) for n in range(4)] + [cam.data.lens, cam.data.clip_start]
    for obj in stage.scene.objects:
        if obj.type in {'CAMERA', 'LIGHT'}:
            continue
        values.append((obj.name, tuple(map(tuple, obj.matrix_world)), obj.hide_render,
                       obj.data.body if obj.type == 'FONT' else None))
    return repr(values)


def main():
    started = time.monotonic()
    require(tuple(bpy.app.version) == VERSION, f'需要 Blender 5.3.1，当前为 {bpy.app.version_string}')
    launch = float(os.environ['PREVIEW_START'])
    args = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
    require(len(args) == 1 and Path(args[0]).is_absolute(), '用法：... --python scripts/preview_render.py -- <job.json 绝对路径>')
    job_path = Path(args[0])
    job = json.loads(job_path.read_text(encoding='utf-8'))
    require(set(job) == {'shots', 'models', 'trace', 'steps'}, f'job 键须为 shots/models/trace/steps：{sorted(job)}')
    shots = job['shots']
    kind = shots.get('scene')
    require(kind in EXTRA, f'未知场景 {kind!r}')
    invalid = (COMMON - set(shots)) | (set(shots) - COMMON - EXTRA[kind])
    require(not invalid, f'{kind} 清单键不符：{sorted(invalid)}')
    require((job['trace'] is None) == (kind != 'race') and (job['steps'] is None) == (kind != 'race'),
            'trace 与 steps 仅 race 提供')
    out = job_path.parent
    require(not (out / 'frames').exists() and not (out / 'render.json').exists(), f'{out} 已有 frames 或 render.json')

    stage = Stage(job)
    if kind == 'studio':
        rigs = build_studio(stage)
        place = None
    else:
        lighting = shots.get('lighting', {})
        require(set(lighting) <= {'world', 'samples', 'lights'}, f'lighting 含未知键：{sorted(lighting)}')
        stage.setup_world(lighting.get('world', NIGHT), lighting.get('samples', 6))
        for spec in lighting.get('lights', DEFAULT_LIGHTS[kind]):
            stage.light(spec)
        place = build_table(stage) if kind == 'table' else build_race(stage)
        stage.anchors = []
        rigs = build_views(stage)
    for name in rigs:
        (out / 'frames' / name).mkdir(parents=True)

    timings = []
    previous = {}
    for i in range(shots['frames']):
        if place:
            place(i)
        for name, (cam, pose) in rigs.items():
            tick = time.monotonic()
            pose(i)
            face_labels(stage, cam)
            stage.scene.camera = cam
            bpy.context.view_layer.update()
            path = out / 'frames' / name / f'{i:06d}.png'
            state = state_of(stage, cam)
            if previous.get(name, (None,))[0] == state:
                shutil.copyfile(previous[name][1], path)
            else:
                stage.scene.render.filepath = str(path)
                bpy.ops.render.render(write_still=True)
            require(path.is_file(), f'未写出 {path}')
            previous[name] = (state, path)
            timings.append(time.monotonic() - tick)
        if kind == 'race':
            scores = ' '.join(f'{lane[7]:.1f}' for lane in job['trace']['frames'][job['steps'][i]])
            print(f'PREVIEW frame={i} step={job["steps"][i]} s={scores}', flush=True)
        else:
            print(f'PREVIEW frame={i}', flush=True)

    (out / 'render.json').write_text(json.dumps({
        'blender': bpy.app.version_string,
        'startup_seconds': started - launch,
        'first_frame_seconds': timings[0],
        'subsequent_seconds': timings[1:],
    }, indent=2) + '\n', encoding='utf-8')


main()
