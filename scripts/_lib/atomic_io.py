"""同目录临时文件和成组原子替换。"""

from __future__ import annotations

import os
from pathlib import Path
import tempfile
from typing import Mapping


def _fsync_directory(path: Path) -> None:
    descriptor = os.open(path, os.O_RDONLY)
    try:
        os.fsync(descriptor)
    finally:
        os.close(descriptor)


def atomic_write_group(targets: Mapping[Path, str | bytes]) -> None:
    """将多个文件依次替换到位，替换失败时恢复已替换目标。"""
    if not targets:
        return
    normalized = [(Path(path), content) for path, content in targets.items()]
    temporary: list[tuple[Path, Path]] = []
    backups: dict[Path, bytes | None] = {}
    replaced: list[Path] = []
    try:
        for target, content in normalized:
            target.parent.mkdir(parents=True, exist_ok=True)
            fd, name = tempfile.mkstemp(dir=target.parent, prefix=f".{target.name}.", suffix=".tmp")
            temp = Path(name)
            temporary.append((target, temp))
            try:
                data = content.encode("utf-8") if isinstance(content, str) else bytes(content)
                with os.fdopen(fd, "wb") as stream:
                    stream.write(data)
                    stream.flush()
                    os.fsync(stream.fileno())
            except BaseException:
                temp.unlink(missing_ok=True)
                raise
            backups[target] = target.read_bytes() if target.exists() else None
        for target, temp in temporary:
            os.replace(temp, target)
            replaced.append(target)
            _fsync_directory(target.parent)
    except BaseException as error:
        rollback_failures: list[Path] = []
        for target in reversed(replaced):
            backup = backups[target]
            try:
                if backup is None:
                    target.unlink(missing_ok=True)
                else:
                    fd, name = tempfile.mkstemp(dir=target.parent, prefix=f".{target.name}.rollback.")
                    rollback = Path(name)
                    try:
                        with os.fdopen(fd, "wb") as stream:
                            stream.write(backup)
                            stream.flush()
                            os.fsync(stream.fileno())
                        os.replace(rollback, target)
                    finally:
                        rollback.unlink(missing_ok=True)
                _fsync_directory(target.parent)
            except OSError:
                rollback_failures.append(target)
        if rollback_failures:
            paths = ", ".join(str(path) for path in rollback_failures)
            raise RuntimeError(f"原子替换回滚失败：{paths}") from error
        raise
    finally:
        for _, temp in temporary:
            temp.unlink(missing_ok=True)
