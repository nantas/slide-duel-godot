"""编译 Sculta 原型模型并以严格门禁落地 glTF，或只读校验仓库内的 .sculta 文件。"""

import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[1]
GAME = ROOT / "game"
SKIPPED_DIRS = {".godot", "addons", "reports"}
UNITS = ("m", "cm", "mm", "um", "in", "ft")
VIEWS = ("quad", "front", "back", "right", "left", "top", "iso")
PART_COUNTERS = ("non_manifold_edges", "non_manifold_verts", "nan_verts", "degenerate_faces")
GLB_MAGIC = b"glTF"
PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
STRICT_ARGS = ("--scene", "--strict", "--critique", "--json")


class ScultaError(Exception):
    pass


def resolve(argument):
    path = Path(argument)
    return path if path.is_absolute() else ROOT / path


def display(path):
    try:
        return str(path.relative_to(ROOT))
    except ValueError:
        return str(path)


def run_sculta(arguments):
    binary = os.environ.get("SCULTA_BIN") or "sculta"
    try:
        result = subprocess.run([binary, *arguments], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                timeout=60)
    except subprocess.TimeoutExpired as error:
        raise ScultaError("Sculta 命令执行超时") from error
    except OSError as error:
        raise ScultaError(
            f"无法运行 Sculta CLI：{binary}（{error.strerror}）。"
            "请安装 sculta-3d 0.4.6+，或用 SCULTA_BIN 指定可执行文件。"
        ) from error
    if result.returncode == 2:
        raise ScultaError(
            "Sculta 拒绝了命令参数：\n"
            f"{result.stderr.decode(errors='replace').strip() or result.stdout.decode(errors='replace').strip()}"
        )
    try:
        report = json.loads(result.stdout)
    except ValueError:
        report = None
    if result.returncode and not isinstance(report, dict):
        detail = result.stderr.decode(errors="replace").strip() or result.stdout.decode(errors="replace").strip()
        raise ScultaError(f"Sculta 运行失败（退出码 {result.returncode}）：\n{detail}")
    if not isinstance(report, dict):
        raise ScultaError("Sculta 没有输出 JSON 观察结果，无法判定门禁。")
    return result.returncode, report


def gate(returncode, report):
    """返回诊断行列表，空列表表示通过。"""
    errors = []
    if returncode != 0:
        errors.append(f"Sculta 退出码为 {returncode}。")
    if report.get("ok") is not True:
        errors.append(f"求值失败：{report.get('error') or report.get('text') or 'ok 不为 true'}")
    parts = report.get("parts")
    if not isinstance(parts, dict) or not parts:
        errors.append("场景没有命名零件。")
        parts = {}
    for name, part in sorted(parts.items()):
        if not isinstance(part, dict):
            errors.append(f"{name}：零件观察结果不是对象。")
            continue
        if part.get("watertight") is not True:
            errors.append(f"{name}：几何不封闭（watertight={part.get('watertight')!r}）。")
        for counter in PART_COUNTERS:
            if isinstance(part.get(counter), bool) or part.get(counter) != 0:
                errors.append(f"{name}：{counter}={part.get(counter)!r}，须为 0。")
    lint = report.get("lint")
    if not isinstance(lint, dict):
        errors.append("观察结果缺少 lint。")
    elif lint.get("clean") is not True:
        findings = lint.get("findings")
        if not isinstance(findings, list) or not findings:
            errors.append("lint 未通过，但没有给出 finding。")
        for finding in findings if isinstance(findings, list) else []:
            if isinstance(finding, dict):
                errors.append(
                    f"[{finding.get('severity', '?')}|{finding.get('code', '?')}] "
                    f"{finding.get('part', '?')}：{finding.get('message', '')}"
                )
            else:
                errors.append(f"finding 不是对象：{finding!r}")
    return errors


def evaluate(source, extra=()):
    returncode, report = run_sculta(["eval", *STRICT_ARGS, *extra, str(source)])
    errors = gate(returncode, report)
    if errors:
        raise ScultaError(f"{display(source)} 未通过门禁：\n" + "\n".join(f"- {line}" for line in errors))
    return report


def stage(directory, suffix):
    descriptor, name = tempfile.mkstemp(prefix=".sculta-", suffix=suffix, dir=directory)
    os.close(descriptor)
    return Path(name)


def replace_file(source, target):
    umask = os.umask(0)
    os.umask(umask)
    source.chmod(0o666 & ~umask)
    os.replace(source, target)


