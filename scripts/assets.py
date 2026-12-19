"""按可选资产锁恢复和校验当前 worktree 的原件。"""

import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import unicodedata
from contextlib import contextmanager
from dataclasses import dataclass


ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "game/assets"
LOCK = "assets.lock.json"


class AssetError(Exception):
    pass


class RollbackError(AssetError):
    pass


@dataclass(frozen=True)
class Asset:
    source: str
    target: str
    sha256: str


@dataclass(frozen=True)
class Lock:
    raw: bytes
    commit: str
    dist: str
    files: dict[str, Asset]


def relative_path(value):
    if (
        not isinstance(value, str)
        or any(part in ("", ".", "..") for part in value.split("/"))
        or any(ord(char) < 32 or char in "\\:" for char in value)
    ):
        raise AssetError(f"预期使用斜杠分隔的相对路径：{value!r}")
    return value


def read_lock(raw):
    data = json.loads(raw)
    if not isinstance(data, dict) or not isinstance(data.get("repository"), str) or not data["repository"].strip():
        raise AssetError("资产锁须包含非空的 repository 来源标识。")
    commit = data.get("commit")
    if not isinstance(commit, str) or not re.fullmatch(r"[0-9a-fA-F]{40}|[0-9a-fA-F]{64}", commit):
        raise AssetError("资产锁的 commit 须为完整的 Git 提交 SHA。")
    dist = relative_path(data.get("dist"))
    if not re.fullmatch(r"dist/[^/]+", dist):
        raise AssetError("资产锁的 dist 须形如 dist/<版本>。")
    entries = data.get("files")
    if not isinstance(entries, list):
        raise AssetError("资产锁的 files 须为数组。")

    files = {}
    destinations = {LOCK}
    for entry in entries:
        if not isinstance(entry, dict):
            raise AssetError("files 中的每一项须为对象。")
        source = relative_path(entry.get("source"))
        target = relative_path(entry.get("target"))
        normalized = unicodedata.normalize("NFD", target).casefold()
        if normalized in destinations:
            raise AssetError(f"资产锁包含冲突的目标路径：{target}")
        digest = entry.get("sha256")
        if not isinstance(digest, str) or not re.fullmatch(r"[0-9a-fA-F]{64}", digest):
            raise AssetError(f"缺少有效的 SHA-256：{target}")
        destinations.add(normalized)
        files[target] = Asset(source, target, digest.lower())
    for target in destinations:
        if any(str(parent) in destinations for parent in Path(target).parents):
            raise AssetError(f"目标文件路径同时用作目录：{target}")
    return Lock(raw, commit.lower(), dist, files)


def regular_file(root, relative):
    path = root / relative
    for directory in reversed(path.parents):
        if directory == root or root not in directory.parents:
            continue
        try:
            mode = directory.lstat().st_mode
        except FileNotFoundError:
            return None
        if not stat.S_ISDIR(mode):
            raise AssetError(f"目标上级路径须为普通目录：{directory}")
    try:
        mode = path.lstat().st_mode
    except FileNotFoundError:
        return None
    if not stat.S_ISREG(mode):
        raise AssetError(f"目标须为普通文件：{path}")
    return stat.S_IMODE(mode)


def file_hash(path):
    with path.open("rb") as stream:
        digest = hashlib.sha256()
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def verify(lock):
    errors = []
    for asset in lock.files.values():
        if regular_file(ASSETS, asset.target) is None:
            errors.append(f"缺少原件：{asset.target}")
        elif file_hash(ASSETS / asset.target) != asset.sha256:
            errors.append(f"原件的 SHA-256 不符：{asset.target}")
    if errors:
        raise AssetError("\n".join(errors))
    print(f"已校验 {len(lock.files)} 项原件。", flush=True)


