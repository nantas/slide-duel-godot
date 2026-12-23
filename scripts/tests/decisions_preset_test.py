"""校验仓库 .pi/decisions/*.json 本地预设与 .pi/agents/*.md 的 decide 工具暴露契约。"""

from __future__ import annotations

import json
from pathlib import Path
import unittest

ROOT_DIR = Path(__file__).resolve().parents[2]
AGENTS_DIR = ROOT_DIR / ".pi" / "agents"
DECISIONS_DIR = ROOT_DIR / ".pi" / "decisions"
ALLOWED_OPS = {"check", "compare", "rank"}
ALLOWED_MODES = {"shadow", "advisory", "active"}
AGENTS_REQUIRING_DECIDE = ("coder.md", "pr.md", "reviewer.md", "scout.md", "worker.md")
READONLY_AGENTS = ("pr.md", "reviewer.md", "scout.md")


def _parse_frontmatter_tools(agent_path: Path) -> list[str]:
    lines = agent_path.read_text(encoding="utf-8").splitlines()
    if not lines or lines[0].strip() != "---":
        raise AssertionError(f"{agent_path.name} 缺少 frontmatter 起始分隔线")
    for line in lines[1:]:
        stripped = line.strip()
        if stripped == "---":
            break
        if stripped.startswith("tools:"):
            raw = stripped.split(":", 1)[1]
            return [item.strip() for item in raw.split(",") if item.strip()]
    raise AssertionError(f"{agent_path.name} 的 frontmatter 缺少 tools 字段")


class DecisionsPresetTest(unittest.TestCase):
    def test_workspace_decision_presets_match_schema_and_filename_version(self) -> None:
        preset_paths = sorted(DECISIONS_DIR.glob("*.json"))
        self.assertTrue(preset_paths, ".pi/decisions 下至少应存在一个 JSON 预设")

        for path in preset_paths:
            with self.subTest(preset=path.name):
                data = json.loads(path.read_text(encoding="utf-8"))
                self.assertIsInstance(data, dict)

                preset_id = data.get("id")
                version = data.get("version")
                self.assertIsInstance(preset_id, str)
                self.assertIsInstance(version, str)
                self.assertEqual(
                    preset_id,
                    f"{path.stem}@{version}",
                    f"{path.name} 的 id 必须与文件名和 version 精确匹配",
                )

                self.assertIn(data.get("op"), ALLOWED_OPS)
                self.assertIn(data.get("defaultMode"), ALLOWED_MODES)

                thresholds = data.get("thresholds")
                self.assertIsInstance(thresholds, dict)
                deny_below = thresholds.get("denyBelow")
                affirm_above = thresholds.get("affirmAbove")
                self.assertIsInstance(deny_below, (int, float))
                self.assertIsInstance(affirm_above, (int, float))
                self.assertTrue(0 < deny_below < affirm_above < 1)

                if data["op"] == "check":
                    questions = data.get("questions")
                    self.assertIsInstance(questions, dict)
                    self.assertTrue(questions, f"{path.name} 的 check 预设必须声明非空 questions")
                    for qid, q in questions.items():
                        self.assertIsInstance(q, dict, f"{qid} 必须为对象")
                        self.assertIn(q.get("type"), {"bool", "choice", "score"})
                        self.assertIsInstance(q.get("instructions"), str)
                        self.assertTrue(q["instructions"].strip(), f"{qid} 缺少 instructions")
                        if q["type"] == "choice":
                            criteria = q.get("criteria")
                            self.assertIsInstance(criteria, dict)
                            self.assertNotIn("none_of_the_above", criteria)

    def test_closed_agent_profiles_expose_decide_and_preserve_readonly_boundary(self) -> None:
        for filename in AGENTS_REQUIRING_DECIDE:
            with self.subTest(agent=filename):
                path = AGENTS_DIR / filename
                self.assertTrue(path.is_file(), f"缺少角色定义 {filename}")
                tools = _parse_frontmatter_tools(path)
                self.assertIn("decide", tools, f"{filename} 应在静态 tools 白名单中显式包含 decide")

        for filename in READONLY_AGENTS:
            with self.subTest(readonly_agent=filename):
                tools = _parse_frontmatter_tools(AGENTS_DIR / filename)
                self.assertNotIn("edit", tools, f"只读角色 {filename} 禁止包含 edit")
                self.assertNotIn("write", tools, f"只读角色 {filename} 禁止包含 write")
                if filename == "scout.md":
                    self.assertNotIn("bash", tools, "scout.md 应保持无 bash 只读边界")


if __name__ == "__main__":
    unittest.main()
