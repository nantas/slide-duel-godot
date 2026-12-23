#!/usr/bin/env python3
"""导出 Godot Web 包，并在本机与局域网提供可复用的预览服务。"""

from __future__ import annotations

import argparse
import base64
import hashlib
import html
import ipaddress
import json
import os
from pathlib import Path
import re
import shutil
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
from urllib.parse import quote, unquote, urlparse
from urllib.request import urlopen


HOST = "0.0.0.0"
PORT = 8088
PRESET = "Web"
STATE_ROOT = Path("/tmp/slide-duel-web-preview")
ROOT_ENV = "SLIDE_DUEL_WEB_PREVIEW_ROOT"
REVIEW_ROOT = Path("/tmp/slide-duel-review")
REVIEW_ROOT_ENV = "SLIDE_DUEL_REVIEW_ROOT"
BUNDLE_ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$")
REVIEW_ALLOWED_EXTS = frozenset(
    {".png", ".jpg", ".jpeg", ".webp", ".svg", ".mp4", ".webm", ".html", ".json"}
)
REVIEW_IMAGE_EXTS = frozenset({".png", ".jpg", ".jpeg", ".webp", ".svg"})
REVIEW_RASTER_EXTS = frozenset({".png", ".jpg", ".jpeg", ".webp"})
REVIEW_VIDEO_EXTS = frozenset({".mp4", ".webm"})
DEFAULT_MAX_THUMBS = 2
DEFAULT_THUMB_MAX_BYTES = 102400
_STREAM_CHUNK_BYTES = 64 * 1024
_MAX_RANGE_DIGITS = 20
REVIEW_CSP = (
    "sandbox allow-popups allow-popups-to-escape-sandbox; "
    "default-src 'none'; "
    "script-src 'none'; "
    "object-src 'none'; "
    "connect-src 'none'; "
    "form-action 'none'; "
    "base-uri 'none'; "
    "frame-ancestors 'none'; "
    "style-src 'unsafe-inline'; "
    "img-src http: https: data:; "
    "media-src http: https:"
)
_RFC1918_NETS = (
    ipaddress.IPv4Network("10.0.0.0/8"),
    ipaddress.IPv4Network("172.16.0.0/12"),
    ipaddress.IPv4Network("192.168.0.0/16"),
)
_EXCLUDED_LAN_NETS = (
    ipaddress.IPv4Network("127.0.0.0/8"),
    ipaddress.IPv4Network("169.254.0.0/16"),
    ipaddress.IPv4Network("198.18.0.0/15"),
)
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
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".webp": "image/webp",
    ".svg": "image/svg+xml",
    ".mp4": "video/mp4",
    ".webm": "video/webm",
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
    try:
        result = subprocess.run(
            ["ipconfig", "getifaddr", iface],
            check=False,
            capture_output=True,
            text=True,
            timeout=30,
        )
    except (OSError, subprocess.TimeoutExpired):
        return ""
    return result.stdout.strip() if result.returncode == 0 else ""


def _parse_ipv4(ip: str) -> ipaddress.IPv4Address | None:
    try:
        return ipaddress.IPv4Address(ip.strip())
    except ValueError:
        return None


def _is_rfc1918(ip: str) -> bool:
    addr = _parse_ipv4(ip)
    return addr is not None and any(addr in net for net in _RFC1918_NETS)


def _is_usable_lan_ip(ip: str) -> bool:
    addr = _parse_ipv4(ip)
    if addr is None or addr.is_unspecified:
        return False
    return not any(addr in net for net in _EXCLUDED_LAN_NETS)


def detect_lan_ip() -> str:
    fallback = ""
    for target in (("10.255.255.255", 1), ("8.8.8.8", 80)):
        try:
            ip = _udp_local_ip(target)
        except OSError:
            continue
        if _is_rfc1918(ip):
            return ip
        if not fallback and _is_usable_lan_ip(ip):
            fallback = ip
    if sys.platform == "darwin":
        for iface in ("en0", "en1"):
            ip = _ipconfig_addr(iface)
            if _is_rfc1918(ip):
                return ip
            if not fallback and _is_usable_lan_ip(ip):
                fallback = ip
    return fallback or "127.0.0.1"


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


