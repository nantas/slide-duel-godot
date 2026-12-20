"""按 Git 变更路径选择并运行检查。"""

import argparse
import json
import os
from pathlib import Path, PurePosixPath
import re
import shlex
import subprocess
import sys

ROOT_DIR = Path(__file__).resolve().parents[2]
if str(ROOT_DIR) not in sys.path:
    sys.path.insert(0, str(ROOT_DIR))


CONFIG = Path("check-radius.json")
def clean_git_environment():
    return {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}


def allowed_unmatched(path):
    if path.endswith("/.gitkeep"):
        return True
    from scripts.check_architecture import STATIC_UNCHECKED_ALLOWLIST
    return path in STATIC_UNCHECKED_ALLOWLIST

def git_comparison(pre_commit):
    if pre_commit:
        return ["--cached"]
    base = os.environ.get("GODOT_CHECK_BASE")
    if base:
        commit = subprocess.run(
            ["git", "rev-parse", "--verify", "--end-of-options", f"{base}^{{commit}}"],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=30,
        )
        if commit.returncode:
            raise ValueError("请先获取基准提交，再将 GODOT_CHECK_BASE 设为该提交。")
        return [commit.stdout.strip(), "HEAD"]
    if os.environ.get("CI", "") in ("", "false", "0"):
        return ["--cached"]
    raise ValueError("请将 GODOT_CHECK_BASE 设为 CI 的基准提交。")


def diff_paths(comparison, pathspecs=()):
    # 将重命名视为删除和新增，以匹配两端的规则。
    output = subprocess.check_output([
        "git", "diff", "--name-only", "-z", "--no-ext-diff", "--no-renames", *comparison,
        "--", *pathspecs,
    ], timeout=30)

    return {os.fsdecode(path) for path in output.split(b"\0") if path}


def is_repo_glob(value):
    if not isinstance(value, str) or not value or "\0" in value:
        return False
    pattern = value.removeprefix("!").removesuffix("/")
    path = PurePosixPath(pattern)
    return bool(path.parts) and not path.is_absolute() and ".." not in path.parts and path.as_posix() == pattern


def check_recipe(command):
    if command[1].startswith("check::"):
        return command[1].removeprefix("check::")
    if command[1] == "check" and len(command) > 2:
        return command[2]
    return None


def parse_check(value):
    if not isinstance(value, str) or "\0" in value:
        raise ValueError("checks 中的每一项都应是 Just 命令字符串。")
    command = tuple(shlex.split(value))
    if len(command) < 2 or command[0] != "just":
        raise ValueError(f"请填写完整的 Just 命令：{value}")
    if check_recipe(command) in ("affected", "pre-commit"):
        raise ValueError(f"检查命令会递归调用选查入口：{value}")
    return command


def load_rules(*, staged):
    if staged:
        content = subprocess.check_output(["git", "show", f":{CONFIG}"], timeout=30).decode("utf-8")
    else:
        content = CONFIG.read_text(encoding="utf-8")
    try:
        rules = json.loads(content)
    except json.JSONDecodeError as error:
        raise ValueError(f"{CONFIG}:{error.lineno}:{error.colno} JSON 格式错误：{error.msg}") from error
    if not isinstance(rules, list):
        raise ValueError(f"{CONFIG} 的顶层应为规则数组。")
    recipe_file = Path(__file__).resolve().parent / "mod.just"
    recipe_names = set()
    for line in recipe_file.read_text(encoding="utf-8").splitlines():
        if line.startswith("[") or not line or line.startswith(" ") or line.startswith("#"):
            continue
        match = re.match(r"([A-Za-z][A-Za-z0-9_-]*)\b.*:", line)
        if match:
            recipe_names.add(match.group(1))
    for index, rule in enumerate(rules, start=1):
        location = f"{CONFIG} 的第 {index} 条规则"
        if not isinstance(rule, dict) or rule.keys() != {"checks", "files"}:
            raise ValueError(f"{location}需要 checks 和 files。")
        checks = rule["checks"]
        if not isinstance(checks, list) or not checks:
            raise ValueError(f"{location}的 checks 应为非空数组。")
        try:
            parsed_checks = [parse_check(check) for check in checks]
        except ValueError as error:
            raise ValueError(f"{location}的 checks 无效：{error}") from error
        for command in parsed_checks:
            recipe = check_recipe(command)
            if recipe not in recipe_names:
                raise ValueError(f"{location}引用了不存在的 Just 配方：{recipe}")
        rule["checks"] = parsed_checks
        files = rule["files"]
        if not isinstance(files, list) or not files or not all(map(is_repo_glob, files)):
            raise ValueError(f"{location}的 files 应为非空的仓库相对路径或 glob 数组。")
        if all(pattern.startswith("!") for pattern in files):
            raise ValueError(f"{location}的 files 至少需要一个包含模式。")
    return rules


