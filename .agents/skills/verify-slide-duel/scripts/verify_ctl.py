#!/usr/bin/env python3
"""为重力对决的统一 Web 预览、同源调参草稿接口与自动取证保存隔离状态和证据。"""

from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time
from typing import Any
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen


ROOT = Path(__file__).resolve().parents[4]
ARTIFACT_ROOT = Path("/tmp/slide-duel-verify-artifacts")
RUN_ROOT = Path("/tmp")
DEFAULT_PORT = 18088
HTTP_TIMEOUT = 5.0
PROCESS_TIMEOUT = 600.0


def validate_run_id(run_id: str) -> str:
    cleaned = run_id.strip()
    if not cleaned or any(ch in cleaned for ch in ("/", "\\", "..")) or cleaned.startswith("-"):
        raise ValueError(f"无效的 run_id：{run_id!r}")
    return cleaned


def run_dir(run_id: str) -> Path:
    return RUN_ROOT / f"slide-duel-verify-{validate_run_id(run_id)}"


def artifact_dir(run_id: str) -> Path:
    path = ARTIFACT_ROOT / validate_run_id(run_id)
    path.mkdir(parents=True, exist_ok=True)
    return path


def state_path(run_id: str) -> Path:
    return run_dir(run_id) / "state.json"


def current_sha() -> str:
    result = subprocess.run(
        ["git", "rev-parse", "HEAD"],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=True,
        timeout=20.0,
    )
    return result.stdout.strip()


def snapshot_dirty_imports() -> set[str]:
    result = subprocess.run(
        ["git", "status", "--porcelain", "-z", "--", ":(top,glob)**/*.import"],
        cwd=ROOT,
        capture_output=True,
        text=False,
        check=False,
        timeout=20.0,
    )
    dirty: set[str] = set()
    for entry in result.stdout.split(b"\0"):
        if len(entry) > 3:
            dirty.add(os.fsdecode(entry[3:]))
    return dirty


def restore_new_import_jitter(pre_dirty: set[str]) -> None:
    newly_dirty = sorted(snapshot_dirty_imports() - pre_dirty)
    if not newly_dirty:
        return
    subprocess.run(
        ["git", "checkout", "--", *newly_dirty],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=False,
        timeout=20.0,
    )