def validate_bundle_id(bundle_id: str) -> bool:
    return bool(bundle_id and BUNDLE_ID_RE.fullmatch(bundle_id))


def review_root(repo: Path) -> Path:
    override = os.environ.get(REVIEW_ROOT_ENV)
    base = Path(override).expanduser() if override else REVIEW_ROOT
    return base / repo_id(repo)


def _parse_ascii_uint(text: str) -> int | None:
    if not text or len(text) > _MAX_RANGE_DIGITS or not text.isascii() or not text.isdigit():
        return None
    try:
        return int(text)
    except ValueError:
        return None


def parse_byte_range(range_header: str, total_size: int) -> tuple[int, int] | None:
    if total_size <= 0:
        return None
    header = range_header.strip()
    if not header.lower().startswith("bytes="):
        return None
    spec = header[6:].strip()
    if "," in spec or "-" not in spec:
        return None
    start_s, end_s = spec.split("-", 1)
    start_s = start_s.strip()
    end_s = end_s.strip()
    if not start_s and not end_s:
        return None
    if not start_s:
        suffix = _parse_ascii_uint(end_s)
        if suffix is None or suffix <= 0:
            return None
        start = max(0, total_size - suffix)
        return (start, total_size - 1)
    start = _parse_ascii_uint(start_s)
    if start is None or start >= total_size:
        return None
    if not end_s:
        return (start, total_size - 1)
    end = _parse_ascii_uint(end_s)
    if end is None or end < start:
        return None
    return (start, min(end, total_size - 1))


