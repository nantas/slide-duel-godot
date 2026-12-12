"""Playtest 隔离取证与证据校验工具（仅使用 Python 标准库）。"""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import secrets
import signal
import struct
import subprocess
import sys
import zlib


PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
COLOR_CHANNELS = {2: 3, 6: 4}
RESERVED_PASSTHROUGH_FLAGS = frozenset({
    "--capture-dir",
    "--run-id",
    "--seed",
    "--auto",
    "--interactive",
})


def is_strict_int(value: object) -> bool:
    return isinstance(value, int) and not isinstance(value, bool)


def read_json_dict(path: Path, label: str) -> dict:
    try:
        raw = path.read_text(encoding="utf-8")
    except UnicodeDecodeError as error:
        raise ValueError(f"{label} UTF-8 解码失败：{error}") from error
    try:
        data = json.loads(raw)
    except json.JSONDecodeError as error:
        raise ValueError(f"{label} JSON 格式错误：{error}") from error
    if not isinstance(data, dict):
        raise ValueError(f"{label} 顶层必须为 JSON 对象")
    return data


def format_log_header(
    *,
    run_id: str,
    scene: str,
    mode: str,
    seed: int,
    head_sha: str,
    tree_sha: str,
    godot_version: str,
) -> str:
    return (
        f"[playtest_lab] run_id={run_id} scene={scene} mode={mode} seed={seed} "
        f"head={head_sha} tree={tree_sha} godot={godot_version}\n"
    )


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        while True:
            chunk = handle.read(65536)
            if not chunk:
                break
            digest.update(chunk)
    return digest.hexdigest()


