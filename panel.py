"""Create a user-local Quickshell tree from the installed Novae shell."""
from pathlib import Path
import argparse
import shutil
import subprocess
import tempfile

parser = argparse.ArgumentParser()
parser.add_argument('destination', type=Path, help='new directory ending in caelestia')
dest = parser.parse_args().destination.absolute()
base = Path('/etc/xdg/quickshell/caelestia')
patch = Path(__file__).resolve().parent / 'patches/panel.patch'
files = {'shell.qml'} | {line[6:] for line in patch.read_text().splitlines() if line.startswith('+++ b/')}

def overlay(src, dst):
    for path in src.iterdir():
        name = str(path.relative_to(base))
        target = dst / path.name
        if name in files:
            shutil.copy2(path, target)
        elif any(f.startswith(name + '/') for f in files):
            target.mkdir()
            overlay(path, target)
        else:
            target.symlink_to(path)

if dest.exists() or dest.is_symlink():
    raise SystemExit(f'Already exists: {dest}')
dest.parent.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
    stage = Path(tmp) / 'overlay'
    stage.mkdir()
    overlay(base, stage)
    subprocess.run(['patch', '--batch', '--forward', '--fuzz=0', '-p1', '-i', patch], cwd=stage, check=True)
    stage.rename(dest)
