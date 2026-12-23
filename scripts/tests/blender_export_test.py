"""对实际导出的 GLB 做单点破坏，从 CLI 检验诊断和写入保护。无需安装 Blender。

热狗代表带刚体与碰撞契约的 assembly 模型，马克杯代表顶点已烘焙的单材质 display 模型。
"""

from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]


class BlenderExportTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        for name in ('scripts/blender_export.py', 'scripts/blender/_export_lib.py', 'scripts/blender/hotdog.py',
                     'game/assets/duel_assets.json', 'game/assets/duel_local/models/hotdog.glb',
                     'scripts/blender/nunchaku.py', 'game/assets/duel_local/models/nunchaku.glb',
                     'scripts/blender/mug.py', 'game/assets/duel_local/models/mug.glb'):
            target = self.root / name
            target.parent.mkdir(exist_ok=True, parents=True)
            shutil.copyfile(ROOT / name, target)
        self.manifest = self.root / 'game/assets/duel_assets.json'
        self.data = json.loads(self.manifest.read_bytes())
        self.load_model('hotdog')

    def load_model(self, item):
        self.item = item
        self.spec = self.data['blender_models'][item]
        self.glb = self.root / 'game' / self.spec['target']
        raw = self.glb.read_bytes()
        end = 20 + struct.unpack_from('<I', raw, 12)[0]
        self.doc = json.loads(raw[20:end])
        self.payload = bytearray(raw[end:])

    def run_cli(self, *args, binary='/missing/blender'):
        self.manifest.write_text(json.dumps(self.data))
        return subprocess.run([sys.executable, '-B', 'scripts/blender_export.py', *args], cwd=self.root,
                              env=dict(os.environ, BLENDER_BIN=str(binary)), capture_output=True, text=True, timeout=10)

    def save_glb(self):
        chunk = json.dumps(self.doc).encode()
        chunk += b' ' * (-len(chunk) % 4)
        header = struct.pack('<4sIII4s', b'glTF', 2, 20 + len(chunk) + len(self.payload), len(chunk), b'JSON')
        self.glb.write_bytes(header + chunk + self.payload)
        # 同步哈希，确保几何错误由相应的门禁发现。
        self.spec['sha256'] = hashlib.sha256(self.glb.read_bytes()).hexdigest()

    def reject(self, reason):
        result = self.run_cli('check')
        self.assertEqual(result.returncode, 1, result)
        self.assertIn(self.item, result.stderr)
        self.assertIn(reason, result.stderr)
        self.assertNotIn('Traceback', result.stderr)

    def test_sample_without_blender(self):
        result = self.run_cli('check', 'hotdog')
        self.assertEqual(result.returncode, 0, result.stderr)
        report = json.loads(result.stdout.split('：', 1)[1])
        self.assertEqual(report['clearance'], [0.0025] * 3)
        self.assertEqual(report['sha256'], hashlib.sha256(self.glb.read_bytes()).hexdigest())
        bun, sausage = (report['bounds'][name] for name in ('bun', 'sausage'))
        self.assertGreater(bun[1][1], sausage[0][1])  # 两个外接盒相交，凹槽仍有间隙。
        for low, high, size in zip(bun[0], bun[1], (0.164, 0.054, 0.084)):
            self.assertAlmostEqual(high - low, size)
        for low, high, size in zip(sausage[0], sausage[1], (0.18, 0.0515, 0.044)):
            self.assertAlmostEqual(high - low, size)

    def test_nunchaku_visual_template_is_not_a_collider(self):
        self.load_model('nunchaku')
        result = self.run_cli('check', self.item)
        self.assertEqual(result.returncode, 0, result.stderr)
        report = json.loads(result.stdout.split('：', 1)[1])
        self.assertEqual(set(report['bounds']), {'stick_a', 'stick_b', 'chain_link'})
        self.assertEqual(report['clearance'], [0.094, 0.109, 0.109, 0.124])
        self.assertEqual(report['sha256'], hashlib.sha256(self.glb.read_bytes()).hexdigest())
        template = self.spec['visual_parts']['chain_link']
        template['mass'] = 0.01
        self.reject('视觉模板')
        del template['mass']
        template['position'][1] += 0.001
        self.reject('层级变换')
        del self.spec['visual_parts']
        self.reject('chain_link')

    def test_nunchaku_requires_both_sticks_and_link(self):
        self.load_model('nunchaku')
        roots = self.doc['scenes'][0]['nodes']
        for i in list(roots):
            with self.subTest(node=self.doc['nodes'][i]['name']):
                roots.remove(i)
                self.save_glb()
                self.reject('顶层部件')
                roots.append(i)

    def test_nunchaku_checks_both_stick_shapes(self):
        self.load_model('nunchaku')
        for part in self.spec['parts'].values():
            for shape in part['colliders']:
                with self.subTest(part=part['position'], shape=shape['shape']):
                    shape['offset'][0] = -2 * part['position'][0]
                    self.reject('初始重叠')
                    shape['offset'][0] = 0

    def test_missing_source_and_unknown_id(self):
        (self.root / self.spec['source']).unlink()
        self.reject('源文件')
        result = self.run_cli('check', 'missing_item')
        self.assertEqual(result.returncode, 1)
        self.assertIn('missing_item', result.stderr)

    def test_missing_part(self):
        self.doc['scenes'][0]['nodes'].pop()
        self.save_glb()
        self.reject('顶层部件')

    def test_nested_transforms_and_negative_scale(self):
        nodes = self.doc['nodes']
        nodes[0]['children'] = [len(nodes)]
        nodes.append({'mesh': nodes[0].pop('mesh')})
        for key, value in [('translation', [0, 0.01, 0]), ('scale', [-1, 1, 1]),
                           ('matrix', [1] * 16), ('rotation', [0, 1, 0, 0])]:
            with self.subTest(key=key):
                nodes[-1][key] = value
                self.save_glb()
                self.reject('层级变换')
                del nodes[-1][key]

    def test_missing_license_and_bitmap(self):
        self.doc['images'] = [{'bufferView': 0, 'mimeType': 'image/png'}]
        self.save_glb()
        self.reject('位图')
        del self.doc['images']
        del self.doc['asset']['copyright']
        self.save_glb()
        self.reject('许可')
        del self.spec['license']
        self.reject('清单缺少许可')

    def test_each_sub_box_can_cause_overlap(self):
        boxes = self.spec['parts']['bun']['colliders']
        for index, box in enumerate(boxes):
            with self.subTest(index=index):
                old = box['offset']
                box['offset'] = [0, 0, 0]
                self.reject('初始重叠')
                box['offset'] = old
        self.spec['clearance'] = 0.003
        self.reject('间隙不足')

    def test_constraint_clearance_exemption_only_skips_declared_pair(self):
        self.spec['clearance'] = 0.003
        self.spec['constraint_clearance_exemptions'] = [['bun', 'sausage']]
        result = self.run_cli('check', 'hotdog')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.spec.pop('constraint_clearance_exemptions')
        self.reject('间隙不足')

    def test_collider_geometry_must_still_align_when_clearance_increases(self):
        self.spec['parts']['bun']['colliders'][1]['offset'][2] -= 0.03
        self.reject('碰撞')

    def test_attachment_axes_are_finite_orthonormal_and_right_handed(self):
        self.spec['attachments'] = {
            'hinge': {
                'origin': [0, 0, 0],
                'axis': [1, 0, 0],
                'secondary_axis': [0, 1, 0],
            },
        }
        result = self.run_cli('check', 'hotdog')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.spec['attachments']['hinge']['secondary_axis'] = [1, 0, 0]
        self.reject('正交')

    def test_missing_hash_is_not_a_way_to_disable_validation(self):
        del self.spec['sha256']
        self.reject('SHA-256')

    def test_real_positions_override_stale_accessor_bounds(self):
        accessor = self.doc['accessors'][self.doc['meshes'][0]['primitives'][0]['attributes']['POSITION']]
        view = self.doc['bufferViews'][accessor['bufferView']]
        struct.pack_into('<f', self.payload, 8 + view.get('byteOffset', 0) + accessor.get('byteOffset', 0), 0.3)
        self.save_glb()
        self.reject('尺寸')

    def test_spec_dimensions_center_anchor_and_hash(self):
        for key, value, reason in [('dimensions', [0.185, 0.072, 0.084], '组合尺寸'),
                                   ('center', [0, 0.007, 0], '组合中心'), ('anchor', [1, 0, 0], '锚点'),
                                   ('sha256', '0' * 64, 'SHA-256')]:
            with self.subTest(key=key):
                old = self.spec[key]
                self.spec[key] = value
                self.reject(reason)
                self.spec[key] = old
        self.doc['scenes'][0]['extras']['anchor'] = [0, 0, 0.01]
        self.save_glb()
        self.reject('GLB 锚点')

    def test_invalid_export_preserves_existing_glb(self):
        original = self.glb.read_bytes()
        binary = self.root / 'invalid blender'
        binary.write_text('#!/usr/bin/env python3\nimport pathlib, sys\n'
                          'pathlib.Path(sys.argv[sys.argv.index("--") + 1]).write_bytes(b"invalid")\n')
        binary.chmod(0o755)
        result = self.run_cli('build', 'hotdog', binary=binary)
        self.assertEqual(result.returncode, 1)
        self.assertIn('hotdog', result.stderr)
        self.assertEqual(self.glb.read_bytes(), original)
        self.assertEqual(set(self.glb.parent.iterdir()),
                         {self.glb, self.glb.with_name('nunchaku.glb'), self.glb.with_name('mug.glb')})

    def test_display_model_without_blender(self):
        self.load_model('mug')
        result = self.run_cli('check', 'mug')
        self.assertEqual(result.returncode, 0, result.stderr)
        report = json.loads(result.stdout.split('：', 1)[1])
        self.assertEqual(report, {'parts': 2, 'sha256': hashlib.sha256(self.glb.read_bytes()).hexdigest()})

    def test_display_model_rejects_contract_drift(self):
        self.load_model('mug')
        handle = self.spec['parts']['handle']
        # 从当前模型规格偏移 3 mm，确保尺寸与中心各自越过 2 mm 的部件容差。
        dimensions = handle['dimensions'].copy()
        center = handle['center'].copy()
        dimensions[0] -= 0.003
        center[0] += 0.003
        for key, value, reason in [('material', 'glaze', '材质不符'), ('dimensions', dimensions, '尺寸'),
                                   ('center', center, '中心')]:
            with self.subTest(key=key):
                old = handle[key]
                handle[key] = value
                self.reject(reason)
                handle[key] = old
        handle['mass'] = 0.1
        self.reject('刚体字段')
        del handle['mass']
        self.spec['kind'] = 'prop'
        self.reject('kind')

    def test_display_model_requires_uv_normals_and_baked_vertices(self):
        self.load_model('mug')
        node = self.doc['nodes'][0]
        attributes = self.doc['meshes'][node['mesh']]['primitives'][0]['attributes']
        uv = attributes.pop('TEXCOORD_0')
        self.save_glb()
        self.reject('UV 或法线')
        attributes['TEXCOORD_0'] = uv
        node['translation'] = [0, 0.001, 0]
        self.save_glb()
        self.reject('顶点已烘焙')

    def test_display_model_requires_closed_single_shell(self):
        self.load_model('mug')
        primitive = self.doc['meshes'][self.doc['nodes'][0]['mesh']]['primitives'][0]
        indices = self.doc['accessors'][primitive['indices']]
        indices['count'] -= 3
        self.save_glb()
        self.reject('封闭流形')
        indices['count'] += 3
        view = self.doc['bufferViews'][indices['bufferView']]
        start = 8 + view.get('byteOffset', 0) + indices.get('byteOffset', 0)  # 跳过 BIN 块头。
        code = {5121: 'B', 5123: 'H', 5125: 'I'}[indices['componentType']]
        first = struct.unpack_from(f'<3{code}', self.payload, start)
        struct.pack_into(f'<3{code}', self.payload, start, first[0], first[0], first[2])
        self.save_glb()
        self.reject('退化三角形')
