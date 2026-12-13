import unittest
import os
import subprocess
import sys
import tempfile
from release_version import version


class VersionTest(unittest.TestCase):
    def test_first_release_ignores_commit_type(self):
        self.assertEqual(version([], 'feat!: change'), (0, 0, 1))

    def test_patch_and_highest_tag(self):
        self.assertEqual(version([(1, 2, 9), (1, 3, 0)], 'fix: repair'), (1, 3, 1))

    def test_feature(self):
        self.assertEqual(version([(1, 2, 3)], 'fix: a\nfeat(ui): b'), (1, 3, 0))

    def test_breaking_takes_precedence(self):
        for message in ('feat!: break', 'fix(api)!: break', 'fix: change\n\nBREAKING CHANGE: old API'):
            self.assertEqual(version([(1, 2, 3)], message), (2, 0, 0))

    def test_non_conventional_feature_is_patch(self):
        self.assertEqual(version([(1, 2, 3)], 'docs: feat: example'), (1, 2, 4))

    def test_git_history_and_tagged_rerun(self):
        script = os.path.abspath(os.path.join(os.path.dirname(__file__), 'release_version.py'))
        with tempfile.TemporaryDirectory() as repo:
            def git(*args):
                return subprocess.check_output(['git', *args], cwd=repo, text=True).strip()

            git('init', '-q')
            git('config', 'user.name', 'Test')
            git('config', 'user.email', 'test@example.invalid')
            git('commit', '--allow-empty', '-qm', 'feat: initial')
            def calculate():
                return subprocess.check_output([sys.executable, script, 'HEAD'], cwd=repo, text=True).splitlines()

            self.assertEqual(calculate(), ['0.0.1', '1', ''])
            git('tag', 'develop-v0.0.1')
            git('commit', '--allow-empty', '-qm', 'feat: next')
            self.assertEqual(calculate(), ['0.1.0', '2', 'develop-v0.0.1'])
            git('tag', 'develop-v0.1.0')
            self.assertEqual(calculate(), ['0.1.0', '2', 'develop-v0.0.1'])


if __name__ == '__main__':
    unittest.main()
