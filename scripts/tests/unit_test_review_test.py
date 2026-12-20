import unittest
from contextlib import redirect_stderr
import io
from unittest import mock

from scripts import unit_test_review


class UnitTestReviewTest(unittest.TestCase):
    def test_resolve_commit_uses_git_output(self):
        with mock.patch.object(unit_test_review, "git_output", return_value="abc123") as output:
            self.assertEqual(unit_test_review.resolve_commit("HEAD"), "abc123")
        output.assert_called_once_with("rev-parse", "--verify", "--end-of-options", "HEAD^{commit}")

    def test_main_reports_invalid_revision(self):
        with mock.patch.object(unit_test_review, "resolve_commit", side_effect=unit_test_review.subprocess.CalledProcessError(128, "git")), \
                mock.patch.object(unit_test_review.sys, "argv", ["unit_test_review.py", "--head", "missing"]):
            with redirect_stderr(io.StringIO()):
                self.assertEqual(unit_test_review.main(), 1)


if __name__ == "__main__":
    unittest.main()
