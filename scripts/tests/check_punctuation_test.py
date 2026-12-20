"""验证 Markdown 标点检查的诊断、豁免和暂存区读取。"""

import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

from scripts.check_punctuation import EXCEPTIONS, SPEC


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/check_punctuation.py"
ELLIPSIS_RULE = "Use ... instead of U+2026."
ELLIPSIS_DIAGNOSTIC = f"\u2026 (U+2026): {ELLIPSIS_RULE}"


class CheckPunctuationTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.repo = Path(temporary.name)
        self.env = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
        self.env.pop("GODOT_PUNCTUATION_STAGED", None)
        self.git("init", "-q")
        (self.repo / SPEC).parent.mkdir(parents=True)
        (self.repo / EXCEPTIONS).parent.mkdir(parents=True)
        for path in (SPEC, EXCEPTIONS):
            shutil.copyfile(ROOT / path, self.repo / path)
        self.git("add", "--", SPEC, EXCEPTIONS)

    def git(self, *args):
        subprocess.run(["git", *args], cwd=self.repo, env=self.env, check=True, capture_output=True)

    def create_file(self, path, text, *, tracked=True):
        file = self.repo / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text, encoding="utf-8")
        if tracked:
            self.git("add", "--", path)

    def run_check(self, *, staged=False, directory="."):
        env = {**self.env, "GODOT_PUNCTUATION_STAGED": "1"} if staged else self.env
        return subprocess.run(
            [sys.executable, "-B", str(SCRIPT)], cwd=self.repo / directory, env=env, capture_output=True, text=True,
        )

    def test_each_violation_fails_with_its_character_and_rule(self):
        cases = (
            ("\u2026", ELLIPSIS_RULE),
            ("“", "Use corner quotation marks."),
            ("’", "Use corner quotation marks."),
            ("㊿", "Use Arabic numerals without circles."),
            ("😀", "Emoji or special symbol is outside the whitelist."),
            ("★", "Emoji or special symbol is outside the whitelist."),
            ("＋", "Emoji or special symbol is outside the whitelist."),
            ("／", "Use an ASCII slash in prose."),
        )
        for char, rule in cases:
            with self.subTest(char=char):
                self.create_file("docs/file name.md", f"# 标题\n\n正文 {char}\n")
                result = self.run_check()
                self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
                self.assertEqual(result.stderr, f"docs/file name.md:3: {char} (U+{ord(char):04X}): {rule}\n")

    def test_pre_commit_selects_from_staged_mapping_and_checks_staged_markdown(self):
        for name in (
            ".githooks/pre-commit", "justfile", "just/check/run-affected-checks.py", "scripts/check_punctuation.py",
            *(str(path.relative_to(ROOT)) for path in sorted((ROOT / "just").glob("*/mod.just"))),
        ):
            self.create_file(name, (ROOT / name).read_text(encoding="utf-8"))
        self.create_file("check-radius.json", '[{"checks":["just check punctuation"],"files":["!game/.godot/**","!game/addons/**","!game/reports/**","**/*.md",".githooks/","check-radius.json","just/","justfile","scripts/"]}]\n')
        self.create_file("README.md", "暂存违规 \u2026\n")
        self.create_file("check-radius.json", "[]\n", tracked=False)
        self.create_file("README.md", "工作区已修正。\n", tracked=False)
        env = {**self.env, "CI": "true", "GODOT_CHECK_BASE": "unavailable"}
        result = subprocess.run(
            ["sh", ".githooks/pre-commit"], cwd=self.repo, env=env, capture_output=True, text=True, timeout=10,
        )
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("just check punctuation <- ", result.stdout)
        self.assertIn(f"README.md:1: {ELLIPSIS_DIAGNOSTIC}", result.stderr)

    def test_consecutive_ellipsis_characters_each_fail(self):
        self.create_file("docs/demo.md", "等待素材导入\u2026\u2026\n")
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertEqual(result.stderr.splitlines(), [f"docs/demo.md:1: {ELLIPSIS_DIAGNOSTIC}"] * 2)

    def test_code_whitelist_fixed_names_and_excluded_paths_pass(self):
        self.create_file(EXCEPTIONS, '{"演示＋模式": "game/playtests/example.gd:1"}\n')
        self.create_file("README.md", (
            "等待素材导入...\nImporting assets...\n"
            "；「『固定名称』」 × ✓ → – ° % ≈ ≥ ≤ ± ² § — ○ ●\n"
            "演示＋模式，[示例](目标／路径)\n\n"
            "正文 `\u2026 “ ① 😀 ／`。正文 `` `\u2026` ``。\n"
            "多行 `\u2026\n①` 正文。\n\n"
            "````text\n\u2026 “ ① 😀 ／\n```\n> \u2026\n````\n"
            "> ~~~text\n> > \u2026\n> ~~~~\n\n"
            "- 示例\n  ~~~text\n  😀\n  ~~~\n"
        ))
        self.create_file("game/addons/vendor/README.md", "\u2026 😀\n")
        self.create_file("game/.godot/README.md", "\u2026 😀\n")
        self.create_file("game/reports/README.md", "\u2026 😀\n")
        self.create_file("CHANGELOG.md", "\u2026 😀\n")
        self.create_file("docs/untracked.md", "\u2026 😀\n", tracked=False)
        self.create_file("docs/plain.txt", "\u2026 😀\n")
        result = self.run_check()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, "")
        self.assertEqual(result.stdout, "Punctuation check passed (2 Markdown files).\n")

    def test_unpaired_backticks_and_text_after_code_are_checked(self):
        self.create_file("docs/demo.md", "`\u2026` \u2026\n\n`\u2026\n\n\u2026`\n\n\\`\u2026\\`\n# `\u2026\n# \u2026`\n")
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual([line.split(":")[1] for line in result.stderr.splitlines()], ["1", "3", "5", "7", "8", "9"])

    def test_nested_fences_follow_container_order(self):
        cases = {
            "nested-list": "- - ~~~text\n    ①\n    ~~~\n",
            "list-quote": "- > ~~~text\n  > ①\n  > ~~~\n",
            "quote-list": "> - ~~~text\n>   ①\n>   ~~~\n",
            "mixed-nesting": "> - > 1. ~~~text\n>   >    ①\n>   >    ~~~\n",
        }
        for case, body in cases.items():
            self.create_file(f"docs/{case}.md", body + "\n①\n")
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertEqual(result.stderr.splitlines(), [
            f"docs/{case}.md:5: ① (U+2460): Use Arabic numerals without circles."
            for case in sorted(cases)
        ])

    def test_html_comments_do_not_leak_text_or_open_fences(self):
        self.create_file("docs/comment.md", (
            "# 注释\n\n<!-- 😀 -->\n<!--\n~~~text\n-->\n\n这是正文\u2026\n"
            "<!-- 😀 --> 后续正文\u2026\n`<!--` 后续正文\u2026\n"
        ))
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertEqual(result.stderr.splitlines(), [
            f"docs/comment.md:{number}: {ELLIPSIS_DIAGNOSTIC}"
            for number in (8, 9, 10)
        ])

    def test_inline_code_does_not_cross_table_rows_or_cells(self):
        self.create_file("docs/table.md", (
            "| 样例 | 说明 |\n| --- | --- |\n| `\u2026 | 示例 |\n| ①` | 示例 |\n"
            "| `\u2026 | ①` |\n| `\u2026` | `①` |\n"
        ))
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertEqual(result.stderr.splitlines(), [
            f"docs/table.md:3: {ELLIPSIS_DIAGNOSTIC}",
            "docs/table.md:4: ① (U+2460): Use Arabic numerals without circles.",
            f"docs/table.md:5: {ELLIPSIS_DIAGNOSTIC}",
            "docs/table.md:5: ① (U+2460): Use Arabic numerals without circles.",
        ])

    def test_links_skip_targets_and_check_visible_labels(self):
        self.create_file("docs/links.md", (
            "[说明][编号]\n\n[编号]: 目标／路径\n"
            "[序号①]: <目标／路径 含空格>\n"
            "[含[括号]的标签](目标／路径)\n"
            "[带[①]的标签](目标／路径(a(b)c))\n"
            "\\[说明\\](／)\n"
        ))
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertEqual(result.stderr.splitlines(), [
            "docs/links.md:4: ① (U+2460): Use Arabic numerals without circles.",
            "docs/links.md:6: ① (U+2460): Use Arabic numerals without circles.",
            "docs/links.md:7: ／ (U+FF0F): Use an ASCII slash in prose.",
        ])

    def test_emoji_property_and_html_entities_in_prose(self):
        self.create_file("docs/emoji.md", (
            "「常规中文，标点。」；！？，：、· ％\n"
            "‼ ⁉ 〰 〽 ℹ\n"
            "中文 &#8230; &#x1F600; &ldquo; &#xff0f;\n"
            "&hellip;&#8230;、\\&hellip;、`&#8230;`、[链接](&#xff0f;)\n"
        ))
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertEqual(result.stderr.splitlines(), [
            *(f"docs/emoji.md:2: {char} (U+{ord(char):04X}): Emoji or special symbol is outside the whitelist."
              for char in "‼⁉〰〽ℹ"),
            f"docs/emoji.md:3: {ELLIPSIS_DIAGNOSTIC}",
            "docs/emoji.md:3: 😀 (U+1F600): Emoji or special symbol is outside the whitelist.",
            "docs/emoji.md:3: “ (U+201C): Use corner quotation marks.",
            "docs/emoji.md:3: ／ (U+FF0F): Use an ASCII slash in prose.",
            f"docs/emoji.md:4: {ELLIPSIS_DIAGNOSTIC}",
            f"docs/emoji.md:4: {ELLIPSIS_DIAGNOSTIC}",
        ])

    def test_whitelist_is_read_from_consecutive_table_rows(self):
        spec = (self.repo / SPEC).read_text(encoding="utf-8")
        row = "| ★ | 测试用符号 | 回归夹具 | ★ |\n"
        self.create_file("docs/demo.md", "★\n")
        self.create_file(SPEC, spec.replace("\n\n## 自查", f"\n{row}\n## 自查"))
        result = self.run_check()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.create_file(SPEC, spec.replace("\n## 自查", f"\n{row}\n## 自查"))
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("docs/demo.md:1: ★ (U+2605): Emoji or special symbol is outside the whitelist.", result.stderr)

    def test_rejects_malformed_whitelist_table(self):
        spec = (self.repo / SPEC).read_text(encoding="utf-8")
        cases = (
            (spec.replace("| 符号 | 含义 | 适用场景 | 正例 |\n", ""), "Missing or malformed symbol whitelist table header."),
            (spec.replace("| --- | --- | --- | --- |\n", ""), "Missing or malformed symbol whitelist table separator."),
            (spec.replace("| × | 宽高分隔 |", "| ★ |\n| × | 宽高分隔 |", 1), "Expected 4 columns in symbol whitelist row."),
        )
        for malformed, message in cases:
            with self.subTest(message=message):
                self.create_file(SPEC, malformed)
                result = self.run_check()
                self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
                self.assertRegex(result.stderr, rf"Punctuation check failed: {SPEC}:\d+: {message}")

    def test_finds_repository_root_from_subdirectory(self):
        self.create_file("docs/demo.md", "\u2026\n")
        result = self.run_check(directory="docs")
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertEqual(result.stderr, f"docs/demo.md:1: {ELLIPSIS_DIAGNOSTIC}\n")

    def test_staged_mode_checks_index_even_if_worktree_is_fixed(self):
        self.create_file("docs/demo.md", "\u2026\n")
        self.create_file("docs/demo.md", "...\n", tracked=False)
        result = self.run_check()
        self.assertEqual(result.returncode, 0, result.stderr)
        result = self.run_check(staged=True)
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertEqual(result.stderr, f"docs/demo.md:1: {ELLIPSIS_DIAGNOSTIC}\n")