def _resolve_review_file(base_dir: Path, bundle_id: str, rel_path: str) -> tuple[int, Path | None, str]:
    """Validate and resolve a file under <base_dir>/<bundle_id>/.

    Returns (status_code, resolved_path_or_None, error_message).
    """
    if not validate_bundle_id(bundle_id):
        return (403, None, "无效的评审包 ID")
    if "\\" in rel_path or "\x00" in rel_path:
        return (403, None, "非法路径字符")
    parts = rel_path.split("/")
    if any(part in {"", ".", ".."} for part in parts):
        return (403, None, "禁止路径穿越")
    base_resolved = base_dir.resolve()
    bundle_dir = base_dir / bundle_id
    try:
        bundle_resolved = bundle_dir.resolve(strict=False)
    except OSError:
        return (403, None, "无法解析评审包路径")
    if not bundle_resolved.is_relative_to(base_resolved) or bundle_resolved == base_resolved:
        return (403, None, "评审包路径越界")
    if not bundle_resolved.is_dir():
        return (404, None, "评审包不存在")
    candidate = bundle_resolved.joinpath(*parts)
    try:
        resolved = candidate.resolve(strict=False)
    except OSError:
        return (403, None, "无法解析目标文件路径")
    if not resolved.is_relative_to(bundle_resolved) or resolved == bundle_resolved:
        return (403, None, "禁止访问评审包外的文件")
    if resolved.suffix.lower() not in REVIEW_ALLOWED_EXTS:
        return (403, None, "不允许的文件扩展名")
    if not resolved.is_file():
        return (404, None, "文件不存在")
    return (200, resolved, "")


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

    def _send_review_security_headers(self) -> None:
        self.send_header("Content-Security-Policy", REVIEW_CSP)
        self.send_header("X-Content-Type-Options", "nosniff")

    def _send_review_error(self, status: int, message: str, *, head_only: bool) -> None:
        body = json.dumps({"error": message}, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self._send_review_security_headers()
        self.send_header("Content-Type", MIME[".json"])
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if not head_only:
            self.wfile.write(body)

    def _serve_review(self, raw_route: str, *, head_only: bool) -> None:
        if self.repo_root is None:
            self._send_review_error(404, "未配置仓库根目录", head_only=head_only)
            return
        route = unquote(raw_route)
        if route in {"/review", "/review/"}:
            self._send_review_error(404, "缺少评审包 ID", head_only=head_only)
            return
        rest = route[len("/review/"):]
        base = review_root(self.repo_root)
        if "/" not in rest:
            bundle_id = rest
            if not validate_bundle_id(bundle_id):
                self._send_review_error(403, "无效的评审包 ID", head_only=head_only)
                return
            bundle_resolved = (base / bundle_id).resolve(strict=False)
            if not bundle_resolved.is_relative_to(base.resolve()) or not bundle_resolved.is_dir():
                self._send_review_error(404, "评审包不存在", head_only=head_only)
                return
            self.send_response(302)
            self._send_review_security_headers()
            self.send_header("Location", f"/review/{bundle_id}/")
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        bundle_id, rel = rest.split("/", 1)
        if rel == "":
            rel = "index.html"
        elif rel.endswith("/"):
            self._send_review_error(404, "不允许列举目录", head_only=head_only)
            return
        status, target, err = _resolve_review_file(base, bundle_id, rel)
        if status != 200 or target is None:
            self._send_review_error(status, err, head_only=head_only)
            return
        total_size = target.stat().st_size
        content_type = MIME.get(target.suffix.lower(), "application/octet-stream")
        range_header = self.headers.get("Range")
        if range_header:
            parsed_range = parse_byte_range(range_header, total_size)
            if parsed_range is None:
                self.send_response(416)
                self._send_review_security_headers()
                self.send_header("Content-Range", f"bytes */{total_size}")
                self.send_header("Accept-Ranges", "bytes")
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            start, end = parsed_range
            length = end - start + 1
            self.send_response(206)
            self._send_review_security_headers()
            self.send_header("Content-Type", content_type)
            self.send_header("Accept-Ranges", "bytes")
            self.send_header("Content-Range", f"bytes {start}-{end}/{total_size}")
            self.send_header("Content-Length", str(length))
            self.end_headers()
            if not head_only:
                self._stream_file_slice(target, start, length)
            return
        self.send_response(200)
        self._send_review_security_headers()
        self.send_header("Content-Type", content_type)
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(total_size))
        self.end_headers()
        if not head_only:
            self._stream_file_slice(target, 0, total_size)

    def _stream_file_slice(self, path: Path, offset: int, length: int) -> None:
        remaining = length
        try:
            with path.open("rb") as handle:
                if offset:
                    handle.seek(offset)
                while remaining > 0:
                    chunk = handle.read(min(_STREAM_CHUNK_BYTES, remaining))
                    if not chunk:
                        break
                    self.wfile.write(chunk)
                    remaining -= len(chunk)
        except (BrokenPipeError, ConnectionResetError):
            pass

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

    def do_HEAD(self):
        route = self.path.split("?", 1)[0]
        if route == "/review" or route.startswith("/review/"):
            self._serve_review(route, head_only=True)
            return
        super().do_HEAD()

    def do_GET(self):
        route = self.path.split("?", 1)[0]
        if route == "/healthz":
            self._health()
            return
        if route == "/review" or route.startswith("/review/"):
            self._serve_review(route, head_only=False)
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


def _review_item_kind(path: Path) -> str:
    ext = path.suffix.lower()
    if ext in REVIEW_IMAGE_EXTS:
        return "image"
    if ext in REVIEW_VIDEO_EXTS:
        return "video"
    if ext == ".json":
        return "json"
    return "html"


def _human_size(num_bytes: int) -> str:
    if num_bytes < 1024:
        return f"{num_bytes} B"
    if num_bytes < 1024 * 1024:
        return f"{num_bytes / 1024:.1f} KB"
    return f"{num_bytes / (1024 * 1024):.2f} MB"