def stage_sources(lock, stage):
    configured = os.environ.get("GODOT_ASSETS_DIR")
    if not configured:
        raise AssetError("请将 GODOT_ASSETS_DIR 设为本地资产仓检出的路径。")
    repo = Path(configured).expanduser().resolve(strict=True)
    environment = os.environ.copy()

    def git(*args, stdout=subprocess.PIPE):
        result = subprocess.run(
            ["git", "-C", str(repo), "--literal-pathspecs", *args],
            stdout=stdout, stderr=subprocess.PIPE, env=environment, timeout=300,
        )
        if result.returncode:
            raise AssetError(f"读取本地资产仓失败：{result.stderr.decode(errors='replace').strip()}")
        return result.stdout

    for variable in git("rev-parse", "--local-env-vars").decode("ascii").splitlines():
        environment.pop(variable, None)
    environment.update(GIT_ALLOW_PROTOCOL="", GIT_NO_LAZY_FETCH="1", GIT_NO_REPLACE_OBJECTS="1")
    if Path(os.fsdecode(git("rev-parse", "--show-toplevel").rstrip(b"\n"))).resolve() != repo:
        raise AssetError(f"GODOT_ASSETS_DIR 须指向资产仓检出的根目录：{repo}")
    if git("cat-file", "-t", lock.commit).strip() != b"commit":
        raise AssetError(f"锁指定的对象须为 Git 提交：{lock.commit}")
    if git("cat-file", "-t", f"{lock.commit}:{lock.dist}").strip() != b"tree":
        raise AssetError(f"锁指定的 dist 须为提交内的目录：{lock.dist}")
    entries = {}
    listing = git("ls-tree", "-r", "-z", lock.commit, "--", lock.dist)
    for record in listing.rstrip(b"\0").split(b"\0"):
        mode_info, _, name = record.partition(b"\t")
        if mode_info.startswith((b"100644 blob ", b"100755 blob ")):
            entries[name] = mode_info.split()[2].decode("ascii")

    result = {}
    for index, asset in enumerate(lock.files.values()):
        git_path = f"{lock.dist}/{asset.source}"
        blob = entries.get(os.fsencode(git_path))
        if blob is None:
            raise AssetError(f"提交内找不到普通文件：{git_path}")
        path = stage / f"source-{index}"
        with path.open("wb") as stream:
            git("cat-file", "blob", blob, stdout=stream)
        if file_hash(path) != asset.sha256:
            raise AssetError(f"交付文件的 SHA-256 不符：{git_path}")
        result[asset.target] = path
    return result


def write_plan(lock, previous, sources, stage, checkout):
    changes = []
    old_files = previous.files if previous else {}
    for target in old_files.keys() - lock.files.keys():
        if regular_file(ASSETS, target) is not None:
            raise AssetError(f"候选锁移除了仍在本地的旧原件：{target}。请先确认归属并移出目标目录。")
    for target, asset in lock.files.items():
        mode = regular_file(ASSETS, target)
        current = None
        if mode is not None:
            current = file_hash(ASSETS / target)
            if current == asset.sha256:
                continue
            if target not in old_files or current != old_files[target].sha256:
                raise AssetError(f"本地文件与资产锁冲突：{target}")
            sources[target].chmod(mode)
        changes.append((target, sources[target], current))
    if checkout and (previous is None or previous.raw != lock.raw):
        path = stage / "candidate-lock"
        path.write_bytes(lock.raw)
        mode = regular_file(ASSETS, LOCK)
        if mode is not None:
            path.chmod(mode)
        current = hashlib.sha256(previous.raw).hexdigest() if previous else None
        changes.append((LOCK, path, current))
    return changes


@contextmanager
def defer_interrupt():
    # Let each filesystem change enter the rollback log before handling Ctrl-C.
    previous = signal.pthread_sigmask(signal.SIG_BLOCK, {signal.SIGINT})
    try:
        yield
    finally:
        signal.pthread_sigmask(signal.SIG_SETMASK, previous)


