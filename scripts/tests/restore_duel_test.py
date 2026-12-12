"""用公开清单核对本地恢复边界。受限模型及其字节在 items 展示入口另行核对。"""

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
        self.assertEqual(sum(len(entries) for entries in groups.values()), 27)
        for key in 'sponge stapler balloon mug soap rubber_ball paper_ball book'.split():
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
                ('originals/sponge.sculta.raw', 'assets/sculta/book.sculta'),
                ('originals/sponge.glb.raw', 'public/models/book.glb'),
                ('models/sponge.sculta', 'duel_local/originals/book.sculta.raw'),
                ('models/sponge.glb', 'duel_local/originals/book.glb.raw'),
                ('models/sponge.glb', 'duel_local/models/book.sculta'),
            ]
            for target, source in cases:
                data = json.loads(restore_duel.MANIFEST.read_text())
                if target == 'repository':
                    data.pop('repository')
                    if source is not None:
                        data['repository'] = source
                else:
                    entry = next(row for row in data['files'] if row['target'] == 'duel_local/' + target)
                    entry['source'] = source
                manifest.write_text(json.dumps(data))
                for action in ('sync', 'verify'):
                    with self.subTest(target=target, source=source, action=action):
                        result = subprocess.run([sys.executable, '-B', 'scripts/restore_duel.py', action],
                                                cwd=root, env=env, capture_output=True, text=True, timeout=10)
                        self.assertEqual(result.returncode, 1)
                        self.assertIn('来源仓库' if target == 'repository' else '模型依赖', result.stderr)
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
