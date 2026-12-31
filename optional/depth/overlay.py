"""Generate the optional overlay using the installing user's paths."""
import difflib
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent


def depth_patch():
    base = Path.home() / '.local/share/novae-depth'
    chunks = [(HERE / 'integration.patch').read_text()]
    for path in sorted((HERE / 'qml').glob('Depth*.qml')):
        text = path.read_text().replace('@DEPTH_URL@', base.as_uri())
        text = text.replace('@DEPTH_HOME@', json.dumps(str(base), ensure_ascii=False)[1:-1])
        chunks.extend(difflib.unified_diff([], text.splitlines(True), fromfile='/dev/null',
                                           tofile='b/modules/background/' + path.name))
    return ''.join(chunks)


if __name__ == '__main__':
    print(depth_patch(), end='')