def apply_plan(changes, stage):
    created_dirs = []
    applied = []
    try:
        for index, (target, source, expected) in enumerate(changes):
            destination = ASSETS / target
            for parent in reversed(destination.parents):
                if ASSETS not in parent.parents:
                    continue
                try:
                    with defer_interrupt():
                        parent.mkdir()
                        created_dirs.append(parent)
                except FileExistsError:
                    if not stat.S_ISDIR(parent.lstat().st_mode):
                        raise AssetError(f"目标上级路径须为普通目录：{parent}")
            if expected is not None:
                backup = stage / f"backup-{index}"
                os.link(destination, backup, follow_symlinks=False)
                if regular_file(stage, backup.name) is None or file_hash(backup) != expected:
                    raise AssetError(f"准备写入期间本地文件发生了变化：{target}")
            else:
                backup = None
            with defer_interrupt():
                if backup is None:
                    os.link(source, destination)
                else:
                    os.replace(source, destination)
                applied.append((destination, backup))
    except (OSError, AssetError, KeyboardInterrupt) as original_error:
        try:
            for destination, backup in reversed(applied):
                if backup is None:
                    destination.unlink()
                else:
                    os.replace(backup, destination)
            for directory in reversed(created_dirs):
                directory.rmdir()
        except (OSError, KeyboardInterrupt) as rollback_error:
            raise RollbackError(f"写入失败：{original_error}\n恢复失败：{rollback_error}\n备份目录：{stage}") from rollback_error
        raise


def run(arguments):
    checkout = arguments.command == "checkout"
    lock_path = ASSETS / LOCK
    raw = lock_path.read_bytes() if regular_file(ASSETS, LOCK) is not None else None
    previous = read_lock(raw) if raw is not None else None
    if previous is None and arguments.command not in ("checkout", "import"):
        raise AssetError(f"当前 worktree 没有资产锁：{lock_path.relative_to(ROOT)}")
    if arguments.command in ("verify", "import"):
        if previous is not None:
            verify(previous)
        if arguments.command == "import":
            return subprocess.run(["just", "import"], cwd=ROOT, timeout=300).returncode
        return 0

    lock = read_lock(arguments.lock.read_bytes()) if checkout else previous
    stage = Path(tempfile.mkdtemp(prefix=".assets-", dir=None if arguments.dry_run else ASSETS))
    preserve_stage = False
    try:
        sources = stage_sources(lock, stage)
        changes = write_plan(lock, previous, sources, stage, checkout)
        if arguments.dry_run:
            for target, _, _ in changes:
                print(f"将写入 game/assets/{target}")
            print(f"已验证交付，计划写入 {len(changes)} 项。")
        else:
            apply_plan(changes, stage)
            print(f"已验证交付，写入 {len(changes)} 项。")
    except RollbackError:
        preserve_stage = True
        raise
    finally:
        if not preserve_stage:
            shutil.rmtree(stage)
    return 0


def main():
    parser = argparse.ArgumentParser(add_help=False)
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("sync", "verify", "import", "checkout"):
        command = commands.add_parser(name, add_help=False, prog=f"just assets {name}")
        if name == "checkout":
            command.add_argument("lock", metavar="LOCK", type=Path)
        if name in ("sync", "checkout"):
            command.add_argument("--dry-run", action="store_true")
    arguments = parser.parse_args()
    try:
        for directory in (ASSETS.parent, ASSETS):
            if not stat.S_ISDIR(directory.lstat().st_mode):
                raise AssetError(f"资产目录须为普通目录：{directory}")
        # 锁住目录本身，同一 worktree 的命令无需创建额外的锁文件。
        descriptor = os.open(ASSETS, os.O_RDONLY | os.O_DIRECTORY)
        try:
            fcntl.flock(descriptor, fcntl.LOCK_EX)
            return run(arguments)
        finally:
            os.close(descriptor)
    except (AssetError, OSError, ValueError, KeyboardInterrupt) as error:
        print(f"{error or '操作已取消。'}\n查看用法：just help assets {arguments.command}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