def _make_jpeg_thumbnail(image_path: Path, max_bytes: int) -> tuple[str | None, str | None]:
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        return (None, "ffmpeg_unavailable")
    if max_bytes <= 0:
        return (None, "exceeds_thumb_max_bytes")
    attempts = (
        ("scale='min(720,iw)':-2", (5, 9, 14, 20, 26)),
        ("scale='min(480,iw)':-2", (12, 20, 28)),
    )
    any_encoded = False
    for vf, q_values in attempts:
        for qv in q_values:
            try:
                result = subprocess.run(
                    [
                        ffmpeg,
                        "-y",
                        "-v",
                        "error",
                        "-i",
                        str(image_path),
                        "-frames:v",
                        "1",
                        "-vf",
                        vf,
                        "-q:v",
                        str(qv),
                        "-f",
                        "image2pipe",
                        "-vcodec",
                        "mjpeg",
                        "pipe:1",
                    ],
                    check=False,
                    capture_output=True,
                    timeout=30,
                )
            except (OSError, subprocess.SubprocessError):
                return (None, "ffmpeg_failed")
            if result.returncode == 0 and result.stdout:
                any_encoded = True
                uri = "data:image/jpeg;base64," + base64.b64encode(result.stdout).decode("ascii")
                if len(uri.encode("ascii")) <= max_bytes:
                    return (uri, None)
    return (None, "exceeds_thumb_max_bytes" if any_encoded else "ffmpeg_failed")


def _render_review_gallery_html(bundle_id: str, title: str, created_at: str, items: list[dict]) -> str:
    display_title = title or bundle_id
    esc_title = html.escape(display_title)
    esc_bundle = html.escape(bundle_id)
    esc_time = html.escape(created_at)
    cards: list[str] = []
    for item in items:
        rel = item["relpath"]
        esc_rel = html.escape(rel)
        href = quote(rel, safe="/")
        size_text = html.escape(_human_size(int(item["bytes"])))
        kind = item["kind"]
        if kind == "image":
            body = (
                f'<a class="media-link" href="{href}" target="_blank" rel="noopener">'
                f'<img src="{href}" alt="{esc_rel}" loading="lazy">'
                f"</a>"
            )
        elif kind == "video":
            body = f'<video controls playsinline preload="metadata" src="{href}"></video>'
        else:
            body = f'<a class="file-link" href="{href}" target="_blank" rel="noopener">打开 {esc_rel}</a>'
        cards.append(
            f'<article class="card">'
            f'<div class="media">{body}</div>'
            f'<div class="meta">'
            f'<a class="name" href="{href}" target="_blank" rel="noopener">{esc_rel}</a>'
            f'<span class="badge">{html.escape(kind)} · {size_text}</span>'
            f"</div></article>"
        )
    cards_html = "\n".join(cards)
    return (
        "<!doctype html>\n"
        '<html lang="zh-CN">\n'
        "<head>\n"
        '<meta charset="utf-8">\n'
        '<meta name="viewport" content="width=device-width, initial-scale=1">\n'
        f"<title>{esc_title}</title>\n"
        "<style>\n"
        ":root{color-scheme:dark light;--bg:#0f172a;--card:#1e293b;--fg:#f8fafc;--muted:#94a3b8;--accent:#38bdf8;--border:#334155}\n"
        "@media (prefers-color-scheme:light){:root{--bg:#f8fafc;--card:#ffffff;--fg:#0f172a;--muted:#475569;--accent:#0284c7;--border:#cbd5e1}}\n"
        "*{box-sizing:border-box}body{margin:0;padding:16px;font-family:system-ui,-apple-system,sans-serif;background:var(--bg);color:var(--fg)}\n"
        "header{max-width:1200px;margin:0 auto 16px;padding-bottom:12px;border-bottom:1px solid var(--border)}\n"
        "h1{margin:0 0 6px;font-size:1.35rem;word-break:break-word}.sub{margin:0;font-size:.875rem;color:var(--muted)}\n"
        ".grid{max-width:1200px;margin:0 auto;display:grid;grid-template-columns:repeat(auto-fill,minmax(280px,1fr));gap:16px}\n"
        ".card{background:var(--card);border:1px solid var(--border);border-radius:10px;overflow:hidden;display:flex;flex-direction:column}\n"
        ".media{background:#020617;display:flex;align-items:center;justify-content:center;min-height:160px}\n"
        ".media img,.media video{display:block;width:100%;max-height:360px;object-fit:contain}\n"
        ".media-link{display:block;width:100%}.file-link{padding:24px;color:var(--accent);text-decoration:none;word-break:break-all}\n"
        ".meta{padding:10px 12px;display:flex;flex-direction:column;gap:4px}\n"
        ".name{color:var(--accent);text-decoration:none;font-size:.9rem;word-break:break-all}\n"
        ".badge{font-size:.78rem;color:var(--muted)}\n"
        "</style>\n"
        "</head>\n"
        "<body>\n"
        f"<header><h1>{esc_title}</h1>"
        f'<p class="sub">评审包：<code>{esc_bundle}</code> · {len(items)} 项 · {esc_time}</p></header>\n'
        f'<main class="grid">\n{cards_html}\n</main>\n'
        "</body>\n"
        "</html>\n"
    )