def build(arguments):
    source = resolve(arguments.src)
    if not source.is_file():
        raise ScultaError(f"找不到 Sculta 源文件：{display(source)}")
    target = resolve(arguments.out) if arguments.out else source.with_suffix(".glb")
    if target.suffix != ".glb":
        raise ScultaError(f"--out 须为 .glb 路径：{display(target)}")
    if target.exists() and not target.is_file():
        raise ScultaError(f"--out 目标须为普通文件：{display(target)}")
    preview = resolve(arguments.preview) if arguments.preview else None
    outputs = [(target, ".glb")]
    if preview:
        if preview.suffix != ".png":
            raise ScultaError(f"--preview 须为 .png 路径：{display(preview)}")
        outputs.append((preview, ".png"))
    for destination, _ in outputs:
        if not destination.parent.is_dir():
            raise ScultaError(f"输出目录不存在，先创建目录：{display(destination.parent)}")
        if destination.exists() and not destination.is_file():
            raise ScultaError(f"输出目标须为普通文件：{display(destination)}")

    staged = {destination: stage(destination.parent, suffix) for destination, suffix in outputs}
    try:
        extra = ["--out", str(staged[target]), "--view", arguments.view, "--size", str(arguments.size)]
        if preview:
            extra += ["--render", str(staged[preview])]
        returncode, report = run_sculta(["eval", *STRICT_ARGS, "--unit", arguments.unit, *extra, str(source)])
        errors = gate(returncode, report)
        if errors:
            raise ScultaError(f"{display(source)} 未通过门禁，未写入 {display(target)}：\n"
                              + "\n".join(f"- {line}" for line in errors))
        for warning in report.get("warnings") or []:
            print(f"警告：{warning}")
        magics = {".glb": (GLB_MAGIC, "glTF"), ".png": (PNG_MAGIC, "PNG")}
        prepared = []
        for destination, suffix in outputs:
            staged_path = staged[destination]
            content = staged_path.read_bytes()
            if not content.startswith(magics[suffix][0]):
                raise ScultaError(f"Sculta 生成的{magics[suffix][1]}不是有效文件：{staged_path.name}")
            prepared.append((destination, staged_path, hashlib.sha256(content).hexdigest()))
        for destination, staged_path, _ in prepared:
            replace_file(staged_path, destination)
    finally:
        for path in staged.values():
            if path.exists():
                path.unlink()

    digests = {destination: digest for destination, _, digest in prepared}

    print(f"已编译 {display(source)}：{len(report['parts'])} 个零件 → {display(target)}")
    print(f"SHA-256 {digests[target]}")
    if preview:
        print(f"预览图 {display(preview)}")
    return 0


def find_sources(arguments):
    paths = [resolve(argument) for argument in arguments.paths]
    if not paths:
        paths = [GAME]
    sources = []
    for path in paths:
        if path.is_dir():
            for directory, names, files in os.walk(path):
                names[:] = sorted(name for name in names if name not in SKIPPED_DIRS)
                sources.extend(Path(directory) / name for name in sorted(files) if name.endswith(".sculta"))
        elif path.is_file():
            if path.suffix != ".sculta":
                raise ScultaError(f"须为 .sculta 文件或目录：{display(path)}")
            sources.append(path)
        else:
            raise ScultaError(f"找不到路径：{display(path)}")
    return sources


def check(arguments):
    sources = find_sources(arguments)
    if not sources:
        print("没有找到 .sculta 文件。")
        return 0
    failed = 0
    for source in sources:
        try:
            report = evaluate(source)
        except ScultaError as error:
            failed += 1
            print(error, file=sys.stderr)
            continue
        print(f"已通过：{display(source)}（{len(report['parts'])} 个零件）")
    print(f"已校验 {len(sources)} 个 .sculta 文件，{failed} 个未通过。")
    return 1 if failed else 0


def main():
    parser = argparse.ArgumentParser(add_help=False)
    commands = parser.add_subparsers(dest="command", required=True)

    build_command = commands.add_parser("build", add_help=False, prog="just assets sculta")
    build_command.add_argument("src")
    build_command.add_argument("--out")
    build_command.add_argument("--preview")
    build_command.add_argument("--view", choices=VIEWS, default="quad")
    build_command.add_argument("--size", type=int, default=512)
    build_command.add_argument("--unit", choices=UNITS, default="m")

    check_command = commands.add_parser("check", add_help=False, prog="just check sculta")
    check_command.add_argument("paths", nargs="*")

    arguments = parser.parse_args()
    try:
        if arguments.command == "build" and arguments.size <= 0:
            raise ScultaError(f"--size 须为正整数：{arguments.size}")
        return build(arguments) if arguments.command == "build" else check(arguments)
    except ScultaError as error:
        print(f"{error}\n查看用法：just help {'assets' if arguments.command == 'build' else 'check'} sculta", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
