"""用公开清单核对本地恢复边界。受限模型及其字节在 items 展示入口另行核对。"""

import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'scripts'))
import assets
import restore_duel


class RestoreDuelTest(unittest.TestCase):
    def test_sources_and_generated_models_are_local_only(self):
        lock, groups = restore_duel.read_inventory()
        self.assertEqual(lock.commit, '3973f50ede0c45dc0dcf444151996e0b8c0b59ae')
        self.assertEqual(len(lock.files), 66)
        self.assertEqual(sum(len(entries) for entries in groups.values()), 40)
        for name in ('mic-grille', 'plunger-wood', 'poop-plush', 'sponge-pores'):
            path = 'duel_local/textures/' + name.replace('-', '_') + '.png'
            self.assertEqual(lock.files[path].source, f'public/textures/{name}.png')
        keys = ('sponge stapler balloon mug soap rubber_ball paper_ball book '
                'microphone plunger penguin_tumbler piggy_bank poop_plush')
        for key in keys.split():
            generated = f'duel_local/models/{key}'
            original = f'duel_local/originals/{key}'
            self.assertEqual(lock.files[generated + '.glb'].source, generated + '.sculta')
            self.assertEqual(lock.files[generated + '.sculta'].source, original + '.sculta.raw')
            self.assertEqual(lock.files[original + '.glb.raw'].source, f'public/models/{key}.glb')
        paths = ['game/assets/' + target for target in lock.files]
        sidecars = [name + '.import' for name in paths]
        result = subprocess.run(['git', 'check-ignore', '--no-index', '--stdin'], cwd=ROOT, text=True,
                                input='\n'.join(paths + sidecars) + '\n', capture_output=True, check=True, timeout=10)
        self.assertEqual(set(result.stdout.splitlines()), set(paths))

    def test_blender_models_leave_all_66_hashes_and_40_sources_unchanged(self):
        current, sources = restore_duel.read_inventory()
        data = json.loads(current.raw)
        self.assertIn('hotdog', data.pop('blender_models'))
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'thirteen.json'
            path.write_text(json.dumps(data, indent=2) + '\n')
            with patch.object(restore_duel, 'MANIFEST', path):
                old, old_sources = restore_duel.read_inventory()
        self.assertEqual(hashlib.sha256(old.raw).hexdigest(),
                         'd1f8b8bd70e9c3d3367142b2dcf04aecabd2f95b3cff3388c85e0cbd2d19b290')
        self.assertEqual((current.files, sources), (old.files, old_sources))
        self.assertNotIn('duel_local/models/hotdog.glb', current.files)

    def test_legacy_manifest_is_unchanged_and_still_accepted(self):
        data = json.loads(restore_duel.MANIFEST.read_text())
        data.pop('blender_models', None)
        data['commit'] = '9fdbc3038c9379163694734bdc62ceec24108315'
        additions = ('microphone', 'plunger', 'penguin_tumbler', 'piggy_bank', 'poop_plush', 'mic_grille')
        data['files'] = [row for row in data['files'] if not any(name in row['target'] for name in additions)]
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'legacy.json'
            path.write_text(json.dumps(data, indent=2) + '\n')
            with patch.object(restore_duel, 'MANIFEST', path):
                lock, groups = restore_duel.read_inventory()
            self.assertEqual(len(lock.files), 43)
            self.assertEqual(sum(len(entries) for entries in groups.values()), 27)
            self.assertEqual(hashlib.sha256(lock.raw).hexdigest(),
                             'af5e72eb4a324ed4f3a32440ed89dde7e3762a3420034995b79286983d4f7be4')

    def test_incomplete_or_escaping_inventory_is_rejected(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'inventory.json'
            data = json.loads(restore_duel.MANIFEST.read_text())
            with patch.object(restore_duel, 'MANIFEST', path):
                removed = data['files'].pop()
                path.write_text(json.dumps(data))
                with self.assertRaisesRegex(assets.AssetError, '清单不完整'):
                    restore_duel.read_inventory()
                removed['target'] = 'ui/other.mp3'
                data['files'].append(removed)
                path.write_text(json.dumps(data))
                with self.assertRaisesRegex(assets.AssetError, '路径或哈希无效'):
                    restore_duel.read_inventory()

    def test_commands_reject_wrong_origin_before_reading_or_writing_assets(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            scripts = root / 'scripts'
            scripts.mkdir()
            for name in ('assets.py', 'restore_duel.py'):
                shutil.copyfile(ROOT / 'scripts' / name, scripts / name)
            manifest = root / 'game/assets/duel_assets.json'
            manifest.parent.mkdir(parents=True)
            env = dict(os.environ, GODOT_ASSETS_DIR=str(root / 'no-repository'))
            cases = [
                ('repository', None),
                ('repository', 'unknown'),
                ('commit', '0' * 40),
                ('sculta', '0.4.5'),
                ('textures/mic_grille.png', 'public/textures/plunger-wood.png'),
                ('textures/plunger_wood.png', 'duel_local/models/plunger.glb'),
                ('textures/poop_plush.png', 'public/textures/sponge-pores.png'),
                ('originals/penguin_tumbler.glb.raw', 'public/models/piggy_bank.glb'),
                ('models/piggy_bank.sculta', 'duel_local/originals/mug.sculta.raw'),
                ('originals/sponge.sculta.raw', 'assets/sculta/book.sculta'),
                ('originals/sponge.glb.raw', 'public/models/book.glb'),
                ('models/sponge.sculta', 'duel_local/originals/book.sculta.raw'),
                ('models/sponge.glb', 'duel_local/originals/book.glb.raw'),
                ('models/sponge.glb', 'duel_local/models/book.sculta'),
            ]
            for target, source in cases:
                data = json.loads(restore_duel.MANIFEST.read_text())
                if target in ('repository', 'commit', 'sculta'):
                    data.pop(target)
                    if source is not None:
                        data[target] = source
                else:
                    entry = next(row for row in data['files'] if row['target'] == 'duel_local/' + target)
                    entry['source'] = source
                manifest.write_text(json.dumps(data))
                for action in ('sync', 'verify'):
                    with self.subTest(target=target, source=source, action=action):
                        result = subprocess.run([sys.executable, '-B', 'scripts/restore_duel.py', action],
                                                cwd=root, env=env, capture_output=True, text=True, timeout=10)
                        self.assertEqual(result.returncode, 1)
                        errors = {'repository': '来源仓库', 'sculta': 'Sculta', 'commit': '提交 SHA', 'textures': '资源依赖'}
                        self.assertIn(errors.get(target.split('/')[0], '模型依赖'), result.stderr)
                        self.assertEqual(list(manifest.parent.iterdir()), [manifest])

    def test_missing_original_is_diagnosed_even_if_a_model_is_present(self):
        lock, _ = restore_duel.read_inventory()
        with tempfile.TemporaryDirectory() as folder, patch.object(assets, 'ASSETS', Path(folder)):
            path = Path(folder) / 'duel_local/models/book.glb'
            path.parent.mkdir(parents=True)
            path.write_bytes((ROOT / 'game/shared/models/prototype_block.glb').read_bytes())
            with self.assertRaises(assets.AssetError) as error:
                assets.verify(lock)
            self.assertIn('缺少原件：duel_local/originals/book.sculta.raw', str(error.exception))
            self.assertIn('SHA-256 不符：duel_local/models/book.glb', str(error.exception))