def _collect_stage_sources(paths: list[Path]) -> list[tuple[Path, str]]:
    if not paths:
        raise PreviewError("至少需要提供一个文件或目录路径。")
    collected: list[tuple[Path, str]] = []
    used_relpaths: set[str] = set()
    multi_input = len(paths) > 1

    def unique_rel(candidate: str) -> str:
        if candidate not in used_relpaths:
            used_relpaths.add(candidate)
            return candidate
        p = Path(candidate)
        idx = 2
        while True:
            alt = str(p.with_name(f"{p.stem}_{idx}{p.suffix}"))
            if alt not in used_relpaths:
                used_relpaths.add(alt)
                return alt
            idx += 1

    def safe_dir_prefix(src_dir: Path, used_prefixes: set[str]) -> str:
        raw_name = src_dir.resolve().name
        cleaned = re.sub(r"[^A-Za-z0-9._-]+", "_", raw_name).strip("._-")
        if not cleaned or cleaned in {".", ".."}:
            cleaned = "dir"
        candidate = cleaned
        idx = 2
        while candidate in used_prefixes:
            candidate = f"{cleaned}_{idx}"
            idx += 1
        used_prefixes.add(candidate)
        return candidate

    def validate_stage_relpath(relpath: str) -> str:
        if not relpath or relpath.startswith("/") or "\\" in relpath or "\x00" in relpath:
            raise PreviewError(f"非法的暂存目标相对路径：{relpath}")
        parts = relpath.split("/")
        if any(part in {"", ".", ".."} for part in parts):
            raise PreviewError(f"非法的暂存目标相对路径：{relpath}")
        return relpath

    used_dir_prefixes: set[str] = set()
    for raw in paths:
        src = Path(raw)
        if src.is_symlink():
            raise PreviewError(f"禁止托管符号链接：{src}")
        if not src.exists():
            raise PreviewError(f"输入路径不存在：{src}")
        if src.is_file():
            if src.suffix.lower() not in REVIEW_ALLOWED_EXTS:
                raise PreviewError(f"不支持的文件扩展名：{src}")
            if src.name == "index.html":
                continue
            collected.append((src, validate_stage_relpath(unique_rel(src.name))))
        elif src.is_dir():
            dir_prefix = safe_dir_prefix(src, used_dir_prefixes) if multi_input else ""
            for root_str, dirs, files in os.walk(src, followlinks=False):
                root_path = Path(root_str)
                dirs[:] = sorted(
                    d for d in dirs if not d.startswith(".") and not (root_path / d).is_symlink()
                )
                for fname in sorted(files):
                    if fname.startswith("."):
                        continue
                    entry = root_path / fname
                    if entry.is_symlink():
                        continue
                    if not entry.is_file() or entry.suffix.lower() not in REVIEW_ALLOWED_EXTS:
                        continue
                    rel = entry.relative_to(src).as_posix()
                    if dir_prefix:
                        rel = f"{dir_prefix}/{rel}"
                    if rel == "index.html":
                        continue
                    collected.append((entry, validate_stage_relpath(unique_rel(rel))))
        else:
            raise PreviewError(f"输入路径不是常规文件或目录：{src}")

    if not collected:
        raise PreviewError("未找到可托管的媒体或评审文件。")
    collected.sort(key=lambda pair: pair[1])
    return collected


