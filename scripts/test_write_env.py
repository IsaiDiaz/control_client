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
                env={**os.environ, 'API_BASE_URL': value, 'GITHUB_ENV': ''},
                capture_output=True, text=True, check=True,
            )
            self.assertEqual(result.stdout + result.stderr, '')
            content = Path(directory, '.env').read_text()
            self.assertEqual(content.count('\n'), 1)
            self.assertIn("\\'\\nINJECTED=value", content)

    def test_build_defines_require_exact_mode(self):
        for mode in [None, '', 'PRUEBAS', 'pruebas ', 'pruebas\nX=1', 'pruebas']:
            with self.subTest(mode=mode), tempfile.TemporaryDirectory() as directory:
                output = Path(directory, 'output')
                env = {**os.environ, 'GITHUB_ENV': str(output),
                       'API_BASE_URL': 'http://qa.test:8090'}
                env.pop('APP_ENV', None)
                if mode is not None:
                    env['APP_ENV'] = mode
                result = subprocess.run(
                    [sys.executable, str(SCRIPT)], cwd=directory, env=env,
                    capture_output=True, text=True, check=True,
                )
                self.assertEqual(result.stdout + result.stderr, '')
                self.assertEqual(output.read_text(), (
                    'BUILD_APP_ENV=pruebas\nTEST_API_BASE64=aHR0cDovL3FhLnRlc3Q6ODA5MA==\n'
                    if mode == 'pruebas' else
                    'BUILD_APP_ENV=produccion\nTEST_API_BASE64=\n'
                ))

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
