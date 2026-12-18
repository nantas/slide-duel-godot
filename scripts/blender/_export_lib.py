"""仅由离线 Blender 运行。建模坐标统一使用 glTF 的米制 Y-up。"""

from __future__ import annotations

import json
import sys

import bpy


def to_blender(point):
    x, y, z = point
    return x, -z, y


def part(name, position, vertices, faces, materials, secondary):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([to_blender(v) for v in vertices], [], faces)
    mesh.update()
    for label, color, roughness in materials:
        material = bpy.data.materials.new(label)
        material.use_nodes = True
        inputs = material.node_tree.nodes.get('Principled BSDF').inputs
        inputs['Base Color'].default_value = (*color, 1)
        inputs['Roughness'].default_value = roughness
        mesh.materials.append(material)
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
    result = bpy.ops.export_scene.gltf(
        filepath=output, export_format='GLB', export_yup=True, export_extras=True,
        export_animations=False, export_image_format='NONE', export_copyright=spec['license'],
    )
    if 'FINISHED' not in result:
        raise RuntimeError(f'glTF 导出失败：{result}')
