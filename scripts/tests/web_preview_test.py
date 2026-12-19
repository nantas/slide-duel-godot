"""验证 Web 预览的导出元数据、模板探测和本地 HTTP 服务。"""

import json
from pathlib import Path
import subprocess
import tempfile
import threading
import unittest
from unittest import mock
from urllib.request import urlopen

from scripts import web_preview


ROOT = Path(__file__).resolve().parents[2]


class WebPreviewTest(unittest.TestCase):
    def make_repo(self, files=True):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        repo = Path(directory.name)
        web = repo / "game" / "web"
        web.mkdir(parents=True)
        if files:
            (web / "index.html").write_text("<!doctype html><title>preview</title>", encoding="utf-8")
            (web / "index.wasm").write_bytes(b"\0asm")
            (web / "index.pck").write_bytes(b"GDPC")
            (web / "index.js").write_text("console.log('ok')\n", encoding="utf-8")
        subprocess.run(["git", "init"], cwd=repo, check=True, capture_output=True, text=True)
        subprocess.run(["git", "config", "user.email", "preview@example.com"], cwd=repo, check=True)
        subprocess.run(["git", "config", "user.name", "preview"], cwd=repo, check=True)
        (repo / "README.md").write_text("preview\n", encoding="utf-8")
        subprocess.run(["git", "add", "README.md", "game"], cwd=repo, check=True)
        subprocess.run(
            ["git", "-c", "commit.gpgsign=false", "commit", "-m", "init"],
            cwd=repo,
            check=True,
            capture_output=True,
            text=True,
        )
        return repo

    def test_requires_godot_48_and_names_template_dir(self):
        self.assertEqual(web_preview.require_godot_48("4.8.stable.official.abc"), "4.8.stable.official.abc")
        self.assertEqual(web_preview.template_version_dir("4.8.1.stable.official.abcdef"), "4.8.1.stable")
        with self.assertRaises(web_preview.PreviewError) as caught:
            web_preview.require_godot_48("4.7.1.stable.official")
        self.assertIn("4.8", str(caught.exception))

    def test_template_detection_and_missing_message(self):
        with tempfile.TemporaryDirectory() as home_name:
            home = Path(home_name)
            version_dir = home / "Library/Application Support/Godot/export_templates/4.8.stable"
            version_dir.mkdir(parents=True)
            archive = version_dir / "web_nothreads_release.zip"
            archive.write_bytes(b"PK")
            found = web_preview.find_template("4.8.stable", debug=False, home=home, env={})
            self.assertEqual(found, archive)
            self.assertIsNone(web_preview.find_template("4.8.stable", debug=True, home=home, env={}))
            message = web_preview.missing_template_message("4.8.stable", debug=False)
            self.assertIn("web_nothreads_release.zip", message)
            self.assertIn("export_templates/4.8.stable", message)
            self.assertIn("无界面检查", message)

    def test_toolchain_warns_without_blocking_when_template_missing(self):
        with tempfile.TemporaryDirectory() as home_name:
            code = web_preview.report_toolchain("4.8.stable.official.test", home=Path(home_name), env={})
        self.assertEqual(code, 0)
        code = web_preview.report_toolchain("4.6.0.stable")
        self.assertEqual(code, 1)

    def test_meta_json_records_git_state(self):
        repo = self.make_repo()
        path = web_preview.write_meta(repo, "4.8.stable.test", "release")
        meta = json.loads(path.read_text(encoding="utf-8"))
        self.assertEqual(meta["preset"], "Web")
        self.assertEqual(meta["mode"], "release")
        self.assertEqual(meta["godot_version"], "4.8.stable.test")
        self.assertFalse(meta["dirty"])
        self.assertTrue(meta["git_sha"])
        self.assertIn("T", meta["built_at"])
        (repo / "README.md").write_text("changed\n", encoding="utf-8")
        dirty = json.loads(web_preview.write_meta(repo, "4.8.stable.test", "debug").read_text(encoding="utf-8"))
        self.assertTrue(dirty["dirty"])
        self.assertEqual(dirty["mode"], "debug")

    def test_serve_rejects_missing_export(self):
        repo = self.make_repo(files=False)
        (repo / "game" / "web").rmdir()
        with self.assertRaises(web_preview.PreviewError) as caught:
            web_preview.ensure_export(repo)
        self.assertIn("尚未导出", str(caught.exception))

    def test_http_mime_cache_and_healthz(self):
        repo = self.make_repo()
        web_preview.write_meta(repo, "4.8.stable.test", "release")
        server = web_preview.make_server("127.0.0.1", 0, repo / "game" / "web", repo.resolve())
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        port = server.server_address[1]
        with urlopen(f"http://127.0.0.1:{port}/index.wasm") as response:
            self.assertEqual(response.status, 200)
            self.assertEqual(response.headers["Content-Type"], "application/wasm")
            self.assertEqual(response.headers["Cache-Control"], web_preview.CACHE_CONTROL)
        with urlopen(f"http://127.0.0.1:{port}/healthz") as response:
            payload = json.loads(response.read().decode("utf-8"))
        self.assertEqual(payload["status"], "ok")
        self.assertEqual(payload["port"], port)
        self.assertEqual(payload["repo_id"], web_preview.repo_id(repo))
        self.assertNotIn("repo_root", payload)
        self.assertEqual(payload["meta"]["mode"], "release")
        self.assertIsInstance(payload["pid"], int)

    def test_lan_url_formatting_and_fallbacks(self):
        text = web_preview.format_access("0.0.0.0", 8088, "10.1.2.3", pid=42, log_path=Path("/tmp/preview.log"))
        self.assertIn("http://127.0.0.1:8088/", text)
        self.assertIn("http://10.1.2.3:8088/", text)
        self.assertIn("?case=duel_main", text)
        self.assertIn("?case=physics_lab&preset=nunchaku", text)
        self.assertIn("?case=items", text)
        self.assertIn("just preview stop", text)
        with mock.patch.object(web_preview, "_udp_local_ip", side_effect=OSError("down")), mock.patch.object(
            web_preview, "_ipconfig_addr", side_effect=lambda iface: "192.168.9.8" if iface == "en0" else ""
        ), mock.patch.object(web_preview.sys, "platform", "darwin"):
            self.assertEqual(web_preview.detect_lan_ip(), "192.168.9.8")
        with mock.patch.object(web_preview, "_udp_local_ip", side_effect=OSError("down")), mock.patch.object(
            web_preview.sys, "platform", "linux"
        ):
            self.assertEqual(web_preview.detect_lan_ip(), "127.0.0.1")

    def test_daemon_status_and_stop_use_isolated_repo(self):
        repo = self.make_repo()
        web_preview.write_meta(repo, "4.8.stable.test", "release")
        self.addCleanup(lambda: web_preview.stop(repo))
        with socket_port() as port:
            first = web_preview.start_daemon(repo, "127.0.0.1", port)
            self.assertFalse(first["reused"])
            health = web_preview.fetch_health(port)
            self.assertEqual(health["repo_id"], web_preview.repo_id(repo))
            second = web_preview.start_daemon(repo, "127.0.0.1", port)
            self.assertTrue(second["reused"])
            self.assertEqual(second["pid"], first["pid"])
            report = web_preview.status(repo)
            self.assertIn("运行中", report)
            self.assertIn(str(first["pid"]), report)
            self.assertIn(f"http://127.0.0.1:{port}/", report)
            self.assertIn("4.8.stable.test", report)
            message = web_preview.stop(repo)
            self.assertIn("已停止", message)
            self.assertIn("未运行", web_preview.status(repo))
            self.assertIn("未在运行", web_preview.stop(repo))


class socket_port:
    def __enter__(self):
        import socket
        self.socket = socket.socket()
        self.socket.bind(("127.0.0.1", 0))
        port = self.socket.getsockname()[1]
        self.socket.close()
        return port

    def __exit__(self, *_args):
        return False


if __name__ == "__main__":
    unittest.main()
