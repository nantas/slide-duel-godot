"""从本地 Git 对象恢复原型资源，保留锁定原件，离线重建受检的展示模型。"""

import argparse
import fcntl
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

import assets


MANIFEST = assets.ASSETS / 'duel_assets.json'
LOCAL = 'duel_local/'
# 让每处重叠只归一个实体。先保留原始几何和位姿，再从被遮挡件切掉占用体积。
OCCUPANTS = {
    'handle': ['body'],
    'pages': ['cover', 'bookmark'],
    'star': ['cover'],
    'pad': ['base'],
    'anvil': ['base'],
    'hinge_block': ['base', 'hinge_pin', 'arm_lower'],
    'channel': ['hinge_block', 'jaw_left', 'jaw_right', 'arm_lower'],
    'jaw_core': ['channel', 'jaw_left', 'jaw_right', 'arm_lower'],
    'jaw_left': ['arm_lower'],
    'jaw_right': ['arm_lower'],
    'arm_upper': ['arm_lower'],
}
# 仅处理此版本带 flat + mat 的命名实体，私有中间体和位置表达式原样保留。
PART = re.compile(r'^([a-z][a-z_]*)\s*=\s*((?:(?!^\w+\s*=).)*?)\s*\|\s*flat\(\)\s*\|\s*(mat\([^\n]*\))', re.M | re.S)


def adapt(source):
    if source.count('units("m")') != 1:
        raise assets.AssetError('模型缺少米制单位。')
    solids = []

    def reserve(match):
        name, shape, material = match.groups()
        cuts = ''.join(f' | cut(_raw_{other})' for other in OCCUPANTS.get(name, ()))
        solids.append(f'{name} = _raw_{name}{cuts} | flat() | {material} | unwrap()')
        return f'_raw_{name} = {shape}'

    raw = PART.sub(reserve, source.replace('units("m")', ''))
    if not solids:
        raise assets.AssetError('没有可导出的命名零件。')
    return '\n'.join(['units("m")', raw, *solids, ''])


def read_inventory():
    raw = MANIFEST.read_bytes()
    data = json.loads(raw)
    if data.get('repository') != 'nantas/slide-duel':
        raise assets.AssetError('来源仓库须为 nantas/slide-duel。')
    commit = data['commit']
    if not re.fullmatch('[0-9a-f]{40}', commit):
        raise assets.AssetError('须锁定完整的提交 SHA。')
    files = {}
    groups = {}
    for entry in data['files']:
        path = assets.relative_path(entry['target'])
        source = assets.relative_path(entry['source'])
        digest = entry['sha256']
        if not path.startswith(LOCAL) or path in files or not re.fullmatch('[0-9a-f]{64}', digest):
            raise assets.AssetError(f'锁内路径或哈希无效：{path}')
        files[path] = assets.Asset(source, path, digest)
        if not source.startswith(LOCAL):
            root, name = source.split('/', 1)
            groups.setdefault(root, {})[path] = assets.Asset(name, path, digest)
    if len(files) != 43:
        raise assets.AssetError('清单不完整，需 27 个来源和 16 个派生文件。')
    model_ids = {Path(path).stem for path in files if path.startswith(LOCAL + 'models/') and path.endswith('.glb')}
    if len(model_ids) != 8:
        raise assets.AssetError('模型依赖不完整，需八件 GLB。')
    for key in model_ids:
        original = f'{LOCAL}originals/{key}'
        model = f'{LOCAL}models/{key}'
        links = {
            original + '.sculta.raw': f'assets/sculta/{key}.sculta',
            original + '.glb.raw': f'public/models/{key}.glb',
            model + '.sculta': original + '.sculta.raw',
            model + '.glb': model + '.sculta',
        }
        for target, expected in links.items():
            if target not in files or files[target].source != expected:
                raise assets.AssetError(f'模型依赖不符，{target} 须来自 {expected}。')
    for entry in files.values():
        if entry.source.startswith(LOCAL) and entry.source not in files:
            raise assets.AssetError(f'找不到派生输入：{entry.source}')
    return assets.Lock(raw, commit, '', files), groups


def prepare(lock, groups, stage):
    sources = {}
    # 上游原型分布在多个 Git 子树，未发布 dist 包。沿用资产管线的只读提取和冲突保护。
    for root, entries in groups.items():
        subdir = stage / root
        subdir.mkdir()
        sources.update(assets.stage_sources(assets.Lock(lock.raw, lock.commit, root, entries), subdir))
    for target, asset in lock.files.items():
        if not target.endswith('.sculta'):
            continue
        source = stage / Path(target).name
        source.write_text(adapt(sources[asset.source].read_text()))
        subprocess.run([sys.executable, '-B', str(assets.ROOT / 'scripts/sculta.py'), 'build', str(source)],
                       cwd=assets.ROOT, check=True, timeout=30)
        sources[target] = source
        sources[str(Path(target).with_suffix('.glb'))] = source.with_suffix('.glb')
    for target, entry in lock.files.items():
        if target not in sources or assets.file_hash(sources[target]) != entry.sha256:
            raise assets.AssetError(f'未生成或哈希不符：{target}，请核对来源与 Sculta 版本。')
    return sources


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['sync', 'verify'])
    args = parser.parse_args()
    for directory in (assets.ASSETS.parent, assets.ASSETS):
        if directory.is_symlink() or not directory.is_dir():
            raise assets.AssetError(f'需要普通目录：{directory}')
    descriptor = os.open(assets.ASSETS, os.O_RDONLY | os.O_DIRECTORY)
    try:
        fcntl.flock(descriptor, fcntl.LOCK_EX)
        lock, groups = read_inventory()
        if args.action == 'sync':
            with tempfile.TemporaryDirectory(prefix='.duel-stage-', dir=assets.ASSETS) as directory:
                stage = Path(directory)
                sources = prepare(lock, groups, stage)
                changes = assets.write_plan(lock, None, sources, stage, False)
                assets.apply_plan(changes, stage)
                print(f'写入 {len(changes)} 项。')
        assets.verify(lock)
    finally:
        os.close(descriptor)


if __name__ == '__main__':
    try:
        main()
    except (assets.AssetError, OSError, KeyError, ValueError, subprocess.SubprocessError) as error:
        sys.exit(f'原型资源校验失败：{error}')