def paeth_predictor(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def inspect_png(path: Path) -> tuple[int, int]:
    """校验 Godot 输出的 8-bit 非交错 RGB/RGBA PNG，并拒绝损坏、空白或纯色截图。"""
    data = path.read_bytes()
    if len(data) < 33 or not data.startswith(PNG_SIGNATURE):
        raise ValueError(f"无效的 PNG 文件头：{path}")

    offset = len(PNG_SIGNATURE)
    width = height = bit_depth = color_type = interlace = None
    idat_chunks = []
    saw_iend = False

    while offset < len(data):
        if offset + 12 > len(data):
            raise ValueError(f"PNG 块截断损坏：{path}")
        length, chunk_type = struct.unpack(">I4s", data[offset:offset + 8])
        offset += 8
        if offset + length + 4 > len(data):
            raise ValueError(f"PNG 块长度越界：{path}")
        payload = data[offset:offset + length]
        offset += length
        (expected_crc,) = struct.unpack(">I", data[offset:offset + 4])
        offset += 4
        actual_crc = zlib.crc32(chunk_type + payload) & 0xFFFFFFFF
        if actual_crc != expected_crc:
            raise ValueError(f"PNG CRC 校验失败（{chunk_type.decode('ascii', 'replace')}）：{path}")

        if chunk_type == b"IHDR":
            if length != 13:
                raise ValueError(f"PNG IHDR 长度无效：{path}")
            width, height, bit_depth, color_type, compression, filter_method, interlace = struct.unpack(
                ">IIBBBBB", payload
            )
            if width <= 0 or height <= 0:
                raise ValueError(f"PNG 尺寸无效（{width}x{height}）：{path}")
            if (
                bit_depth != 8
                or color_type not in COLOR_CHANNELS
                or compression != 0
                or filter_method != 0
                or interlace != 0
            ):
                raise ValueError(
                    f"不支持的 PNG 格式（仅支持 8-bit 非交错 RGB/RGBA）：{path}"
                )
        elif chunk_type == b"IDAT":
            idat_chunks.append(payload)
        elif chunk_type == b"IEND":
            saw_iend = True
            break

    if width is None or height is None or not idat_chunks or not saw_iend:
        raise ValueError(f"PNG 缺少必要块（IHDR/IDAT/IEND）：{path}")

    try:
        raw = zlib.decompress(b"".join(idat_chunks))
    except zlib.error as error:
        raise ValueError(f"PNG IDAT 解压失败：{path}（{error}）") from error

    bpp = COLOR_CHANNELS[color_type]
    stride = width * bpp
    expected_len = height * (1 + stride)
    if len(raw) != expected_len:
        raise ValueError(f"PNG 像素数据长度不匹配（预期 {expected_len}，实际 {len(raw)}）：{path}")

    prev_row = bytearray(stride)
    first_visible_pixel = None
    has_variation = False
    has_non_transparent = color_type != 6
    pos = 0
    for _ in range(height):
        filter_type = raw[pos]
        pos += 1
        row = bytearray(raw[pos:pos + stride])
        pos += stride
        if filter_type == 0:
            pass
        elif filter_type == 1:
            for i in range(bpp, stride):
                row[i] = (row[i] + row[i - bpp]) & 0xFF
        elif filter_type == 2:
            for i in range(stride):
                row[i] = (row[i] + prev_row[i]) & 0xFF
        elif filter_type == 3:
            for i in range(stride):
                left = row[i - bpp] if i >= bpp else 0
                row[i] = (row[i] + ((left + prev_row[i]) >> 1)) & 0xFF
        elif filter_type == 4:
            for i in range(stride):
                left = row[i - bpp] if i >= bpp else 0
                up = prev_row[i]
                up_left = prev_row[i - bpp] if i >= bpp else 0
                row[i] = (row[i] + paeth_predictor(left, up, up_left)) & 0xFF
        else:
            raise ValueError(f"PNG 扫描线过滤类型无效（{filter_type}）：{path}")

        if not has_variation or not has_non_transparent:
            for px_offset in range(0, stride, bpp):
                if color_type == 6 and row[px_offset + 3] == 0:
                    visible_pixel = b"\x00\x00\x00\x00"
                else:
                    if color_type == 6:
                        has_non_transparent = True
                    visible_pixel = bytes(row[px_offset:px_offset + bpp])
                if first_visible_pixel is None:
                    first_visible_pixel = visible_pixel
                elif visible_pixel != first_visible_pixel:
                    has_variation = True
        prev_row = row

    if not has_non_transparent:
        raise ValueError(f"PNG 为全透明空白截图：{path}")
    if not has_variation:
        raise ValueError(f"PNG 为空白或纯色截图：{path}")

    return width, height


def git_output(repo_root: Path, *args: str) -> str:
    return subprocess.check_output(
        ["git", *args],
        cwd=repo_root,
        text=True,
    ).strip()


def git_worktree_clean_against_index(repo_root: Path) -> bool:
    result = subprocess.run(
        ["git", "diff", "--quiet"],
        cwd=repo_root,
    )
    return result.returncode == 0


def git_untracked_runtime_files(repo_root: Path) -> list[str]:
    output = subprocess.check_output(
        [
            "git",
            "ls-files",
            "--others",
            "--exclude-standard",
            "-z",
            "--",
            "game/",
            "scripts/",
            "just/",
            "justfile",
            "check-radius.json",
        ],
        cwd=repo_root,
    )
    return sorted(os.fsdecode(item) for item in output.split(b"\0") if item)


def current_godot_version(repo_root: Path) -> str:
    godot_bin = os.environ.get("GODOT_BIN", "godot")
    return subprocess.check_output(
        [godot_bin, "--version"],
        cwd=repo_root,
        text=True,
    ).strip()


def capture_candidate_state(repo_root: Path) -> dict:
    return {
        "head_sha": git_output(repo_root, "rev-parse", "HEAD"),
        "tree_sha": git_output(repo_root, "write-tree"),
        "worktree_clean_against_index": git_worktree_clean_against_index(repo_root),
        "untracked_runtime_files": git_untracked_runtime_files(repo_root),
    }


def make_run_id() -> str:
    stamp = datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S")
    return f"{stamp}-{os.getpid()}-{secrets.token_hex(3)}"


def find_reserved_passthrough_flag(extra_args: list[str]) -> str | None:
    for arg in extra_args:
        flag = arg.split("=", 1)[0]
        if flag in RESERVED_PASSTHROUGH_FLAGS:
            return arg
    return None


def terminate_process_group(proc: subprocess.Popen) -> None:
    try:
        os.killpg(proc.pid, signal.SIGTERM)
    except ProcessLookupError:
        return
    try:
        proc.wait(timeout=5)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        proc.wait()


def validate_evidence_bundle(
    evidence_dir: Path,
    repo_root: Path,
    *,
    expected_head: str | None = None,
    expected_tree: str | None = None,
) -> tuple[list[str], dict | None]:
    """严格校验证据目录、原始 godot_run.json、日志、PNG 与候选版本绑定。"""
    failures: list[str] = []

    if not evidence_dir.is_dir():
        return [f"证据目录不存在：{evidence_dir}"], None

    evidence_path = evidence_dir / "evidence.json"
    if not evidence_path.is_file():
        return [f"缺少证据清单：{evidence_path}"], None

    try:
        evidence = read_json_dict(evidence_path, "evidence.json")
    except ValueError as error:
        return [str(error)], None

    if evidence.get("schema_version") != 1:
        failures.append("evidence.json schema_version 无效")
        return failures, None

    run_id = evidence.get("run_id")
    if not isinstance(run_id, str) or not run_id:
        failures.append("缺少有效的 run_id")

    scene = evidence.get("scene")
    if not isinstance(scene, str) or not scene:
        failures.append("缺少有效的 scene")

    scene_path = evidence.get("scene_path")
    if isinstance(scene, str) and scene:
        expected_scene_path = f"res://playtests/{scene}_playtest.tscn"
        if scene_path != expected_scene_path:
            failures.append(f"scene_path 无效（预期 {expected_scene_path}，实际 {scene_path}）")
    elif not isinstance(scene_path, str) or not scene_path:
        failures.append("缺少有效的 scene_path")

    mode = evidence.get("mode")
    if mode not in ("auto", "interactive"):
        failures.append(f"mode 无效（应为 auto 或 interactive，实际 {mode}）")

    seed = evidence.get("seed")
    if not is_strict_int(seed):
        failures.append(f"seed 缺失或类型无效：{seed!r}")

    viewport = evidence.get("viewport")
    valid_viewport = (
        isinstance(viewport, list)
        and len(viewport) == 2
        and is_strict_int(viewport[0])
        and is_strict_int(viewport[1])
        and viewport[0] > 0
        and viewport[1] > 0
    )
    if not valid_viewport:
        failures.append(f"viewport 缺失或无效：{viewport!r}")

    extra_args = evidence.get("extra_args")
    if not isinstance(extra_args, list) or not all(isinstance(item, str) for item in extra_args):
        failures.append("extra_args 缺失或格式无效")
    else:
        bad_flag = find_reserved_passthrough_flag(extra_args)
        if bad_flag is not None:
            failures.append(f"extra_args 包含禁止覆盖的保留参数：{bad_flag}")

    if evidence.get("status") != "passed" or not is_strict_int(evidence.get("exit_code")) or evidence.get("exit_code") != 0:
        failures.append(
            f"运行未通过（status={evidence.get('status')}, exit_code={evidence.get('exit_code')}）"
        )

    if evidence.get("timed_out") is not False:
        failures.append("运行已超时或 timed_out 状态无效")

    expected_godot = current_godot_version(repo_root)
    actual_godot = evidence.get("godot_version", "")
    if actual_godot != expected_godot:
        failures.append(f"Godot 版本不匹配（证据：{actual_godot}，当前：{expected_godot}）")

    engine_version_string = evidence.get("engine_version_string")
    if not isinstance(engine_version_string, str) or not engine_version_string:
        failures.append("缺少有效的 engine_version_string")

    human_review = evidence.get("human_review")
    review_path = evidence_dir / "human_review.json"
    if not isinstance(human_review, dict):
        failures.append("缺少人审状态记录 human_review")
    else:
        if human_review.get("status") != "pending":
            failures.append(f"human_review.status 必须固定为 pending（实际：{human_review.get('status')}）")
        if human_review.get("required") is not True:
            failures.append("human_review.required 必须为 true")
        if human_review.get("file") != "human_review.json":
            failures.append("human_review.file 必须指向 human_review.json")
    if not review_path.is_file():
        failures.append("缺少独立人审文件 human_review.json")
    else:
        try:
            review_data = read_json_dict(review_path, "human_review.json")
            if review_data.get("status") != "pending":
                failures.append("human_review.json 状态必须为 pending")
        except ValueError as error:
            failures.append(str(error))

    candidate = evidence.get("candidate")
    if not isinstance(candidate, dict):
        failures.append("缺少候选版本信息 candidate")
    else:
        if candidate.get("worktree_clean_against_index") is not True:
            failures.append("取证时工作区与暂存树不一致（存在未暂存改动）")
        if candidate.get("untracked_runtime_files") != []:
            failures.append(
                f"取证时存在未跟踪运行时代码：{candidate.get('untracked_runtime_files')}"
            )
        target_head = expected_head or git_output(repo_root, "rev-parse", "HEAD")
        target_tree = expected_tree or git_output(repo_root, "write-tree")
        if candidate.get("head_sha") != target_head:
            failures.append(
                f"候选 HEAD 不匹配（证据：{candidate.get('head_sha')}，当前：{target_head}）"
            )
        if candidate.get("tree_sha") != target_tree:
            failures.append(
                f"候选暂存树不匹配（证据：{candidate.get('tree_sha')}，当前：{target_tree}）"
            )
        if not git_worktree_clean_against_index(repo_root):
            failures.append("当前工作区存在未暂存改动，证据已过期")
        current_untracked = git_untracked_runtime_files(repo_root)
        if current_untracked:
            failures.append(f"当前工作区存在未跟踪运行时代码，证据已过期：{current_untracked}")

    inputs = evidence.get("inputs")
    valid_inputs = (
        isinstance(inputs, list)
        and bool(inputs)
        and all(
            isinstance(item, dict)
            and isinstance(item.get("action"), str)
            and bool(item.get("action").strip())
            for item in inputs
        )
    )
    if not valid_inputs:
        failures.append("缺少有效的操作输入记录 inputs（每项须含非空 action）")

    godot_run_path = evidence_dir / "godot_run.json"
    godot_run = None
    if not godot_run_path.is_file():
        failures.append("缺少原始运行时记录 godot_run.json")
    else:
        if evidence.get("godot_run_sha256") != sha256_file(godot_run_path):
            failures.append("godot_run.json 哈希不匹配（疑似篡改或不同运行混用）")
        try:
            godot_run = read_json_dict(godot_run_path, "godot_run.json")
        except ValueError as error:
            failures.append(str(error))

    if isinstance(godot_run, dict):
        if godot_run.get("run_id") != run_id:
            failures.append(f"godot_run.json run_id 不一致（{godot_run.get('run_id')} != {run_id}）")
        if godot_run.get("scene") != scene:
            failures.append(f"godot_run.json scene 不一致（{godot_run.get('scene')} != {scene}）")
        if not is_strict_int(godot_run.get("seed")) or godot_run.get("seed") != seed:
            failures.append(f"godot_run.json seed 与记录不一致（{godot_run.get('seed')} != {seed}）")
        if godot_run.get("mode") != mode:
            failures.append(f"godot_run.json mode 不一致（{godot_run.get('mode')} != {mode}）")
        if godot_run.get("viewport") != viewport:
            failures.append(f"godot_run.json viewport 不一致（{godot_run.get('viewport')} != {viewport}）")
        if godot_run.get("godot_version") != engine_version_string:
            failures.append(
                f"godot_run.json 引擎版本与清单不一致（{godot_run.get('godot_version')} != {engine_version_string}）"
            )
        if godot_run.get("inputs") != inputs:
            failures.append("godot_run.json inputs 与 evidence.json 不一致")
        if godot_run.get("status") != "passed":
            failures.append(f"godot_run.json status 非 passed（{godot_run.get('status')}）")

    log_info = evidence.get("log")
    if not isinstance(log_info, dict) or log_info.get("path") != "run.log":
        failures.append("缺少有效的运行日志记录 run.log")
    else:
        log_path = (evidence_dir / log_info["path"]).resolve()
        if not log_path.is_relative_to(evidence_dir) or not log_path.is_file():
            failures.append(f"运行日志文件不存在：{log_info['path']}")
        else:
            content = None
            try:
                content = log_path.read_text(encoding="utf-8")
            except UnicodeDecodeError as error:
                failures.append(f"运行日志 UTF-8 解码失败：{error}")
            if content is not None:
                if not content.strip():
                    failures.append(f"运行日志为空：{log_info['path']}")
                if sha256_file(log_path) != log_info.get("sha256"):
                    failures.append(f"运行日志哈希不匹配（疑似不同运行混用）：{log_info['path']}")
                if (
                    isinstance(run_id, str)
                    and run_id
                    and isinstance(scene, str)
                    and scene
                    and mode in ("auto", "interactive")
                    and is_strict_int(seed)
                    and isinstance(candidate, dict)
                    and isinstance(candidate.get("head_sha"), str)
                    and isinstance(candidate.get("tree_sha"), str)
                ):
                    expected_header = format_log_header(
                        run_id=run_id,
                        scene=scene,
                        mode=mode,
                        seed=seed,
                        head_sha=candidate["head_sha"],
                        tree_sha=candidate["tree_sha"],
                        godot_version=actual_godot,
                    ).rstrip("\n")
                    first_line = content.splitlines()[0] if content.splitlines() else ""
                    if first_line != expected_header:
                        failures.append("运行日志首行元信息与候选/运行记录不一致")
                runtime_lines = [
                    line for line in content.splitlines()
                    if line.strip() and not line.startswith("[playtest_lab]")
                ]
                if not runtime_lines:
                    failures.append(f"运行日志缺少当次进程实际输出（仅含包装器头行）：{log_info['path']}")

    screenshots = evidence.get("screenshots")
    if not isinstance(screenshots, list) or not screenshots:
        failures.append("缺少截图记录 screenshots")
    else:
        raw_hashes = godot_run.get("screenshot_hashes") if isinstance(godot_run, dict) else None
        if isinstance(godot_run, dict) and not isinstance(raw_hashes, dict):
            failures.append("godot_run.json 缺少 screenshot_hashes 映射")
        shot_names = []
        for shot in screenshots:
            if not isinstance(shot, dict) or not isinstance(shot.get("path"), str) or not shot.get("path"):
                failures.append("截图条目格式无效")
                continue
            shot_names.append(shot["path"])
            shot_path = (evidence_dir / shot["path"]).resolve()
            if not shot_path.is_relative_to(evidence_dir) or not shot_path.is_file():
                failures.append(f"截图文件缺失：{shot['path']}")
                continue
            actual_sha = sha256_file(shot_path)
            if actual_sha != shot.get("sha256"):
                failures.append(f"截图哈希不匹配（疑似篡改或混用）：{shot['path']}")
                continue
            if isinstance(raw_hashes, dict) and raw_hashes.get(shot["path"]) != shot.get("sha256"):
                failures.append(f"截图哈希与 godot_run.json 不一致（疑似跨运行混用）：{shot['path']}")
            try:
                width, height = inspect_png(shot_path)
                if width != shot.get("width") or height != shot.get("height"):
                    failures.append(
                        f"截图尺寸与清单不符：{shot['path']}（实际 {width}x{height}，记录 {shot.get('width')}x{shot.get('height')}）"
                    )
                if valid_viewport and [width, height] != viewport:
                    failures.append(
                        f"截图尺寸与视口不符：{shot['path']}（截图 {width}x{height}，视口 {viewport[0]}x{viewport[1]}）"
                    )
            except ValueError as error:
                failures.append(str(error))
        if isinstance(godot_run, dict) and godot_run.get("screenshots") != shot_names:
            failures.append("godot_run.json screenshots 列表与 evidence.json 不一致")

    return failures, evidence


def cmd_capture(args: argparse.Namespace, extra_args: list[str]) -> int:
    repo_root = Path.cwd()
    scene = args.scene
    scene_file = repo_root / "game" / "playtests" / f"{scene}_playtest.tscn"
    if not scene_file.is_file():
        print(f"找不到体验场景：playtests/{scene}_playtest.tscn", file=sys.stderr)
        return 1

    if extra_args and extra_args[0] == "--":
        extra_args = extra_args[1:]
    bad_flag = find_reserved_passthrough_flag(extra_args)
    if bad_flag is not None:
        print(f"错误：禁止通过透传参数覆盖保留参数：{bad_flag}", file=sys.stderr)
        return 2

    run_id = make_run_id()
    if args.out_dir:
        run_dir = Path(args.out_dir).resolve()
    else:
        run_dir = (repo_root / "game" / "reports" / "playtests" / scene / run_id).resolve()

    try:
        run_dir.mkdir(parents=True, exist_ok=False)
    except FileExistsError:
        print(f"错误：证据目录已存在，拒绝覆盖：{run_dir}", file=sys.stderr)
        return 1

    (run_dir / ".gdignore").write_text("", encoding="utf-8")

    candidate = capture_candidate_state(repo_root)
    godot_version = current_godot_version(repo_root)
    mode = "interactive" if args.interactive else "auto"

    godot_args = [
        "--capture-dir", str(run_dir),
        "--run-id", run_id,
        "--seed", str(args.seed),
    ]
    if not args.interactive:
        godot_args.append("--auto")
    godot_args.extend(extra_args)

    cmd = ["just", "lab", "playtest", scene, "--", *godot_args]
    log_path = run_dir / "run.log"

    header = format_log_header(
        run_id=run_id,
        scene=scene,
        mode=mode,
        seed=args.seed,
        head_sha=candidate["head_sha"],
        tree_sha=candidate["tree_sha"],
        godot_version=godot_version,
    )

    timed_out = False
    with log_path.open("w", encoding="utf-8") as log_file:
        log_file.write(header)
        log_file.flush()
        proc = subprocess.Popen(
            cmd,
            cwd=repo_root,
            stdout=log_file,
            stderr=subprocess.STDOUT,
            start_new_session=True,
        )
        prev_sigterm = signal.getsignal(signal.SIGTERM)

        def _handle_sigterm(signum, frame):
            raise SystemExit(128 + signum)

        signal.signal(signal.SIGTERM, _handle_sigterm)
        try:
            exit_code = proc.wait(timeout=args.timeout)
        except subprocess.TimeoutExpired:
            timed_out = True
            terminate_process_group(proc)
            log_file.write(f"\n[playtest_lab] ERROR: timeout after {args.timeout}s\n")
            exit_code = 124
        except KeyboardInterrupt:
            terminate_process_group(proc)
            log_file.write("\n[playtest_lab] ERROR: interrupted by SIGINT\n")
            log_file.flush()
            signal.signal(signal.SIGINT, signal.SIG_DFL)
            os.kill(os.getpid(), signal.SIGINT)
            raise
        finally:
            signal.signal(signal.SIGTERM, prev_sigterm)
            if proc.poll() is None:
                terminate_process_group(proc)

    godot_manifest_path = run_dir / "godot_run.json"
    godot_manifest: dict = {}
    manifest_errors = []
    godot_run_sha256 = None
    if godot_manifest_path.is_file():
        godot_run_sha256 = sha256_file(godot_manifest_path)
        try:
            godot_manifest = read_json_dict(godot_manifest_path, "godot_run.json")
        except ValueError as error:
            manifest_errors.append(str(error))
    else:
        manifest_errors.append("缺少 godot_run.json")

    screenshots = []
    raw_shots = godot_manifest.get("screenshots", [])
    if isinstance(raw_shots, list):
        for rel_name in raw_shots:
            if not isinstance(rel_name, str) or not rel_name:
                manifest_errors.append("godot_run.json 中的截图路径无效")
                continue
            shot_path = (run_dir / rel_name).resolve()
            if not shot_path.is_relative_to(run_dir) or not shot_path.is_file():
                manifest_errors.append(f"截图缺失：{rel_name}")
                continue
            try:
                width, height = inspect_png(shot_path)
                screenshots.append({
                    "path": rel_name,
                    "sha256": sha256_file(shot_path),
                    "width": width,
                    "height": height,
                    "bytes": shot_path.stat().st_size,
                })
            except ValueError as error:
                manifest_errors.append(str(error))

    status = "passed"
    if timed_out or exit_code != 0 or godot_manifest.get("status") != "passed" or manifest_errors or not screenshots:
        status = "failed"

    human_review_path = run_dir / "human_review.json"
    human_review_payload = {
        "status": "pending",
        "required": True,
        "reviewer": None,
        "notes": "",
        "note": "自动取证通过不等于人工体验通过，须由验收人在同版本实机试玩后确认。",
    }
    human_review_path.write_text(
        json.dumps(human_review_payload, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    evidence = {
        "schema_version": 1,
        "run_id": run_id,
        "scene": scene,
        "scene_path": f"res://playtests/{scene}_playtest.tscn",
        "mode": mode,
        "seed": args.seed,
        "viewport": godot_manifest.get("viewport"),
        "extra_args": extra_args,
        "godot_version": godot_version,
        "engine_version_string": godot_manifest.get("godot_version", ""),
        "godot_run_sha256": godot_run_sha256,
        "candidate": candidate,
        "inputs": godot_manifest.get("inputs", []),
        "exit_code": exit_code,
        "timed_out": timed_out,
        "status": status,
        "errors": manifest_errors,
        "log": {
            "path": "run.log",
            "sha256": sha256_file(log_path),
            "bytes": log_path.stat().st_size,
            "run_id": run_id,
        },
        "screenshots": screenshots,
        "human_review": {
            "status": "pending",
            "required": True,
            "file": "human_review.json",
            "note": "自动取证通过不等于人工体验通过，须由验收人在同版本实机试玩后确认。",
        },
    }

    evidence_path = run_dir / "evidence.json"
    evidence_path.write_text(json.dumps(evidence, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    failures, _ = validate_evidence_bundle(run_dir, repo_root)
    if failures and status == "passed":
        status = "failed"
        evidence["status"] = "failed"
        evidence["errors"] = [*manifest_errors, *failures]
        evidence_path.write_text(json.dumps(evidence, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    print(f"证据目录：{run_dir}")
    print(f"运行标识：{run_id} | 状态：{status} | 退出码：{exit_code}")
    if status != "passed" or failures:
        for err in [*manifest_errors, *failures]:
            print(f"取证校验未通过：{err}", file=sys.stderr)
        return exit_code if exit_code != 0 else 1
    return 0


def cmd_verify(args: argparse.Namespace) -> int:
    repo_root = Path.cwd()
    evidence_dir = Path(args.evidence_dir).resolve()
    failures, evidence = validate_evidence_bundle(
        evidence_dir,
        repo_root,
        expected_head=args.expected_head,
        expected_tree=args.expected_tree,
    )

    if failures:
        print(f"验证失败（{evidence_dir}）：", file=sys.stderr)
        for reason in failures:
            print(f"- {reason}", file=sys.stderr)
        return 1

    assert evidence is not None
    print(f"验证通过：{evidence_dir}")
    print(
        f"run_id={evidence['run_id']} | scene={evidence['scene']} | "
        f"tree={evidence['candidate']['tree_sha']} | screenshots={len(evidence['screenshots'])} | "
        f"human_review={evidence['human_review']['status']}"
    )
    print("提示：自动取证通过不等于人工体验通过，须由验收人在同版本实机试玩后确认。")
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="just lab", description="Playtest 取证与验证。")
    subparsers = parser.add_subparsers(dest="command", required=True)

    cap = subparsers.add_parser("capture", help="启动 Playtest 场景并采集隔离证据。")
    cap.add_argument("scene", help="game/playtests/ 下的场景名，省略 _playtest.tscn。")
    cap.add_argument("--seed", type=int, default=1, help="确定性随机种子，默认 1。")
    cap.add_argument("--timeout", type=int, default=30, help="进程超时秒数，默认 30。")
    cap.add_argument("--out-dir", help="指定新建的证据输出目录（不可复用已有目录），默认写入 game/reports/playtests/。")
    cap.add_argument("--interactive", action="store_true", help="以人工交互模式启动，等待关闭窗口后收尾。")

    ver = subparsers.add_parser("verify", help="校验 Playtest 证据目录的完整性与版本绑定。")
    ver.add_argument("evidence_dir", help="待校验的证据目录路径。")
    ver.add_argument("--expected-head", help="显式指定预期的 HEAD 提交 SHA。")
    ver.add_argument("--expected-tree", help="显式指定预期的暂存树 SHA（git write-tree）。")

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    known, extra = parser.parse_known_args(argv)
    if known.command == "capture":
        return cmd_capture(known, extra)
    if known.command == "verify":
        if extra:
            parser.error(f"未识别的参数：{' '.join(extra)}")
        return cmd_verify(known)
    return 2


if __name__ == "__main__":
    sys.exit(main())
