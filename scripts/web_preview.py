#!/usr/bin/env python3
"""导出 Godot Web 包，并在本机与局域网提供可复用的预览服务。"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
from datetime import datetime, timezone
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from urllib.error import URLError
from urllib.parse import urlparse
from urllib.request import urlopen


HOST = "0.0.0.0"
PORT = 8088
PRESET = "Web"
STATE_ROOT = Path("/tmp/slide-duel-web-preview")
ROOT_ENV = "SLIDE_DUEL_WEB_PREVIEW_ROOT"
CASE_QUERIES = (
    "?case=duel_main",
    "?case=physics_lab",
    "?case=physics_lab&preset=nunchaku",
    "?case=items",
)
TUNING_REPORT_REL = Path("game/reports/physics_tuning")
CATALOG_REL = Path("game/entities/items/physics_catalog.json")
MAX_DRAFT_BYTES = 2 * 1024 * 1024
LOOPBACK_HOSTS = {"127.0.0.1", "::1", "::ffff:127.0.0.1"}
LOOPBACK_ORIGINS = {"127.0.0.1", "localhost", "::1"}
_DRAFT_LOCK = threading.Lock()
MIME = {
    ".wasm": "application/wasm",
    ".js": "application/javascript; charset=utf-8",
    ".pck": "application/octet-stream",
    ".html": "text/html; charset=utf-8",
    ".json": "application/json; charset=utf-8",
    ".png": "image/png",
    ".webp": "image/webp",
    ".svg": "image/svg+xml",
    ".ico": "image/x-icon",
}
CACHE_CONTROL = "no-store, no-cache, must-revalidate"
VERSION_TOKEN = re.compile(r"\d+\.\d+(?:\.\d+)?(?:\.[A-Za-z0-9]+)*")


class PreviewError(Exception):
    def __init__(self, message: str, code: int = 1):
        super().__init__(message)
        self.code = code


def repo_root() -> Path:
    override = os.environ.get(ROOT_ENV)
    if override:
        return Path(override).resolve()
    return Path(__file__).resolve().parents[1]


def godot_bin() -> str:
    return os.environ.get("GODOT_BIN", "godot")


def version_token(version_text: str) -> str:
    match = VERSION_TOKEN.search(version_text)
    if not match:
        raise PreviewError(f"无法解析 Godot 版本：{version_text.strip() or '空输出'}")
    return match.group(0)


def require_godot_48(version_text: str) -> str:
    token = version_token(version_text)
    major_text, minor_text, *_rest = token.split(".")
    if (int(major_text), int(minor_text)) < (4, 8):
        raise PreviewError(f"需要 Godot 4.8 或更高版本，当前为 {token}。")
    return token


def template_version_dir(token: str) -> str:
    kept = []
    for part in token.split("."):
        if part in {"official", "custom", "mono"} or re.fullmatch(r"[0-9a-f]{6,}", part):
            break
        kept.append(part)
        if part == "stable" or part.startswith(("beta", "rc", "dev", "alpha")):
            break
    return ".".join(kept)


def template_roots(home: Path | None = None, env: dict | None = None) -> list[Path]:
    home = Path.home() if home is None else home
    env = os.environ if env is None else env
    roots = []
    override = env.get("GODOT_EXPORT_TEMPLATES_DIR")
    if override:
        roots.append(Path(override).expanduser())
    roots.append(home / "Library/Application Support/Godot/export_templates")
    roots.append(home / ".local/share/godot/export_templates")
    return roots


def template_name(debug: bool) -> str:
    return "web_nothreads_debug.zip" if debug else "web_nothreads_release.zip"


def find_template(version_dir: str, *, debug: bool, home: Path | None = None, env: dict | None = None) -> Path | None:
    name = template_name(debug)
    for root in template_roots(home, env):
        for candidate in (root / name, root / version_dir / name):
            if candidate.is_file() and candidate.stat().st_size > 0:
                return candidate
    return None


def missing_template_message(version_dir: str, *, debug: bool) -> str:
    name = template_name(debug)
    return (
        f"未找到 Godot {version_dir} 的 Web 导出模板 {name}。\n"
        "请在 Godot 编辑器选择「编辑器 → 管理导出模板」安装同版本模板，"
        "或从 https://github.com/godotengine/godot-builds/releases 下载 Export Templates 并解压到：\n"
        f"  macOS：~/Library/Application Support/Godot/export_templates/{version_dir}/\n"
        f"  Linux：~/.local/share/godot/export_templates/{version_dir}/\n"
        "也可把 GODOT_EXPORT_TEMPLATES_DIR 指到含该 zip 的目录。\n"
        "无界面检查和单测不需要导出模板。"
    )


def read_godot_version() -> str:
    try:
        result = subprocess.run(
            [godot_bin(), "--version"],
            check=False,
            capture_output=True,
            text=True,
            timeout=30,
        )
    except OSError as error:
        raise PreviewError(f"无法运行 Godot：{godot_bin()}（{error}）") from error
    text = "\n".join(part for part in (result.stdout, result.stderr) if part).strip()
    if result.returncode != 0:
        raise PreviewError(f"无法读取 Godot 版本：{godot_bin()}\n{text}")
    return text


def report_toolchain(version_text: str, *, home: Path | None = None, env: dict | None = None) -> int:
    try:
        token = require_godot_48(version_text)
    except PreviewError as error:
        print(error, file=sys.stderr)
        return 1
    print(f"Godot 版本：{token}")
    version_dir = template_version_dir(token)
    release = find_template(version_dir, debug=False, home=home, env=env)
    debug = find_template(version_dir, debug=True, home=home, env=env)
    if release:
        print(f"Web 导出模板：已安装 {release}")
    elif debug:
        print(f"Web 导出模板：仅找到调试模板 {debug}", file=sys.stderr)
        print(missing_template_message(version_dir, debug=False), file=sys.stderr)
    else:
        print(missing_template_message(version_dir, debug=False), file=sys.stderr)
    return 0


def git_output(repo: Path, *args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", "-C", str(repo), *args],
        check=False,
        capture_output=True,
        text=True,
        timeout=30,
    )


def collect_meta(repo: Path, godot_version: str, mode: str) -> dict:
    sha = git_output(repo, "rev-parse", "HEAD")
    branch = git_output(repo, "rev-parse", "--abbrev-ref", "HEAD")
    dirty = git_output(repo, "status", "--porcelain")
    return {
        "git_sha": sha.stdout.strip() if sha.returncode == 0 else "",
        "branch": branch.stdout.strip() if branch.returncode == 0 else "",
        "dirty": True if dirty.returncode != 0 else bool(dirty.stdout.strip()),
        "built_at": datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"),
        "godot_version": godot_version,
        "preset": PRESET,
        "mode": mode,
    }


def write_meta(repo: Path, godot_version: str, mode: str) -> Path:
    web = web_dir(repo)
    web.mkdir(parents=True, exist_ok=True)
    path = web / "meta.json"
    path.write_text(json.dumps(collect_meta(repo, godot_version, mode), ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return path


def web_dir(repo: Path) -> Path:
    return repo / "game" / "web"


def ensure_export(repo: Path) -> Path:
    index = web_dir(repo) / "index.html"
    if not index.is_file() or index.stat().st_size == 0:
        raise PreviewError(f"尚未导出 Web 包：缺少 {index}。请先运行 python3 -B scripts/web_preview.py build。")
    return web_dir(repo)


def verify_artifacts(web: Path) -> None:
    index = web / "index.html"
    missing = []
    if not index.is_file() or index.stat().st_size == 0:
        missing.append(str(index))
    for pattern in ("*.wasm", "*.pck"):
        files = [path for path in web.glob(pattern) if path.is_file() and path.stat().st_size > 0]
        if not files:
            missing.append(str(web / pattern))
    if missing:
        raise PreviewError("Web 导出不完整，缺少非空文件：\n" + "\n".join(missing))


def export_web(repo: Path, *, debug: bool) -> None:
    version = require_godot_48(read_godot_version())
    found = find_template(template_version_dir(version), debug=debug)
    if found is None:
        raise PreviewError(missing_template_message(template_version_dir(version), debug=debug))
    destination = web_dir(repo)
    destination.mkdir(parents=True, exist_ok=True)
    (destination / ".gdignore").write_text("", encoding="utf-8")
    for stale_import in destination.glob("*.import"):
        stale_import.unlink(missing_ok=True)
    flag = "--export-debug" if debug else "--export-release"
    result = subprocess.run(
        ["bash", "scripts/run-godot.sh", "--headless", "--path", "game", flag, PRESET, "web/index.html"],
        cwd=repo,
        check=False,
        timeout=300,
    )
    if result.returncode != 0:
        raise PreviewError(f"Web 导出失败，退出码 {result.returncode}。")
    verify_artifacts(destination)
    write_meta(repo, version, "debug" if debug else "release")


def _udp_local_ip(target: tuple[str, int]) -> str:
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        probe.connect(target)
        return probe.getsockname()[0]


def _ipconfig_addr(iface: str) -> str:
    result = subprocess.run(
        ["ipconfig", "getifaddr", iface],
        check=False,
        capture_output=True,
        text=True,
        timeout=30,
    )
    return result.stdout.strip() if result.returncode == 0 else ""


def detect_lan_ip() -> str:
    for target in (("10.255.255.255", 1), ("8.8.8.8", 80)):
        try:
            ip = _udp_local_ip(target)
        except OSError:
            continue
        if ip and not ip.startswith("127."):
            return ip
    if sys.platform == "darwin":
        for iface in ("en0", "en1"):
            ip = _ipconfig_addr(iface)
            if ip and not ip.startswith("127."):
                return ip
    return "127.0.0.1"


def local_host(host: str) -> str:
    return "127.0.0.1" if host in {"0.0.0.0", "::"} else host


def format_access(host: str, port: int, lan_ip: str, *, pid: int | None = None, log_path: Path | None = None, reused: bool = False) -> str:
    local = f"http://{local_host(host)}:{port}/"
    lines = [
        f"本机：{local}",
        f"局域网：http://{lan_ip}:{port}/",
        "直接打开：",
        *(f"  {local}{query}" for query in CASE_QUERIES),
        "停止：just preview stop",
    ]
    if pid is not None:
        lines.append(f"PID：{pid}")
    if log_path is not None:
        lines.append(f"日志：{log_path}")
    if reused:
        lines.append("已复用正在运行的预览服务。")
    return "\n".join(lines)


def tuning_dir(repo: Path) -> Path:
    return repo / TUNING_REPORT_REL


def tuning_draft_path(repo: Path) -> Path:
    return tuning_dir(repo) / "draft.json"


def tuning_baseline_path(repo: Path) -> Path:
    return tuning_dir(repo) / "review_baseline.json"


def tuning_summary_path(repo: Path) -> Path:
    return tuning_dir(repo) / "review_summary.json"


def is_loopback_address(address: str) -> bool:
    return address in LOOPBACK_HOSTS


def _read_json_file(path: Path) -> dict | None:
    if not path.is_file():
        return None
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None
    return data if isinstance(data, dict) else None


def _write_json_atomic(path: Path, payload: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(payload, ensure_ascii=False, indent=2) + "\n"
    fd, tmp_name = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.", suffix=".tmp")
    tmp = Path(tmp_name)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(text)
        os.replace(tmp, path)
    except BaseException:
        tmp.unlink(missing_ok=True)
        raise


def _validate_catalog_payload(catalog: object) -> str:
    try:
        from scripts import physics_solidify
    except ImportError:
        import physics_solidify  # type: ignore[no-redef]
    errors = physics_solidify.validate_catalog(catalog)
    return "；".join(errors) if errors else ""


def is_trusted_local_origin(origin: str, port: int) -> bool:
    if not origin:
        return True
    parsed = urlparse(origin)
    if parsed.scheme != "http":
        return False
    if parsed.hostname not in LOOPBACK_ORIGINS:
        return False
    origin_port = parsed.port if parsed.port is not None else 80
    return origin_port == port


class PreviewHandler(SimpleHTTPRequestHandler):
    extensions_map = {**SimpleHTTPRequestHandler.extensions_map, **MIME}
    repo_id = ""
    repo_root: Path | None = None
    boot_server_hash = ""

    def end_headers(self):
        self.send_header("Cache-Control", CACHE_CONTROL)
        super().end_headers()

    def _send_json(self, status: int, payload: dict) -> None:
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", MIME[".json"])
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _client_ip(self) -> str:
        return self.client_address[0] if self.client_address else ""

    def _is_local_client(self) -> bool:
        return is_loopback_address(self._client_ip())

    def _check_local_mutation_guard(self, *, require_json_ct: bool) -> bool:
        if not self._is_local_client():
            self._send_json(403, {"error": "仅允许本机（127.0.0.1）修改调参草稿"})
            return False
        fetch_site = (self.headers.get("Sec-Fetch-Site") or "").strip().lower()
        if fetch_site == "cross-site":
            self._send_json(403, {"error": "拒绝跨站修改调参草稿"})
            return False
        origin = (self.headers.get("Origin") or "").strip()
        port = self.server.server_address[1]
        if origin and not is_trusted_local_origin(origin, port):
            self._send_json(403, {"error": "拒绝来自非本机同源页面的写入"})
            return False
        if require_json_ct:
            content_type = (self.headers.get("Content-Type") or "").split(";", 1)[0].strip().lower()
            if content_type != "application/json":
                self._send_json(415, {"error": "Content-Type 必须是 application/json"})
                return False
        return True

    def do_GET(self):
        route = self.path.split("?", 1)[0]
        if route == "/healthz":
            self._health()
            return
        if route == "/api/tuning-draft":
            self._get_tuning_draft()
            return
        if route == "/api/tuning-baseline":
            self._get_tuning_baseline()
            return
        if route == "/api/tuning-catalog":
            self._get_tuning_catalog()
            return
        super().do_GET()

    def do_POST(self):
        route = self.path.split("?", 1)[0]
        if route == "/api/tuning-draft":
            self._post_tuning_draft()
            return
        self._send_json(404, {"error": f"未知接口：{route}"})

    def do_DELETE(self):
        route = self.path.split("?", 1)[0]
        if route == "/api/tuning-draft":
            self._delete_tuning_draft()
            return
        self._send_json(404, {"error": f"未知接口：{route}"})

    def _get_tuning_draft(self) -> None:
        root = self.repo_root
        draft = _read_json_file(tuning_draft_path(root)) if root is not None else None
        self._send_json(
            200,
            {
                "exists": draft is not None,
                "writable": self._is_local_client(),
                "draft": draft,
                "path": str(TUNING_REPORT_REL / "draft.json"),
            },
        )

    def _get_tuning_baseline(self) -> None:
        root = self.repo_root
        baseline = _read_json_file(tuning_baseline_path(root)) if root is not None else None
        summary = _read_json_file(tuning_summary_path(root)) if root is not None else None
        self._send_json(
            200,
            {
                "exists": baseline is not None,
                "baseline": baseline,
                "summary": summary,
            },
        )

    def _get_tuning_catalog(self) -> None:
        root = self.repo_root
        catalog = _read_json_file(root / CATALOG_REL) if root is not None else None
        if catalog is None:
            self._send_json(404, {"error": "未找到 physics_catalog.json"})
            return
        self._send_json(200, {"exists": True, "catalog": catalog})

    def _post_tuning_draft(self) -> None:
        if not self._check_local_mutation_guard(require_json_ct=True):
            return
        if self.repo_root is None:
            self._send_json(500, {"error": "未配置仓库根目录"})
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            self._send_json(400, {"error": "无效的 Content-Length"})
            return
        if length <= 0:
            self._send_json(400, {"error": "请求体为空"})
            return
        if length > MAX_DRAFT_BYTES:
            self._send_json(413, {"error": "草稿体积超出 2 MiB 上限"})
            return
        raw = self.rfile.read(length)
        try:
            body = json.loads(raw.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError):
            self._send_json(400, {"error": "请求体不是有效 JSON"})
            return
        if not isinstance(body, dict):
            self._send_json(400, {"error": "请求体必须是 JSON 对象"})
            return
        catalog = body.get("catalog")
        err = _validate_catalog_payload(catalog)
        if err:
            self._send_json(400, {"error": err})
            return
        saved_at = datetime.now(timezone.utc).isoformat(timespec="seconds")
        record = {
            "saved_at": saved_at,
            "source": str(body.get("source", "physics_lab")),
            "note": str(body.get("note", "")),
            "catalog": catalog,
        }
        if isinstance(body.get("diff"), dict):
            record["diff"] = body["diff"]
        with _DRAFT_LOCK:
            _write_json_atomic(tuning_draft_path(self.repo_root), record)
        self._send_json(
            200,
            {
                "status": "saved",
                "saved_at": saved_at,
                "path": str(TUNING_REPORT_REL / "draft.json"),
            },
        )

    def _delete_tuning_draft(self) -> None:
        if not self._check_local_mutation_guard(require_json_ct=False):
            return
        if self.repo_root is not None:
            with _DRAFT_LOCK:
                tuning_draft_path(self.repo_root).unlink(missing_ok=True)
        self._send_json(200, {"status": "cleared"})

    def _health(self):
        meta_path = Path(self.directory) / "meta.json"
        meta = _read_json_file(meta_path)
        payload = {
            "status": "ok",
            "pid": os.getpid(),
            "port": self.server.server_address[1],
            "repo_id": self.repo_id,
            "server_hash": self.boot_server_hash or BOOT_SERVER_HASH,
            "meta": meta,
        }
        self._send_json(200, payload)


def make_server(host: str, port: int, directory: Path, root: Path) -> ThreadingHTTPServer:
    handler = type(
        "BoundPreviewHandler",
        (PreviewHandler,),
        {
            "repo_id": repo_id(root),
            "repo_root": root.resolve(),
            "boot_server_hash": BOOT_SERVER_HASH,
        },
    )
    handler_init = handler.__init__

    def init(self, *args, **kwargs):
        kwargs["directory"] = str(directory)
        handler_init(self, *args, **kwargs)

    handler.__init__ = init
    server = ThreadingHTTPServer((host, port), handler)
    server.daemon_threads = True
    return server


def serve_forever(repo: Path, host: str, port: int) -> None:
    directory = ensure_export(repo)
    server = make_server(host, port, directory, repo.resolve())
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


def repo_id(repo: Path) -> str:
    return hashlib.sha256(str(repo.resolve()).encode()).hexdigest()[:16]


def server_hash() -> str:
    return hashlib.sha256(Path(__file__).resolve().read_bytes()).hexdigest()[:16]


BOOT_SERVER_HASH = server_hash()


def state_dir(repo: Path) -> Path:
    path = STATE_ROOT / repo_id(repo)
    path.mkdir(parents=True, exist_ok=True)
    return path


def state_path(repo: Path) -> Path:
    return state_dir(repo) / "state.json"


def log_path(repo: Path) -> Path:
    return state_dir(repo) / "server.log"


def read_state(repo: Path) -> dict | None:
    path = state_path(repo)
    if not path.is_file():
        return None
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError:
        return None
    if not isinstance(data, dict):
        return None
    return data


def write_state(repo: Path, payload: dict) -> None:
    state_path(repo).write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def pid_alive(pid: int) -> bool:
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    return True


def pid_is_preview(pid: int) -> bool:
    result = subprocess.run(
        ["ps", "-ww", "-p", str(pid), "-o", "command="],
        check=False,
        capture_output=True,
        text=True,
        timeout=30,
    )
    command = result.stdout
    return result.returncode == 0 and "web_preview.py" in command and " serve" in f" {command}"


def fetch_health(port: int, timeout: float = 0.4) -> dict | None:
    try:
        with urlopen(f"http://127.0.0.1:{port}/healthz", timeout=timeout) as response:
            if response.status != 200:
                return None
            payload = json.loads(response.read().decode("utf-8"))
    except (URLError, TimeoutError, json.JSONDecodeError, OSError):
        return None
    return payload if isinstance(payload, dict) else None


def healthy_daemon(repo: Path, port: int | None = None) -> dict | None:
    state = read_state(repo)
    if not state:
        return None
    try:
        pid = int(state["pid"])
        state_port = int(state["port"])
    except (KeyError, TypeError, ValueError):
        return None
    if port is not None and state_port != port:
        return None
    if not pid_alive(pid) or not pid_is_preview(pid):
        return None
    health = fetch_health(state_port)
    if not health or health.get("status") != "ok":
        return None
    if health.get("repo_id") != repo_id(repo):
        return None
    state["health"] = health
    return state


def wait_until_ready(repo: Path, pid: int, port: int, log: Path) -> None:
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        if not pid_alive(pid):
            tail = log.read_text(encoding="utf-8", errors="replace")[-2000:] if log.is_file() else ""
            raise PreviewError(f"预览服务已退出。日志：{log}\n{tail}".rstrip())
        health = fetch_health(port)
        if health and health.get("status") == "ok" and health.get("repo_id") == repo_id(repo):
            return
        time.sleep(0.1)
    raise PreviewError(f"预览服务在 5 秒内未通过 /healthz。日志：{log}")


def start_daemon(repo: Path, host: str, port: int) -> dict:
    running = healthy_daemon(repo, port)
    if running and running.get("health", {}).get("server_hash") == server_hash():
        running["reused"] = True
        return running
    stale = read_state(repo)
    if stale or running:
        stop(repo)
    log = log_path(repo)
    env = os.environ.copy()
    env[ROOT_ENV] = str(repo.resolve())
    with log.open("ab") as handle:
        process = subprocess.Popen(  # arch: allow-background-popen
            [sys.executable, "-B", str(Path(__file__).resolve()), "serve", "--host", host, "--port", str(port)],
            cwd=repo,
            env=env,
            stdin=subprocess.DEVNULL,
            stdout=handle,
            stderr=subprocess.STDOUT,
            start_new_session=True,
        )
    process.returncode = 0
    payload = {
        "pid": process.pid,
        "host": host,
        "port": port,
        "repo_root": str(repo.resolve()),
        "log": str(log),
    }
    write_state(repo, payload)
    try:
        wait_until_ready(repo, process.pid, port, log)
    except PreviewError:
        stop(repo)
        raise
    payload["reused"] = False
    return payload


def meta_summary(repo: Path) -> str:
    path = web_dir(repo) / "meta.json"
    if not path.is_file():
        return "尚无 meta.json"
    try:
        meta = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError:
        return f"meta.json 无法解析：{path}"
    return (
        f"sha {meta.get('git_sha', '')}  branch {meta.get('branch', '')}  "
        f"dirty {meta.get('dirty')}  mode {meta.get('mode', '')}  "
        f"godot {meta.get('godot_version', '')}  built_at {meta.get('built_at', '')}"
    )


def status(repo: Path) -> str:
    running = healthy_daemon(repo)
    lines = [f"导出：{meta_summary(repo)}"]
    if not running:
        lines.insert(0, "预览服务：未运行")
        return "\n".join(lines)
    host = str(running.get("host", HOST))
    port = int(running["port"])
    lines.insert(0, "预览服务：运行中")
    lines[1:1] = [
        f"PID：{running['pid']}",
        f"监听：{host}:{port}",
        f"本机：http://{local_host(host)}:{port}/",
        f"局域网：http://{detect_lan_ip()}:{port}/",
        f"日志：{running.get('log', log_path(repo))}",
    ]
    return "\n".join(lines)


def stop(repo: Path) -> str:
    state = read_state(repo)
    path = state_path(repo)
    if not state or "pid" not in state:
        path.unlink(missing_ok=True)
        return "预览服务未在运行。"
    try:
        pid = int(state["pid"])
    except (TypeError, ValueError):
        path.unlink(missing_ok=True)
        return "预览服务未在运行。"
    if pid_alive(pid) and pid_is_preview(pid):
        os.kill(pid, signal.SIGTERM)
        for _ in range(50):
            if not pid_alive(pid):
                break
            time.sleep(0.1)
        else:
            os.kill(pid, signal.SIGKILL)
            time.sleep(0.1)
        path.unlink(missing_ok=True)
        try:
            os.waitpid(pid, os.WNOHANG)
        except ChildProcessError:
            pass
        return f"已停止预览服务（PID {pid}）。"
    path.unlink(missing_ok=True)
    if pid_alive(pid):
        return "记录中的 PID 不是预览服务，已清除状态。"
    return "预览服务未在运行。"


def print_access(host: str, port: int, *, pid: int | None = None, log: Path | None = None, reused: bool = False) -> None:
    print(format_access(host, port, detect_lan_ip(), pid=pid, log_path=log, reused=reused))


def cmd_build(debug: bool) -> None:
    export_web(repo_root(), debug=debug)
    print(f"已导出：{web_dir(repo_root())}")


def cmd_serve(host: str, port: int, daemon: bool) -> None:
    root = repo_root()
    ensure_export(root)
    if daemon:
        state = start_daemon(root, host, port)
        print_access(
            str(state.get("host", host)),
            int(state["port"]),
            pid=int(state["pid"]),
            log=Path(str(state.get("log", log_path(root)))),
            reused=bool(state.get("reused")),
        )
        return
    print_access(host, port)
    serve_forever(root, host, port)


def cmd_up(host: str, port: int, debug: bool, foreground: bool) -> None:
    root = repo_root()
    export_web(root, debug=debug)
    if foreground:
        print_access(host, port)
        serve_forever(root, host, port)
        return
    state = start_daemon(root, host, port)
    print_access(
        str(state.get("host", host)),
        int(state["port"]),
        pid=int(state["pid"]),
        log=Path(str(state.get("log", log_path(root)))),
        reused=bool(state.get("reused")),
    )


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="导出并托管 Godot Web 预览。")
    sub = parser.add_subparsers(dest="command", required=True)

    up = sub.add_parser("up", help="导出并启动或复用预览服务")
    up.add_argument("--host", default=HOST)
    up.add_argument("--port", type=int, default=PORT)
    up.add_argument("--debug", action="store_true")
    up.add_argument("--foreground", action="store_true")

    build = sub.add_parser("build", help="只导出 Web 包")
    build.add_argument("--debug", action="store_true")

    serve = sub.add_parser("serve", help="托管已导出的 game/web")
    serve.add_argument("--host", default=HOST)
    serve.add_argument("--port", type=int, default=PORT)
    serve.add_argument("--daemon", action="store_true")

    sub.add_parser("status", help="查看预览服务")
    sub.add_parser("stop", help="停止预览服务")
    sub.add_parser("toolchain", help="检查 Godot 版本和 Web 导出模板")
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    try:
        if args.command == "up":
            cmd_up(args.host, args.port, args.debug, args.foreground)
        elif args.command == "build":
            cmd_build(args.debug)
        elif args.command == "serve":
            cmd_serve(args.host, args.port, args.daemon)
        elif args.command == "status":
            print(status(repo_root()))
        elif args.command == "stop":
            print(stop(repo_root()))
        elif args.command == "toolchain":
            return report_toolchain(read_godot_version())
    except PreviewError as error:
        print(error, file=sys.stderr)
        return error.code
    return 0


if __name__ == "__main__":
    sys.exit(main())
