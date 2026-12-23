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

    def test_detect_lan_ip_skips_tun_and_link_local_in_favor_of_rfc1918(self):
        # UDP returns Clash/Mihomo 198.18.0.1 TUN; macOS en0 has real RFC1918 LAN IP
        with mock.patch.object(web_preview, "_udp_local_ip", return_value="198.18.0.1"), mock.patch.object(
            web_preview, "_ipconfig_addr", side_effect=lambda iface: "192.168.10.25" if iface == "en0" else ""
        ), mock.patch.object(web_preview.sys, "platform", "darwin"):
            self.assertEqual(web_preview.detect_lan_ip(), "192.168.10.25")

        # UDP returns link-local 169.254.1.2 and TUN 198.19.255.1; Linux has no ipconfig -> 127.0.0.1
        with mock.patch.object(
            web_preview, "_udp_local_ip", side_effect=["169.254.1.2", "198.19.255.1"]
        ), mock.patch.object(web_preview.sys, "platform", "linux"):
            self.assertEqual(web_preview.detect_lan_ip(), "127.0.0.1")

        # UDP returns RFC1918 172.20.10.4 -> returned immediately
        with mock.patch.object(web_preview, "_udp_local_ip", return_value="172.20.10.4"):
            self.assertEqual(web_preview.detect_lan_ip(), "172.20.10.4")

    def test_review_route_serving_range_head_and_security(self):
        import http.client

        repo = self.make_repo()
        with tempfile.TemporaryDirectory() as review_tmp:
            with mock.patch.dict(os.environ, {web_preview.REVIEW_ROOT_ENV: review_tmp}):
                bundle_dir = web_preview.review_root(repo) / "demo-bundle"
                bundle_dir.mkdir(parents=True)
                (bundle_dir / "index.html").write_text("<h1>Demo Gallery</h1>", encoding="utf-8")
                png_bytes = b"\x89PNG\r\n\x1a\n" + b"\x00" * 16
                (bundle_dir / "shot.png").write_bytes(png_bytes)
                mp4_bytes = bytes(range(64))
                (bundle_dir / "clip.mp4").write_bytes(mp4_bytes)
                (bundle_dir / "secret.txt").write_text("nope", encoding="utf-8")
                outside = Path(review_tmp) / "outside.png"
                outside.write_bytes(png_bytes)
                (bundle_dir / "escape.png").symlink_to(outside)

                server = web_preview.make_server("127.0.0.1", 0, web_preview.web_dir(repo), repo)
                port = server.server_address[1]
                thread = threading.Thread(target=server.serve_forever, daemon=True)
                thread.start()
                self.addCleanup(server.shutdown)
                self.addCleanup(server.server_close)

                def request(method: str, path: str, headers: dict | None = None):
                    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
                    try:
                        conn.request(method, path, headers=headers or {})
                        resp = conn.getresponse()
                        body = resp.read()
                        return resp.status, dict(resp.getheaders()), body
                    finally:
                        conn.close()

                # 302 redirect on /review/<bundle_id> without trailing slash
                st, hdrs, _ = request("GET", "/review/demo-bundle")
                self.assertEqual(st, 302)
                self.assertEqual(hdrs.get("Location"), "/review/demo-bundle/")

                # /review/<bundle_id>/ serves index.html
                st, hdrs, body = request("GET", "/review/demo-bundle/")
                self.assertEqual(st, 200)
                self.assertEqual(hdrs.get("Content-Type"), "text/html; charset=utf-8")
                self.assertEqual(hdrs.get("Accept-Ranges"), "bytes")
                self.assertIn(b"Demo Gallery", body)

                # PNG and full MP4
                st, hdrs, body = request("GET", "/review/demo-bundle/shot.png")
                self.assertEqual(st, 200)
                self.assertEqual(hdrs.get("Content-Type"), "image/png")
                self.assertEqual(body, png_bytes)

                # Range: start-end
                st, hdrs, body = request("GET", "/review/demo-bundle/clip.mp4", {"Range": "bytes=10-19"})
                self.assertEqual(st, 206)
                self.assertEqual(hdrs.get("Content-Type"), "video/mp4")
                self.assertEqual(hdrs.get("Accept-Ranges"), "bytes")
                self.assertEqual(hdrs.get("Content-Range"), "bytes 10-19/64")
                self.assertEqual(hdrs.get("Content-Length"), "10")
                self.assertEqual(body, mp4_bytes[10:20])

                # Range: open-ended start-
                st, hdrs, body = request("GET", "/review/demo-bundle/clip.mp4", {"Range": "bytes=50-"})
                self.assertEqual(st, 206)
                self.assertEqual(hdrs.get("Content-Range"), "bytes 50-63/64")
                self.assertEqual(body, mp4_bytes[50:])

                # Range: suffix -N
                st, hdrs, body = request("GET", "/review/demo-bundle/clip.mp4", {"Range": "bytes=-8"})
                self.assertEqual(st, 206)
                self.assertEqual(hdrs.get("Content-Range"), "bytes 56-63/64")
                self.assertEqual(body, mp4_bytes[-8:])

                # Invalid Range -> 416
                st, hdrs, body = request("GET", "/review/demo-bundle/clip.mp4", {"Range": "bytes=100-200"})
                self.assertEqual(st, 416)
                self.assertEqual(hdrs.get("Content-Range"), "bytes */64")
                self.assertEqual(body, b"")

                st, hdrs, _ = request("GET", "/review/demo-bundle/clip.mp4", {"Range": "bytes=20-10"})
                self.assertEqual(st, 416)

                # HEAD without and with Range
                st, hdrs, body = request("HEAD", "/review/demo-bundle/clip.mp4")
                self.assertEqual(st, 200)
                self.assertEqual(hdrs.get("Accept-Ranges"), "bytes")
                self.assertEqual(hdrs.get("Content-Length"), "64")
                self.assertEqual(body, b"")

                st, hdrs, body = request("HEAD", "/review/demo-bundle/clip.mp4", {"Range": "bytes=0-15"})
                self.assertEqual(st, 206)
                self.assertEqual(hdrs.get("Content-Range"), "bytes 0-15/64")
                self.assertEqual(hdrs.get("Content-Length"), "16")
                self.assertEqual(body, b"")

                # Security: non-whitelisted ext, symlink escape, traversal, invalid bundle_id
                st, _, _ = request("GET", "/review/demo-bundle/secret.txt")
                self.assertEqual(st, 403)

                st, _, _ = request("GET", "/review/demo-bundle/escape.png")
                self.assertEqual(st, 403)

                st, _, _ = request("GET", "/review/demo-bundle/%2e%2e/outside.png")
                self.assertEqual(st, 403)

                st, _, _ = request("GET", "/review/../etc/passwd")
                self.assertEqual(st, 403)

                st, _, _ = request("GET", "/review/demo-bundle/missing.png")
                self.assertEqual(st, 404)

    def test_stage_review_bundle_gallery_and_thumbnails(self):
        repo = self.make_repo()
        with tempfile.TemporaryDirectory() as src_tmp, tempfile.TemporaryDirectory() as review_tmp:
            src_dir = Path(src_tmp)
            (src_dir / "a.png").write_bytes(b"\x89PNG\r\n\x1a\n" + b"\x00" * 32)
            (src_dir / "b.jpg").write_bytes(b"\xff\xd8\xff\xe0" + b"\x00" * 32)
            (src_dir / "clip.mp4").write_bytes(b"\x00\x00\x00\x18ftypmp42")
            (src_dir / "report.json").write_text('{"ok": true}', encoding="utf-8")
            (src_dir / ".hidden.png").write_bytes(b"\x89PNG")
            (src_dir / "ignore.txt").write_text("skip", encoding="utf-8")

            fake_jpeg = b"\xff\xd8\xff\xe0fake-jpeg-bytes\xff\xd9"
            fake_completed = subprocess.CompletedProcess(
                args=["ffmpeg"], returncode=0, stdout=fake_jpeg, stderr=b""
            )

            with mock.patch.dict(os.environ, {web_preview.REVIEW_ROOT_ENV: review_tmp}), mock.patch.object(
                web_preview, "detect_lan_ip", return_value="192.168.1.99"
            ), mock.patch.object(web_preview.shutil, "which", return_value="/usr/bin/ffmpeg"), mock.patch.object(
                web_preview.subprocess, "run", return_value=fake_completed
            ):
                result = web_preview.stage_review_bundle(
                    repo,
                    "round-1",
                    [src_dir],
                    title="手感验收",
                    port=8099,
                    max_thumbs=1,
                    thumb_max_bytes=102400,
                )

            self.assertEqual(result["bundle_id"], "round-1")
            self.assertEqual(result["title"], "手感验收")
            self.assertEqual(result["local_url"], "http://127.0.0.1:8099/review/round-1/")
            self.assertEqual(result["lan_url"], "http://192.168.1.99:8099/review/round-1/")
            self.assertEqual(result["gallery_lan_url"], "http://192.168.1.99:8099/review/round-1/index.html")
            relpaths = [item["relpath"] for item in result["items"]]
            self.assertEqual(relpaths, ["a.png", "b.jpg", "clip.mp4", "report.json"])
            self.assertTrue(result["items"][0]["thumb_data_uri"].startswith("data:image/jpeg;base64,"))
            self.assertNotIn("thumb_data_uri", result["items"][1])

            gallery = (Path(result["bundle_dir"]) / "index.html").read_text(encoding="utf-8")
            self.assertIn("手感验收", gallery)
            self.assertIn('<img src="a.png"', gallery)
            self.assertIn('<video controls playsinline preload="metadata" src="clip.mp4"></video>', gallery)
            self.assertIn("report.json", gallery)

            # Re-staging same bundle replaces stale files cleanly, and graceful fallback when ffmpeg absent
            with mock.patch.dict(os.environ, {web_preview.REVIEW_ROOT_ENV: review_tmp}), mock.patch.object(
                web_preview.shutil, "which", return_value=None
            ):
                second = web_preview.stage_review_bundle(repo, "round-1", [src_dir / "b.jpg"])
            self.assertEqual([item["relpath"] for item in second["items"]], ["b.jpg"])
            self.assertFalse((Path(second["bundle_dir"]) / "a.png").exists())
            self.assertNotIn("thumb_data_uri", second["items"][0])
            self.assertEqual(second["items"][0]["thumb_skipped_reason"], "ffmpeg_unavailable")

            # Invalid bundle_id or missing input raises PreviewError
            with self.assertRaises(web_preview.PreviewError):
                web_preview.stage_review_bundle(repo, "../bad", [src_dir])
            with self.assertRaises(web_preview.PreviewError):
                web_preview.stage_review_bundle(repo, "valid-id", [src_dir / "does-not-exist.png"])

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

    def test_stale_export_warning_detects_mismatched_head(self):
        repo = self.make_repo()
        (repo / "game" / "web" / "meta.json").write_text(
            json.dumps({"git_sha": "1111111122222222333333334444444455555555"}),
            encoding="utf-8",
        )
        same_head = subprocess.CompletedProcess(["git"], 0, "1111111122222222333333334444444455555555\n", "")
        new_head = subprocess.CompletedProcess(["git"], 0, "aaaaaaaabbbbbbbbccccccccddddddddeeeeeeee\n", "")
        with mock.patch.object(web_preview, "git_output", return_value=same_head):
            self.assertEqual(web_preview.stale_export_warning(repo), "")
        with mock.patch.object(web_preview, "git_output", return_value=new_head):
            warning = web_preview.stale_export_warning(repo)
        self.assertIn("11111111", warning)
        self.assertIn("aaaaaaaa", warning)
        self.assertIn("just preview", warning)

    def test_stage_multi_input_dot_and_parent_stay_inside_bundle_and_preserve_outside(self):
        repo = self.make_repo()
        with tempfile.TemporaryDirectory() as review_tmp, tempfile.TemporaryDirectory() as work_tmp:
            work = Path(work_tmp)
            sub = work / "nested"
            sub.mkdir()
            (sub / "a.png").write_bytes(b"\x89PNG\r\n\x1a\n" + b"a" * 32)
            outside = work / "outer.json"
            outside.write_text('{"keep": true}\n', encoding="utf-8")
            prev_cwd = Path.cwd()
            try:
                os.chdir(sub)
                with mock.patch.dict(os.environ, {"SLIDE_DUEL_REVIEW_ROOT": review_tmp}):
                    with mock.patch.object(web_preview, "detect_lan_ip", return_value="10.23.5.101"):
                        res = web_preview.stage_review_bundle(
                            repo,
                            "dot-parent-check",
                            [Path("."), Path("..")],
                            max_thumbs=0,
                        )
            finally:
                os.chdir(prev_cwd)

            bundle_dir = Path(res["bundle_dir"]).resolve()
            self.assertEqual(outside.read_text(encoding="utf-8"), '{"keep": true}\n')
            self.assertGreaterEqual(len(res["items"]), 2)
            for item in res["items"]:
                rel = item["relpath"]
                self.assertFalse(rel.startswith("/"))
                self.assertNotIn("..", rel.split("/"))
                staged = (bundle_dir / rel).resolve()
                self.assertTrue(staged.is_relative_to(bundle_dir))
                self.assertTrue(staged.is_file())

    def test_stage_rejects_explicit_symlink_and_skips_nested_symlinks(self):
        repo = self.make_repo()
        with tempfile.TemporaryDirectory() as review_tmp, tempfile.TemporaryDirectory() as src_tmp:
            src_root = Path(src_tmp)
            secret = src_root / "secret.json"
            secret.write_text('{"secret": 1}\n', encoding="utf-8")
            secret_dir = src_root / "secret_dir"
            secret_dir.mkdir()
            (secret_dir / "leak.png").write_bytes(b"\x89PNG\r\n\x1a\n" + b"x" * 16)

            explicit_link = src_root / "link.json"
            explicit_link.symlink_to(secret)
            with mock.patch.dict(os.environ, {"SLIDE_DUEL_REVIEW_ROOT": review_tmp}):
                with self.assertRaises(web_preview.PreviewError):
                    web_preview.stage_review_bundle(repo, "sym-explicit", [explicit_link], max_thumbs=0)

            bundle_src = src_root / "dir_in"
            bundle_src.mkdir()
            (bundle_src / "good.json").write_text('{"ok": true}\n', encoding="utf-8")
            (bundle_src / "file_link.json").symlink_to(secret)
            (bundle_src / "dir_link").symlink_to(secret_dir, target_is_directory=True)
            with mock.patch.dict(os.environ, {"SLIDE_DUEL_REVIEW_ROOT": review_tmp}):
                with mock.patch.object(web_preview, "detect_lan_ip", return_value="10.23.5.101"):
                    res = web_preview.stage_review_bundle(repo, "sym-dir", [bundle_src], max_thumbs=0)
            relpaths = [item["relpath"] for item in res["items"]]
            self.assertEqual(relpaths, ["good.json"])

    def test_review_responses_enforce_sandbox_csp_and_ascii_range_bounds(self):
        from urllib.error import HTTPError
        from urllib.request import Request, urlopen

        repo = self.make_repo()
        with tempfile.TemporaryDirectory() as review_tmp, tempfile.TemporaryDirectory() as src_tmp:
            src = Path(src_tmp)
            (src / "poc.svg").write_text("<svg xmlns='http://www.w3.org/2000/svg'><script>alert(1)</script></svg>", encoding="utf-8")
            (src / "clip.mp4").write_bytes(b"0123456789abcdef")
            with mock.patch.dict(os.environ, {"SLIDE_DUEL_REVIEW_ROOT": review_tmp}):
                with mock.patch.object(web_preview, "detect_lan_ip", return_value="10.23.5.101"):
                    web_preview.stage_review_bundle(repo, "csp-check", [src], max_thumbs=0)
                with socket_port() as port:
                    server = web_preview.make_server("127.0.0.1", port, web_preview.web_dir(repo), repo)
                    thread = threading.Thread(target=server.serve_forever, daemon=True)
                    thread.start()
                    try:
                        for path, headers, expected_status in (
                            ("/review/csp-check/", {}, 200),
                            ("/review/csp-check/poc.svg", {}, 200),
                            ("/review/csp-check/clip.mp4", {"Range": "bytes=0-3"}, 206),
                        ):
                            req = Request(f"http://127.0.0.1:{port}{path}", headers=headers)
                            with urlopen(req, timeout=3) as resp:
                                self.assertEqual(resp.status, expected_status)
                                csp = resp.headers.get("Content-Security-Policy", "")
                                self.assertIn("sandbox", csp)
                                self.assertIn("script-src 'none'", csp)
                                self.assertIn("connect-src 'none'", csp)
                                self.assertNotIn("allow-scripts", csp)
                                self.assertNotIn("allow-same-origin", csp)
                                self.assertEqual(resp.headers.get("X-Content-Type-Options"), "nosniff")
                                if path.endswith("/"):
                                    body = resp.read().decode("utf-8")
                                    self.assertIn("<video", body)
                                    self.assertIn("poc.svg", body)

                        self.assertIsNone(web_preview.parse_byte_range("bytes=０-３", 16))
                        self.assertIsNone(web_preview.parse_byte_range("bytes=²-5", 16))
                        self.assertIsNone(web_preview.parse_byte_range(f"bytes=0-{'9' * 50}", 16))
                        for bad_range in (f"bytes=0-{'9' * 50}", "bytes=abc-5"):
                            req = Request(
                                f"http://127.0.0.1:{port}/review/csp-check/clip.mp4",
                                headers={"Range": bad_range},
                            )
                            with self.assertRaises(HTTPError) as ctx:
                                urlopen(req, timeout=3)
                            self.assertEqual(ctx.exception.code, 416)
                            self.assertIn("sandbox", ctx.exception.headers.get("Content-Security-Policy", ""))
                            ctx.exception.close()
                    finally:
                        server.shutdown()
                        server.server_close()
                        thread.join(timeout=3)

    def test_detect_lan_ip_handles_ipconfig_errors_and_stage_leaves_no_tmp_dir(self):
        with mock.patch.object(web_preview, "_udp_local_ip", side_effect=OSError("no route")):
            with mock.patch.object(web_preview.sys, "platform", "darwin"):
                with mock.patch.object(
                    subprocess, "run", side_effect=subprocess.TimeoutExpired(["ipconfig"], 30)
                ):
                    self.assertEqual(web_preview.detect_lan_ip(), "127.0.0.1")
                with mock.patch.object(subprocess, "run", side_effect=FileNotFoundError("ipconfig")):
                    self.assertEqual(web_preview.detect_lan_ip(), "127.0.0.1")

        repo = self.make_repo()
        with tempfile.TemporaryDirectory() as review_tmp, tempfile.TemporaryDirectory() as src_tmp:
            img = Path(src_tmp) / "shot.png"
            img.write_bytes(b"\x89PNG\r\n\x1a\n" + b"0" * 32)
            with mock.patch.dict(os.environ, {"SLIDE_DUEL_REVIEW_ROOT": review_tmp}):
                with mock.patch.object(web_preview, "detect_lan_ip", side_effect=RuntimeError("boom")):
                    with self.assertRaises(RuntimeError):
                        web_preview.stage_review_bundle(repo, "cleanup-check", [img], max_thumbs=0)
            review_dir = Path(review_tmp) / web_preview.repo_id(repo)
            leftovers = list(review_dir.iterdir()) if review_dir.exists() else []
            self.assertEqual(leftovers, [])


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