def stage_review_bundle(
    repo: Path,
    bundle_id: str,
    paths: list[Path],
    *,
    title: str = "",
    port: int = PORT,
    thumbs: list[str] | None = None,
    max_thumbs: int = DEFAULT_MAX_THUMBS,
    thumb_max_bytes: int = DEFAULT_THUMB_MAX_BYTES,
    host: str = HOST,
) -> dict:
    if not validate_bundle_id(bundle_id):
        raise PreviewError(f"无效的 bundle_id：{bundle_id}（需字母数字开头，1-64 位，仅含字母数字与 ._-）")
    sources = _collect_stage_sources(paths)
    lan_ip = detect_lan_ip()
    loc_host = local_host(host)
    created_at = datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
    base = review_root(repo)
    base.mkdir(parents=True, exist_ok=True)
    target_dir = base / bundle_id
    tmp_dir = Path(tempfile.mkdtemp(dir=base, prefix=f".{bundle_id}."))
    tmp_resolved = tmp_dir.resolve()
    items: list[dict] = []
    staged_paths: dict[str, Path] = {}
    try:
        for src, relpath in sources:
            if src.is_symlink():
                raise PreviewError(f"禁止托管符号链接：{src}")
            dest = tmp_dir / relpath
            dest_resolved = dest.resolve(strict=False)
            if not dest_resolved.is_relative_to(tmp_resolved) or dest_resolved == tmp_resolved:
                raise PreviewError(f"暂存目标路径越界：{relpath}")
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dest, follow_symlinks=False)
            encoded = quote(relpath, safe="/")
            items.append(
                {
                    "relpath": relpath,
                    "kind": _review_item_kind(dest),
                    "bytes": dest.stat().st_size,
                    "local_url": f"http://{loc_host}:{port}/review/{bundle_id}/{encoded}",
                    "lan_url": f"http://{lan_ip}:{port}/review/{bundle_id}/{encoded}",
                }
            )
            staged_paths[relpath] = dest

        # Select thumbnail candidates
        selected_relpaths: list[str] = []
        if max_thumbs > 0:
            raster_items = [
                item for item in items if Path(item["relpath"]).suffix.lower() in REVIEW_RASTER_EXTS
            ]
            if thumbs:
                for wanted in thumbs:
                    for item in raster_items:
                        rel = item["relpath"]
                        if (rel == wanted or Path(rel).name == wanted) and rel not in selected_relpaths:
                            selected_relpaths.append(rel)
                            break
                    if len(selected_relpaths) >= max_thumbs:
                        break
            else:
                selected_relpaths = [item["relpath"] for item in raster_items[:max_thumbs]]

        for item in items:
            rel = item["relpath"]
            if rel in selected_relpaths:
                uri, reason = _make_jpeg_thumbnail(staged_paths[rel], thumb_max_bytes)
                if uri is not None:
                    item["thumb_data_uri"] = uri
                elif reason is not None:
                    item["thumb_skipped_reason"] = reason

        gallery_html = _render_review_gallery_html(bundle_id, title or bundle_id, created_at, items)
        (tmp_dir / "index.html").write_text(gallery_html, encoding="utf-8")

        backup_dir: Path | None = None
        if target_dir.exists():
            backup_dir = Path(tempfile.mkdtemp(dir=base, prefix=f".{bundle_id}.old."))
            backup_dir.rmdir()
            os.rename(target_dir, backup_dir)
        try:
            os.rename(tmp_dir, target_dir)
        except BaseException:
            if backup_dir is not None and backup_dir.exists() and not target_dir.exists():
                os.rename(backup_dir, target_dir)
            raise
        if backup_dir is not None and backup_dir.exists():
            shutil.rmtree(backup_dir, ignore_errors=True)
    except BaseException:
        if tmp_dir.exists():
            shutil.rmtree(tmp_dir, ignore_errors=True)
        raise

    return {
        "bundle_id": bundle_id,
        "title": title or bundle_id,
        "bundle_dir": str(target_dir),
        "local_url": f"http://{loc_host}:{port}/review/{bundle_id}/",
        "lan_url": f"http://{lan_ip}:{port}/review/{bundle_id}/",
        "gallery_local_url": f"http://{loc_host}:{port}/review/{bundle_id}/index.html",
        "gallery_lan_url": f"http://{lan_ip}:{port}/review/{bundle_id}/index.html",
        "items": items,
    }


