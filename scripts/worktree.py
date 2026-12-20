"""解析、验证和移除受管 worktree。"""

import argparse
import os
from pathlib import Path
import subprocess
import sys


def git(*args, cwd=None):
    return subprocess.run(
        ["git", "--no-optional-locks", *args], cwd=cwd, stdout=subprocess.PIPE,
        check=True, timeout=30,
    ).stdout


def worktree_path(name):
    if (not name or name in {".", ".."} or name.startswith("-")
            or any(char in "/\\" or ord(char) < 32 or ord(char) == 127 for char in name)):
        raise ValueError(f"无效的 worktree 名称：{name!r}")
    configured_root = os.environ.get("GODOT_WORKTREE_DIR")
    if configured_root:
        root = Path(configured_root).expanduser()
    else:
        main = Path(registered_worktrees()[0]["worktree"])
        root = main.with_name(f"{main.name}-worktrees")
    if root.is_symlink():
        raise ValueError(f"worktree 路径含符号链接：{root}")
    target = root.resolve() / name
    if target.is_symlink():
        raise ValueError(f"worktree 路径含符号链接：{target}")
    return target


def registered_worktrees():
    output = git("worktree", "list", "--porcelain", "-z")
    return [dict(os.fsdecode(field).partition(" ")[::2] for field in entry.split(b"\0"))
            for entry in output.rstrip(b"\0").split(b"\0\0")]


def registered_worktree(target):
    worktrees = registered_worktrees()
    resolved = target.resolve()
    registered = next((entry for entry in worktrees[1:] if Path(entry["worktree"]).resolve() == resolved), None)
    if registered is None or "prunable" in registered:
        raise ValueError(f"worktree 未有效注册：{target}")
    if not resolved.is_dir() or resolved.parent != target.parent.resolve(strict=True):
        raise ValueError(f"worktree 路径不在受管目录内：{target}")
    return resolved, registered, Path(worktrees[0]["worktree"])


def points_into_worktree(symref, git_dir):
    parts = symref.split(b"/", 2)
    if len(parts) != 3 or parts[0].lower() != b"worktrees":
        return False
    namespace, worktree_id, _ = parts
    common_dir = os.path.dirname(os.path.dirname(git_dir))
    return os.path.samefile(git_dir, os.path.join(common_dir, namespace, worktree_id))


def remove(target, entry, main):
    if "locked" in entry:
        raise ValueError(f"worktree 已锁定，无法移除：{target}")
    status = git("status", "--porcelain=v1", "-z", "--no-renames", "--ignore-submodules=none",
                 "--untracked-files=all", cwd=target)
    if status:
        raise ValueError(f"worktree 有未提交改动或未跟踪文件，无法移除：{target}")

    branch = entry.get("branch")
    head = entry["HEAD"]
    if not branch:
        git_dir = git("rev-parse", "--absolute-git-dir", cwd=target).removesuffix(b"\n")
        symrefs = git("for-each-ref", "--format=%(symref)", "--contains=" + head, cwd=main)
        if all(points_into_worktree(symref, git_dir) for symref in symrefs.splitlines()):
            raise ValueError(f"detached HEAD 提交 {head} 无引用可达，无法移除。"
                             "请在该 worktree 运行 git branch <name> 或 git tag <name> 保存提交。")

    source = main if Path.cwd() == target else Path.cwd()
    subprocess.run(["git", "worktree", "remove", "--", str(target)], cwd=source, check=True, timeout=30)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    for action in ("path", "test", "remove"):
        command = sub.add_parser(action)
        command.add_argument("name")
        if action == "test":
            command.add_argument("args", nargs=argparse.REMAINDER)
    args = parser.parse_args(argv)
    try:
        target = worktree_path(args.name)
        if args.action == "path":
            print(target)
        else:
            target, entry, main_repo = registered_worktree(target)
            if args.action == "test":
                os.chdir(target)
                os.execvp("just", ["just", "--justfile", "./justfile", "check", "unit", *args.args])
            remove(target, entry, main_repo)
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        print(str(error), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
