"""验证 Web 预览的导出元数据、模板探测和本地 HTTP 服务。"""

import json
import os
from pathlib import Path
import subprocess
import tempfile
import threading
import unittest
from unittest import mock
from urllib.request import urlopen

from scripts import web_preview


ROOT = Path(__file__).resolve().parents[2]


def clean_git_environment():
    return {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}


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
        environment = clean_git_environment()
        subprocess.run(["git", "init"], cwd=repo, env=environment, check=True, capture_output=True, text=True)
        subprocess.run(["git", "config", "user.email", "preview@example.com"], cwd=repo, env=environment, check=True)
        subprocess.run(["git", "config", "user.name", "preview"], cwd=repo, env=environment, check=True)
        (repo / "README.md").write_text("preview\n", encoding="utf-8")
        subprocess.run(["git", "add", "README.md", "game"], cwd=repo, env=environment, check=True)
        subprocess.run(
            ["git", "-c", "commit.gpgsign=false", "commit", "-m", "init"],
            cwd=repo,
            env=environment,
            check=True,
            capture_output=True,
            text=True,
        )
        return repo

    def test_make_repo_ignores_inherited_git_context(self):
        original = os.environ.get("GIT_DIR")
        with mock.patch.dict(os.environ, {"GIT_DIR": "/tmp/invalid-git-context"}):
            repo = self.make_repo()
        self.assertTrue((repo / ".git").is_dir())
        if original is None:
            self.assertNotIn("GIT_DIR", os.environ)
        else:
            self.assertEqual(os.environ["GIT_DIR"], original)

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
            # Verify /healthz reports startup BOOT_SERVER_HASH even if disk script hash changes
            with mock.patch.object(web_preview, "server_hash", return_value="diskchanged99999"):
                live_health = web_preview.fetch_health(port)
                self.assertEqual(live_health["server_hash"], web_preview.BOOT_SERVER_HASH)
                self.assertNotEqual(live_health["server_hash"], "diskchanged99999")
                restarted = web_preview.start_daemon(repo, "127.0.0.1", port)
            self.assertFalse(restarted["reused"])
            self.assertNotEqual(restarted["pid"], first["pid"])
            report = web_preview.status(repo)
            self.assertIn("运行中", report)
            self.assertIn(str(restarted["pid"]), report)
            self.assertIn(f"http://127.0.0.1:{port}/", report)
            self.assertIn("4.8.stable.test", report)
            message = web_preview.stop(repo)
            self.assertIn("已停止", message)
            self.assertIn("未运行", web_preview.status(repo))
            self.assertIn("未在运行", web_preview.stop(repo))

    def test_tuning_draft_catalog_and_baseline_endpoints(self):
        from urllib.error import HTTPError
        from urllib.request import Request, urlopen

        repo = self.make_repo()
        catalog_file = repo / web_preview.CATALOG_REL
        catalog_file.parent.mkdir(parents=True, exist_ok=True)
        sample_catalog = {
            "schema_version": 1,
            "track_surfaces": {
                "deck": {"friction": 1.0, "bounce": 0.0},
                "wall": {"friction": 0.05, "bounce": 0.02},
                "stop": {"friction": 0.06, "bounce": 0.86},
            },
            "materials": {
                "ceramic": {"friction": 0.5, "bounce": 0.25, "angular_damp": 0.13, "rolling_damp": 0.42}
            },
            "items": {
                "mug": {
                    "parts": {
                        "mug": {
                            "material_id": "ceramic",
                            "mass": 0.36,
                            "gravity_scale": 1.0,
                            "air_drag_x": 0.02,
                            "air_drag_y": 0.3,
                        }
                    }
                }
            },
        }
        catalog_file.write_text(json.dumps(sample_catalog), encoding="utf-8")

        server = web_preview.make_server("127.0.0.1", 0, web_preview.web_dir(repo), repo)
        port = server.server_address[1]
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(server.shutdown)
        self.addCleanup(server.server_close)

        # GET /api/tuning-catalog returns live disk catalog
        with urlopen(f"http://127.0.0.1:{port}/api/tuning-catalog") as resp:
            self.assertEqual(resp.status, 200)
            cat_payload = json.loads(resp.read().decode("utf-8"))
        self.assertTrue(cat_payload["exists"])
        self.assertEqual(cat_payload["catalog"]["materials"]["ceramic"]["friction"], 0.5)

        # Initial GET /api/tuning-draft is empty and writable on loopback
        with urlopen(f"http://127.0.0.1:{port}/api/tuning-draft") as resp:
            empty_draft = json.loads(resp.read().decode("utf-8"))
        self.assertFalse(empty_draft["exists"])
        self.assertTrue(empty_draft["writable"])

        # POST invalid payload returns 400
        bad_req = Request(
            f"http://127.0.0.1:{port}/api/tuning-draft",
            data=json.dumps({"catalog": {"schema_version": 1}}).encode("utf-8"),
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        with self.assertRaises(HTTPError) as ctx:
            urlopen(bad_req)
        self.assertEqual(ctx.exception.code, 400)

        # POST valid draft persists to game/reports/physics_tuning/draft.json
        edited = json.loads(json.dumps(sample_catalog))
        edited["materials"]["ceramic"]["friction"] = 0.42
        post_req = Request(
            f"http://127.0.0.1:{port}/api/tuning-draft",
            data=json.dumps({"note": "降低硬瓷摩擦", "catalog": edited}).encode("utf-8"),
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        with urlopen(post_req) as resp:
            self.assertEqual(resp.status, 200)
            saved = json.loads(resp.read().decode("utf-8"))
        self.assertEqual(saved["status"], "saved")
        self.assertTrue(web_preview.tuning_draft_path(repo).is_file())

        # GET /api/tuning-draft reads back persisted draft
        with urlopen(f"http://127.0.0.1:{port}/api/tuning-draft") as resp:
            loaded = json.loads(resp.read().decode("utf-8"))
        self.assertTrue(loaded["exists"])
        self.assertEqual(loaded["draft"]["note"], "降低硬瓷摩擦")
        self.assertEqual(loaded["draft"]["catalog"]["materials"]["ceramic"]["friction"], 0.42)

        # Non-loopback client is rejected with 403 on POST and DELETE
        with mock.patch.object(web_preview, "is_loopback_address", return_value=False):
            with self.assertRaises(HTTPError) as post_ctx:
                urlopen(post_req)
            self.assertEqual(post_ctx.exception.code, 403)
            del_req = Request(f"http://127.0.0.1:{port}/api/tuning-draft", method="DELETE")
            with self.assertRaises(HTTPError) as del_ctx:
                urlopen(del_req)
            self.assertEqual(del_ctx.exception.code, 403)

        # Loopback DELETE clears draft
        del_req = Request(f"http://127.0.0.1:{port}/api/tuning-draft", method="DELETE")
        with urlopen(del_req) as resp:
            self.assertEqual(resp.status, 200)
        self.assertFalse(web_preview.tuning_draft_path(repo).exists())

        # GET /api/tuning-baseline returns saved review baseline & summary
        web_preview._write_json_atomic(web_preview.tuning_baseline_path(repo), sample_catalog)
        web_preview._write_json_atomic(web_preview.tuning_summary_path(repo), {"affected_items": ["mug"]})
        with urlopen(f"http://127.0.0.1:{port}/api/tuning-baseline") as resp:
            base_payload = json.loads(resp.read().decode("utf-8"))
        self.assertTrue(base_payload["exists"])
        self.assertEqual(base_payload["summary"]["affected_items"], ["mug"])

    def test_tuning_draft_rejects_cross_site_and_non_json_and_handles_concurrent_posts(self):
        from concurrent.futures import ThreadPoolExecutor
        from urllib.error import HTTPError
        from urllib.request import Request, urlopen

        repo = self.make_repo()
        valid_catalog = {
            "schema_version": 1,
            "track_surfaces": {
                "deck": {"friction": 1.0, "bounce": 0.0},
                "wall": {"friction": 0.05, "bounce": 0.02},
                "stop": {"friction": 0.06, "bounce": 0.86},
            },
            "materials": {
                "ceramic": {"friction": 0.5, "bounce": 0.25, "angular_damp": 0.13, "rolling_damp": 0.42}
            },
            "items": {
                "mug": {
                    "parts": {
                        "mug": {
                            "material_id": "ceramic",
                            "mass": 0.36,
                            "gravity_scale": 1.0,
                            "air_drag_x": 0.02,
                            "air_drag_y": 0.3,
                        }
                    }
                }
            },
        }
        server = web_preview.make_server("127.0.0.1", 0, web_preview.web_dir(repo), repo)
        port = server.server_address[1]
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(server.shutdown)
        self.addCleanup(server.server_close)

        url = f"http://127.0.0.1:{port}/api/tuning-draft"
        body = json.dumps({"note": "test", "catalog": valid_catalog}).encode("utf-8")

        # Reject text/plain simple request (blocks no-cors browser CSRF)
        plain_req = Request(url, data=body, headers={"Content-Type": "text/plain"}, method="POST")
        with self.assertRaises(HTTPError) as ct_ctx:
            urlopen(plain_req)
        self.assertEqual(ct_ctx.exception.code, 415)

        # Reject cross-site Origin
        evil_origin = Request(
            url,
            data=body,
            headers={"Content-Type": "application/json", "Origin": "https://evil.example"},
            method="POST",
        )
        with self.assertRaises(HTTPError) as orig_ctx:
            urlopen(evil_origin)
        self.assertEqual(orig_ctx.exception.code, 403)

        # Reject Sec-Fetch-Site: cross-site
        cross_site = Request(
            url,
            data=body,
            headers={"Content-Type": "application/json", "Sec-Fetch-Site": "cross-site"},
            method="POST",
        )
        with self.assertRaises(HTTPError) as fetch_ctx:
            urlopen(cross_site)
        self.assertEqual(fetch_ctx.exception.code, 403)

        # Accept same-origin concurrent writes without temp-file collision
        def post_one(idx: int) -> int:
            payload = json.loads(json.dumps(valid_catalog))
            payload["materials"]["ceramic"]["friction"] = round(0.4 + idx * 0.01, 3)
            req = Request(
                url,
                data=json.dumps({"note": f"worker-{idx}", "catalog": payload}).encode("utf-8"),
                headers={
                    "Content-Type": "application/json",
                    "Origin": f"http://127.0.0.1:{port}",
                    "Sec-Fetch-Site": "same-origin",
                },
                method="POST",
            )
            with urlopen(req) as resp:
                return resp.status

        with ThreadPoolExecutor(max_workers=8) as pool:
            statuses = list(pool.map(post_one, range(8)))
        self.assertEqual(statuses, [200] * 8)
        saved = json.loads(web_preview.tuning_draft_path(repo).read_text(encoding="utf-8"))
        self.assertIn("catalog", saved)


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