def cmd_stage(args: argparse.Namespace) -> None:
    payload = stage_review_bundle(
        repo_root(),
        args.bundle_id,
        args.paths,
        title=args.title,
        port=args.port,
        thumbs=args.thumb or None,
        max_thumbs=args.max_thumbs,
        thumb_max_bytes=args.thumb_max_bytes,
    )
    if args.as_json:
        print(json.dumps(payload, ensure_ascii=False, indent=2))
        return
    print(f"评审包：{payload['bundle_id']}（{len(payload['items'])} 项）")
    print(f"本机：{payload['local_url']}")
    print(f"局域网：{payload['lan_url']}")
    print(f"画廊：{payload['gallery_lan_url']}")
    print(json.dumps(payload, ensure_ascii=False, indent=2))


def print_access(host: str, port: int, *, pid: int | None = None, log: Path | None = None, reused: bool = False) -> None:
    print(format_access(host, port, detect_lan_ip(), pid=pid, log_path=log, reused=reused))


def cmd_build(debug: bool) -> None:
    export_web(repo_root(), debug=debug)
    print(f"已导出：{web_dir(repo_root())}")


def stale_export_warning(repo: Path) -> str:
    meta = _read_json_file(web_dir(repo) / "meta.json")
    built_sha = str(meta.get("git_sha", "")).strip() if isinstance(meta, dict) else ""
    if not built_sha:
        return ""
    head = git_output(repo, "rev-parse", "HEAD")
    head_sha = head.stdout.strip() if head.returncode == 0 else ""
    if not head_sha or built_sha == head_sha:
        return ""
    return (
        f"警告：当前 game/web 导出自 {built_sha[:8]}，与 HEAD {head_sha[:8]} 不一致；"
        "交人体验前请运行 just preview 重新导出。"
    )


def cmd_serve(host: str, port: int, daemon: bool) -> None:
    root = repo_root()
    ensure_export(root)
    warning = stale_export_warning(root)
    if warning:
        print(warning, file=sys.stderr)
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

    stage = sub.add_parser("stage", help="整理媒体与评审产物到 /review/<bundle_id>/")
    stage.add_argument("bundle_id", help="评审包 ID（字母数字开头，1-64 位，可含 . _ -）")
    stage.add_argument("paths", nargs="+", type=Path, help="要托管的文件或目录")
    stage.add_argument("--title", default="", help="画廊页面标题")
    stage.add_argument("--port", type=int, default=PORT, help="预览服务端口")
    stage.add_argument("--thumb", action="append", default=[], help="指定生成缩略图的文件名或相对路径")
    stage.add_argument("--max-thumbs", type=int, default=DEFAULT_MAX_THUMBS, help="最多生成的缩略图数量")
    stage.add_argument("--thumb-max-bytes", type=int, default=DEFAULT_THUMB_MAX_BYTES, help="单张缩略图最大字节数")
    stage.add_argument("--json", action="store_true", dest="as_json", help="仅输出结构化 JSON")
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
        elif args.command == "stage":
            cmd_stage(args)
    except PreviewError as error:
        print(error, file=sys.stderr)
        return error.code
    return 0


if __name__ == "__main__":
    sys.exit(main())
