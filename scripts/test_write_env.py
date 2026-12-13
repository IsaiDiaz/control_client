import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().with_name('write_env.py')


class WriteEnvTest(unittest.TestCase):
    def test_value_is_not_logged_and_cannot_add_lines(self):
        value = "http://user:pass@host/path?x=$HOME#fragment'\nINJECTED=value"
        with tempfile.TemporaryDirectory() as directory:
            result = subprocess.run(
                [sys.executable, str(SCRIPT)], cwd=directory,
                env={**os.environ, 'API_BASE_URL': value},
                capture_output=True, text=True, check=True,
            )
            self.assertEqual(result.stdout + result.stderr, '')
            content = Path(directory, '.env').read_text()
            self.assertEqual(content.count('\n'), 1)
            self.assertIn("\\'\\nINJECTED=value", content)

    def test_empty_fails_without_creating_file(self):
        with tempfile.TemporaryDirectory() as directory:
            result = subprocess.run(
                [sys.executable, str(SCRIPT)], cwd=directory,
                env={**os.environ, 'API_BASE_URL': ''},
                capture_output=True, text=True,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse(Path(directory, '.env').exists())


if __name__ == '__main__':
    unittest.main()
