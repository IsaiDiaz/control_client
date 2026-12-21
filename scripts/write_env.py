"""Write the public dotenv configuration without logging its value."""
import base64
import os
from pathlib import Path

value = os.environ.get('API_BASE_URL', '')
if not value:
    raise SystemExit('API_BASE_URL is required')

if output := os.environ.get('GITHUB_ENV'):
    testing = os.environ.get('APP_ENV') == 'pruebas'
    # Only fixed literals and shell-safe ASCII reach flutter (including flutter.bat).
    pin = base64.urlsafe_b64encode(value.encode()).decode() if testing else ''
    with Path(output).open('a', encoding='utf-8') as env:
        env.write(f"BUILD_APP_ENV={'pruebas' if testing else 'produccion'}\n")
        env.write(f'TEST_API_BASE64={pin}\n')

# dotenv parses one line at a time; prevent injected lines in unusual values.
value = value.replace('\r', '\\r').replace('\n', '\\n').replace("'", "\\'")
Path('.env').write_text("API_BASE_URL='" + value + "'\n", encoding='utf-8')