def glob_pathspec(pattern):
    flags = "top,glob,exclude" if pattern.startswith("!") else "top,glob"
    pattern = pattern.removeprefix("!")
    if pattern.endswith("/"):
        pattern += "**"
    return f":({flags}){pattern}"


def select_checks(comparison, rules, pre_commit):
    changed = diff_paths(comparison)
    all_selected = {}
    for rule in rules:
        matches = diff_paths(comparison, map(glob_pathspec, rule["files"]))
        if matches:
            for check in rule["checks"]:
                all_selected.setdefault(check, set()).update(matches)
    selected = {
        check: paths for check, paths in all_selected.items()
        if not pre_commit or check_recipe(check) != "unit"
    }
    unmatched = changed.difference(*all_selected.values())
    return selected, unmatched


def check_timeout(command):
    override = os.environ.get("GODOT_CHECK_TIMEOUT_SEC")
    if override is not None:
        try:
            timeout = float(override)
        except ValueError as error:
            raise ValueError("GODOT_CHECK_TIMEOUT_SEC 必须是正数。") from error
        if not timeout > 0:
            raise ValueError("GODOT_CHECK_TIMEOUT_SEC 必须是正数。")
        return timeout
    return 1800 if check_recipe(command) == "unit" else 600


def main():
    parser = argparse.ArgumentParser(prog="just check affected", description="按 Git 变更运行受影响的检查。")
    parser.add_argument("--dry-run", action="store_true", help="显示所选检查和触发路径。")
    parser.add_argument("--pre-commit", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args()

    try:
        comparison = git_comparison(args.pre_commit)
        rules = load_rules(staged=args.pre_commit)
        selected, unmatched = select_checks(comparison, rules, args.pre_commit)
        unmatched = {path for path in unmatched if not allowed_unmatched(path)}
        unit_paths = set()
        if args.pre_commit:
            for rule in rules:
                if any(check_recipe(check) == "unit" for check in rule["checks"]):
                    unit_paths.update(diff_paths(comparison, map(glob_pathspec, rule["files"])))
        for path in sorted(unmatched):
            print(f"未匹配检查：{path}", flush=True)
        strict_unmatched = args.pre_commit or os.environ.get("CI", "") not in ("", "false", "0")
        if unmatched and strict_unmatched:
            for check, paths in selected.items():
                print(f"{shlex.join(check)} <- {', '.join(sorted(paths))}", flush=True)
            return 1
        if unit_paths and args.pre_commit:
            print(f"已跳过 just check unit（触发路径：{', '.join(sorted(unit_paths))}），提交后推送前请手动运行 just check unit。", flush=True)
        if not selected:
            if unit_paths and args.pre_commit:
                return 0
            print("没有匹配的检查，跳过。", flush=True)
            return 0
        for check, paths in selected.items():
            print(f"{shlex.join(check)} <- {', '.join(sorted(paths))}", flush=True)
        if not args.dry_run:
            for check in selected:
                env = clean_git_environment()
                if args.pre_commit and check_recipe(check) == "punctuation":
                    env["GODOT_PUNCTUATION_STAGED"] = "1"
                timeout = check_timeout(check)
                try:
                    subprocess.run(check, check=True, env=env, timeout=timeout)
                except subprocess.TimeoutExpired as error:
                    print(f"选查超时：{shlex.join(error.cmd)}（超过 {timeout:g} 秒）", file=sys.stderr)
                    return 124
    except (OSError, ValueError) as error:
        print(f"选查失败：{error}", file=sys.stderr)
        return 1
    except subprocess.CalledProcessError as error:
        return error.returncode if error.returncode > 0 else 128 - error.returncode
    return 0


if __name__ == "__main__":
    sys.exit(main())
