"""Write the public dotenv configuration without logging its value."""
import os
from pathlib import Path

value = os.environ.get('API_BASE_URL', '')
if not value:
    raise SystemExit('API_BASE_URL is required')

# dotenv parses one line at a time; prevent injected lines in unusual values.
value = value.replace('\r', '\\r').replace('\n', '\\n').replace("'", "\\'")
Path('.env').write_text("API_BASE_URL='" + value + "'\n", encoding='utf-8')