def save_json(path: Path, payload: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def load_state(run_id: str) -> dict[str, Any]:
    path = state_path(run_id)
    if not path.is_file():
        return {}
    return json.loads(path.read_text(encoding="utf-8"))


def request_json(
    url: str,
    *,
    method: str = "GET",
    body: Any = None,
    origin: str | None = None,
) -> tuple[int, Any]:
    data = None if body is None else json.dumps(body, ensure_ascii=False).encode("utf-8")
    headers = {"Accept": "application/json"}
    if data is not None:
        headers["Content-Type"] = "application/json"
    if origin is not None:
        headers["Origin"] = origin
    request = Request(url, data=data, headers=headers, method=method)
    try:
        with urlopen(request, timeout=HTTP_TIMEOUT) as response:
            raw = response.read().decode("utf-8")
            return response.status, json.loads(raw) if raw else {}
    except HTTPError as error:
        raw = error.read().decode("utf-8")
        try:
            payload: Any = json.loads(raw) if raw else {}
        except json.JSONDecodeError:
            payload = raw
        return error.code, payload
    except URLError as error:
        return 0, {"error": str(error.reason)}


def godot_processes() -> list[dict[str, str]]:
    result = subprocess.run(
        ["ps", "-axo", "pid=,comm="],
        capture_output=True,
        text=True,
        check=True,
        timeout=20.0,
    )
    found: list[dict[str, str]] = []
    for line in result.stdout.splitlines():
        value = line.strip()
        if not value:
            continue
        pid, _, comm = value.partition(" ")
        exe_name = Path(comm.strip()).name.lower()
        if exe_name == "godot" or exe_name.startswith("godot.") or exe_name.startswith("godot_"):
            found.append({"pid": pid.strip(), "executable": comm.strip()})
    return found


def require_no_godot() -> None:
    found = godot_processes()
    if found:
        raise RuntimeError(
            "检测到并发 Godot 进程，为保护 macOS 共享 godot.log 已停止本轮验证："
            + json.dumps(found, ensure_ascii=False)
        )


def run_command(
    args: list[str],
    *,
    env: dict[str, str] | None = None,
    timeout: float = PROCESS_TIMEOUT,
) -> dict[str, Any]:
    result = subprocess.run(
        args,
        cwd=ROOT,
        env=env,
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )
    return {
        "command": args,
        "stdout": result.stdout,
        "stderr": result.stderr,
        "exit_code": result.returncode,
    }


def service_env(run_id: str) -> dict[str, str]:
    env = dict(os.environ)
    env["SLIDE_DUEL_WEB_PREVIEW_ROOT"] = str(run_dir(run_id))
    return env


def prepare_isolated_root(run_id: str) -> Path:
    isolated = run_dir(run_id)
    game_dir = isolated / "game"
    (game_dir / "reports" / "physics_tuning").mkdir(parents=True, exist_ok=True)
    for subdir in ("web", "entities"):
        link_path = game_dir / subdir
        target_path = (ROOT / "game" / subdir).resolve()
        if link_path.is_symlink() or link_path.is_file():
            link_path.unlink()
        elif link_path.is_dir():
            shutil.rmtree(link_path)
        link_path.symlink_to(target_path)
    return isolated


def health(port: int) -> tuple[int, dict[str, Any]]:
    status, payload = request_json(f"http://127.0.0.1:{port}/healthz")
    return status, payload if isinstance(payload, dict) else {"raw": payload}


def wait_health(port: int, expected_sha: str, *, deadline_sec: float = 10.0) -> dict[str, Any]:
    deadline = time.monotonic() + deadline_sec
    last_payload: dict[str, Any] = {}
    while time.monotonic() < deadline:
        status, payload = health(port)
        last_payload = payload
        if status == 200 and payload.get("status") == "ok":
            meta_sha = payload.get("meta", {}).get("git_sha")
            if meta_sha == expected_sha:
                return payload
        time.sleep(0.1)
    raise RuntimeError(
        f"隔离预览服务未在 {port} 端口就绪或 git_sha 不匹配：{json.dumps(last_payload, ensure_ascii=False)}"
    )


def launch(args: argparse.Namespace) -> int:
    run_id = validate_run_id(args.run_id)
    require_no_godot()
    sha = current_sha()
    web_index = ROOT / "game/web/index.html"
    meta_path = ROOT / "game/web/meta.json"
    needs_build = not web_index.is_file()
    if meta_path.is_file():
        try:
            needs_build = needs_build or json.loads(meta_path.read_text(encoding="utf-8")).get("git_sha") != sha
        except json.JSONDecodeError:
            needs_build = True
    else:
        needs_build = True
    if needs_build:
        if not args.build_if_needed:
            raise RuntimeError("game/web/ 未构建或 git_sha 已过期，请传入 --build-if-needed 先串行导出 Web 包")
        pre_dirty = snapshot_dirty_imports()
        try:
            build_res = run_command(["just", "preview", "build"], timeout=300.0)
        finally:
            restore_new_import_jitter(pre_dirty)
        save_json(artifact_dir(run_id) / "build.json", build_res)
        if build_res["exit_code"] != 0:
            raise RuntimeError("Web 构建失败：" + (build_res["stderr"] or build_res["stdout"]))
    isolated = prepare_isolated_root(run_id)
    state = {
        "run_id": run_id,
        "port": args.port,
        "git_sha": sha,
        "isolated_root": str(isolated),
        "draft_written": False,
    }
    save_json(state_path(run_id), state)
    serve_res = run_command(
        [
            "python3",
            "-B",
            "scripts/web_preview.py",
            "serve",
            "--daemon",
            "--host",
            "127.0.0.1",
            "--port",
            str(args.port),
        ],
        env=service_env(run_id),
        timeout=60.0,
    )
    save_json(artifact_dir(run_id) / "serve.json", serve_res)
    if serve_res["exit_code"] != 0:
        raise RuntimeError("隔离 Web 预览服务启动失败：" + (serve_res["stderr"] or serve_res["stdout"]))
    ready = wait_health(args.port, sha)
    payload = {
        "run_id": run_id,
        "port": args.port,
        "git_sha": sha,
        "isolated_root": str(isolated),
        "ready": ready,
    }
    save_json(artifact_dir(run_id) / "launch.json", payload)
    print(json.dumps(payload, ensure_ascii=False, indent=2))
    return 0


def doctor(args: argparse.Namespace) -> int:
    run_id = validate_run_id(args.run_id)
    state = load_state(run_id)
    expected_sha = current_sha()
    status, payload = health(args.port)
    draft_status, draft_payload = request_json(f"http://127.0.0.1:{args.port}/api/tuning-draft")
    processes = godot_processes()
    healthy = (
        status == 200
        and draft_status == 200
        and payload.get("status") == "ok"
        and payload.get("meta", {}).get("git_sha") == expected_sha
        and state.get("port", args.port) == args.port
        and not processes
    )
    result = {
        "run_id": run_id,
        "port": args.port,
        "service": {"http_status": status, "health": payload},
        "current_sha": expected_sha,
        "godot_processes": processes,
        "tuning_draft": {"http_status": draft_status, "body": draft_payload},
        "healthy": healthy,
    }
    save_json(artifact_dir(run_id) / "doctor.json", result)
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0 if healthy else 1


def draft(args: argparse.Namespace) -> int:
    run_id = validate_run_id(args.run_id)
    state = load_state(run_id)
    if not state or state.get("port") != args.port:
        raise RuntimeError("未找到本轮隔离服务状态文件，请先通过 verify_ctl.py launch 启动隔离端口")
    base = f"http://127.0.0.1:{args.port}"
    same_origin = base
    if args.action == "get":
        responses: dict[str, Any] = {
            "catalog": request_json(base + "/api/tuning-catalog"),
            "baseline": request_json(base + "/api/tuning-baseline"),
            "draft": request_json(base + "/api/tuning-draft"),
        }
        ok = all(item[0] == 200 for item in responses.values())
    elif args.action == "set-sample":
        cat_status, catalog_resp = request_json(base + "/api/tuning-catalog")
        if cat_status != 200 or not isinstance(catalog_resp, dict):
            raise RuntimeError("读取 /api/tuning-catalog 失败")
        sample = json.loads(json.dumps(catalog_resp.get("catalog", {}), ensure_ascii=False))
        materials = sample.get("materials", {})
        if materials:
            first_mat = next(iter(materials.values()))
            if isinstance(first_mat, dict) and isinstance(first_mat.get("friction"), (int, float)):
                first_mat["friction"] = round(min(float(first_mat["friction"]) + 0.02, 1.5), 4)
        post_res = request_json(
            base + "/api/tuning-draft",
            method="POST",
            body={"source": "verify_ctl", "note": f"verify-slide-duel-{run_id}", "catalog": sample},
            origin=same_origin,
        )
        get_res = request_json(base + "/api/tuning-draft")
        state["draft_written"] = post_res[0] == 200
        save_json(state_path(run_id), state)
        responses = {"post_same_origin": post_res, "draft_after_post": get_res}
        ok = post_res[0] == 200 and get_res[0] == 200 and bool(get_res[1].get("exists"))
    elif args.action == "clear":
        del_res = request_json(base + "/api/tuning-draft", method="DELETE", origin=same_origin)
        get_res = request_json(base + "/api/tuning-draft")
        state["draft_written"] = False
        save_json(state_path(run_id), state)
        responses = {"delete_same_origin": del_res, "draft_after_clear": get_res}
        ok = del_res[0] == 200 and get_res[0] == 200 and not bool(get_res[1].get("exists"))
    else:
        bad_post = request_json(
            base + "/api/tuning-draft",
            method="POST",
            body={"note": "blocked", "catalog": {}},
            origin="http://evil.example",
        )
        bad_delete = request_json(
            base + "/api/tuning-draft",
            method="DELETE",
            origin="http://evil.example",
        )
        responses = {"cross_origin_post": bad_post, "cross_origin_delete": bad_delete}
        ok = bad_post[0] == 403 and bad_delete[0] == 403
    save_json(artifact_dir(run_id) / f"draft-{args.action}.json", responses)
    print(json.dumps(responses, ensure_ascii=False, indent=2))
    return 0 if ok else 1


def latest_manifest(since_ts: float) -> Path:
    reports = ROOT / "game/reports/duel_acceptance"
    manifests = [
        path
        for path in reports.rglob("manifest.json")
        if path.is_file() and path.stat().st_mtime >= since_ts - 1.0
    ]
    manifests.sort(key=lambda path: path.stat().st_mtime)
    if not manifests:
        raise RuntimeError("正式对局无头运行未生成新的 manifest.json")
    return manifests[-1]


def headless(args: argparse.Namespace) -> int:
    run_id = validate_run_id(args.run_id)
    require_no_godot()
    pre_dirty = snapshot_dirty_imports()
    try:
        if args.kind == "duel-replay":
            started = time.time()
            duel = run_command(
                [
                    "just",
                    "play",
                    "--headless",
                    "--fixed-fps",
                    "60",
                    "res://playtests/duel_playtest.tscn",
                    "--",
                    "--seed",
                    "17",
                    "--matches",
                ],
                timeout=300.0,
            )
            results = [duel]
            manifest_str = ""
            if duel["exit_code"] == 0:
                manifest = latest_manifest(started)
                manifest_str = str(manifest)
                replay_root = artifact_dir(run_id) / "replay"
                first = run_command(
                    ["just", "check", "replay", manifest_str, "--out", str(replay_root / "headless")],
                    timeout=180.0,
                )
                official = run_command(
                    [
                        "just",
                        "check",
                        "replay",
                        manifest_str,
                        "--official",
                        "--out",
                        str(replay_root / "official"),
                        "--compare",
                        str(replay_root / "headless"),
                    ],
                    timeout=180.0,
                )
                results.extend([first, official])
            payload: dict[str, Any] = {
                "kind": args.kind,
                "manifest": manifest_str,
                "results": results,
                "summary": {"exit_codes": [item["exit_code"] for item in results]},
            }
        else:
            cmd = ["env", "-u", "PYTHONPATH", "just", "check", "calibration"]
            if args.items:
                cmd.extend(["--items", args.items])
            res = run_command(cmd, timeout=300.0)
            results = [res]
            payload = {
                "kind": args.kind,
                "items": args.items or "all",
                "results": results,
                "summary": {"exit_codes": [res["exit_code"]]},
            }
    finally:
        restore_new_import_jitter(pre_dirty)
    save_json(artifact_dir(run_id) / f"headless-{args.kind}.json", payload)
    print(json.dumps(payload, ensure_ascii=False, indent=2))
    return 0 if all(item["exit_code"] == 0 for item in results) else 1


def capture(args: argparse.Namespace) -> int:
    run_id = validate_run_id(args.run_id)
    require_no_godot()
    out_dir = artifact_dir(run_id) / f"capture-{args.scene}"
    if out_dir.exists():
        shutil.rmtree(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    scene_map = {
        "smoke": ("res://playtests/smoke_playtest.tscn", []),
        "items": ("res://playtests/items_playtest.tscn", []),
        "items-tall": ("res://playtests/items_playtest.tscn", ["--tall"]),
    }
    scene_res, extra_flags = scene_map[args.scene]
    cmd = [
        "just",
        "play",
        scene_res,
        "--",
        "--auto",
        "--capture-dir",
        str(out_dir),
        "--run-id",
        run_id,
        *extra_flags,
    ]
    pre_dirty = snapshot_dirty_imports()
    try:
        res = run_command(cmd, timeout=180.0)
    finally:
        restore_new_import_jitter(pre_dirty)
    run_json_path = out_dir / "godot_run.json"
    run_meta = json.loads(run_json_path.read_text(encoding="utf-8")) if run_json_path.is_file() else {}
    ok = res["exit_code"] == 0 and run_meta.get("status") == "passed" and bool(run_meta.get("screenshots"))
    payload = {
        "scene": args.scene,
        "capture_dir": str(out_dir),
        "result": res,
        "godot_run": run_meta,
        "passed": ok,
    }
    save_json(artifact_dir(run_id) / f"capture-{args.scene}.json", payload)
    print(json.dumps(payload, ensure_ascii=False, indent=2))
    return 0 if ok else 1


def remove_isolated_root(directory: Path) -> None:
    if not directory.exists() and not directory.is_symlink():
        return
    if directory.is_symlink() or directory.is_file():
        directory.unlink()
        return
    for child in directory.iterdir():
        if child.is_symlink() or child.is_file():
            child.unlink()
        elif child.is_dir():
            remove_isolated_root(child)
    directory.rmdir()


def cleanup(args: argparse.Namespace) -> int:
    run_id = validate_run_id(args.run_id)
    state = load_state(run_id)
    port = int(state.get("port", args.port))
    if state.get("draft_written"):
        request_json(
            f"http://127.0.0.1:{port}/api/tuning-draft",
            method="DELETE",
            origin=f"http://127.0.0.1:{port}",
        )
    stop_res = run_command(
        ["python3", "-B", "scripts/web_preview.py", "stop"],
        env=service_env(run_id),
        timeout=30.0,
    )
    save_json(artifact_dir(run_id) / "cleanup.json", stop_res)
    remove_isolated_root(run_dir(run_id))
    evidence = sorted(path.name for path in artifact_dir(run_id).iterdir())
    payload = {
        "run_id": run_id,
        "stop": stop_res,
        "isolated_root_removed": not run_dir(run_id).exists(),
        "artifact_dir": str(artifact_dir(run_id)),
        "evidence_files": evidence,
        "evidence_intact": bool(evidence),
    }
    print(json.dumps(payload, ensure_ascii=False, indent=2))
    return 0 if stop_res["exit_code"] == 0 and payload["isolated_root_removed"] and payload["evidence_intact"] else 1


def parser() -> argparse.ArgumentParser:
    root = argparse.ArgumentParser(description="隔离驱动重力对决的统一 Web 预览、调参接口与自动取证。")
    sub = root.add_subparsers(dest="command", required=True)
    for name, function in (("launch", launch), ("doctor", doctor), ("cleanup", cleanup)):
        item = sub.add_parser(name)
        item.add_argument("--run-id", required=True)
        item.add_argument("--port", type=int, default=DEFAULT_PORT)
        if name == "launch":
            item.add_argument("--build-if-needed", action="store_true")
        item.set_defaults(function=function)

    draft_parser = sub.add_parser("draft")
    draft_parser.add_argument("--run-id", required=True)
    draft_parser.add_argument("--port", type=int, default=DEFAULT_PORT)
    draft_parser.add_argument("action", choices=("get", "set-sample", "clear", "check-origin-guard"))
    draft_parser.set_defaults(function=draft)

    headless_parser = sub.add_parser("headless")
    headless_parser.add_argument("--run-id", required=True)
    headless_parser.add_argument("kind", choices=("duel-replay", "calibration"))
    headless_parser.add_argument("--items", default="", help="仅 calibration 可选指定逗号分隔物品 ID")
    headless_parser.set_defaults(function=headless)

    capture_parser = sub.add_parser("capture")
    capture_parser.add_argument("--run-id", required=True)
    capture_parser.add_argument("scene", choices=("smoke", "items", "items-tall"))
    capture_parser.set_defaults(function=capture)
    return root


def main() -> int:
    args = parser().parse_args()
    try:
        return int(args.function(args))
    except (OSError, RuntimeError, ValueError, json.JSONDecodeError) as error:
        print(json.dumps({"error": str(error)}, ensure_ascii=False), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
