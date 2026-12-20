import subprocess
import unittest
from contextlib import redirect_stderr
import io
from unittest import mock

from scripts import worktree


class WorktreeTest(unittest.TestCase):
    def test_unknown_action_exits_with_argparse_code_two(self):
        with redirect_stderr(io.StringIO()):
            with self.assertRaises(SystemExit) as raised:
                worktree.main(["rename", "feature"])
        self.assertEqual(raised.exception.code, 2)

    def test_dirty_worktree_is_rejected_before_remove(self):
        with mock.patch.object(worktree, "git", return_value=b" M file\0"):
            with self.assertRaises(ValueError):
                worktree.remove("/tmp/example", {"HEAD": "abc", "branch": "refs/heads/x"}, "/tmp/main")

    def test_path_does_not_remove(self):
        with mock.patch.object(worktree, "worktree_path", return_value="/tmp/example"), \
                mock.patch.object(worktree, "remove") as remove:
            self.assertEqual(worktree.main(["path", "feature"]), 0)
            remove.assert_not_called()


if __name__ == "__main__":
    unittest.main()
