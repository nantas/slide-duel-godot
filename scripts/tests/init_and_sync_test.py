from pathlib import Path
import re
import unittest


ROOT = Path(__file__).parents[2]


class InitAndSyncTest(unittest.TestCase):
    def test_sync_validates_lowercase_full_sha_before_merge_base(self):
        source = (ROOT / "scripts/sync-dwbonk.sh").read_text(encoding="utf-8")
        self.assertRegex(source, r"\^\[0-9a-f\]\{40\}\$")
        self.assertIn("reviewed=$(read_reviewed_sha)", source)
        self.assertIn("GIT_HTTP_LOW_SPEED_LIMIT=1000", source)

    def test_init_is_idempotent_when_hooks_path_is_already_configured(self):
        source = (ROOT / "scripts/init.sh").read_text(encoding="utf-8")
        self.assertIn('git config --get core.hooksPath', source)
        self.assertIn('git config --local core.hooksPath .githooks', source)


if __name__ == "__main__":
    unittest.main()
