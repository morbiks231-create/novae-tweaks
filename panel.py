"""Create a user-local Quickshell tree from the installed Novae shell."""
from pathlib import Path
import argparse
import re
import os
import shutil
import subprocess
import tempfile

parser = argparse.ArgumentParser()
parser.add_argument('destination', nargs='?', type=Path, help='new overlay directory (default ~/.config/quickshell/caelestia)')
parser.add_argument('--only', nargs='+', choices=['bar','tray','toast','launcher','visualiser'], help='install selected groups only')
parser.add_argument('--depth', action='store_true', help='include the optional video wallpaper depth editor')
parser.add_argument('--check', action='store_true', help='build in a temporary directory and discard it')
args = parser.parse_args()
if os.geteuid() == 0:
    parser.error('Run as a normal user')
dest = (args.destination or Path.home()/'.config/quickshell/caelestia').absolute()
base = Path('/etc/xdg/quickshell/caelestia')
patch = Path(__file__).resolve().parent / 'patches/panel.patch'
if not (base/'shell.qml').is_file():
    parser.error(f'Novae shell missing at {base}')
groups = {'HBar.qml':'bar', 'Content.qml':'tray', 'ToastItem.qml':'toast', 'AppList.qml':'launcher'}
files = {'shell.qml'}
chunks = []
patch_text = patch.read_text()
if args.depth:
    if args.only:
        parser.error('Use --depth with the full panel overlay, without --only.')
    if not (base/'services/WallpaperFill.qml').is_file():
        parser.error('Depth requires the wallpaper support in INSTALL.md.')
    if not args.check and not (Path.home()/'.local/share/novae-depth/runtime/start').is_file():
        parser.error('Run ./optional/depth/setup install first.')
    from optional.depth.overlay import depth_patch
    patch_text = patch_text.rstrip('\n') + '\n' + depth_patch()
for part in re.split(r'(?m)(?=^--- )', patch_text):
    if not part:
        continue
    name = part.splitlines()[1].removeprefix('+++ b/')
    if args.only and groups.get(Path(name).name, 'visualiser') not in args.only:
        continue
    if part.startswith('--- /dev/null') and os.path.lexists(base/name):
        parser.error(f'Upstream already provides {name}. Review the patch first.')
    if name == 'modules/bar/popouts/Content.qml':
        # Newer Novae guards against a tray item disappearing during teardown.
        old = 'name: `traymenu${root.trayItemsToIndices[modelData.id]}`'
        guarded = 'name: modelData ? `traymenu${root.trayItemsToIndices[modelData.id]}` : "traymenu"'
        if guarded in (base/name).read_text():
            part = part.replace(old, guarded)
            part = part.replace('name: `traymenu${root.visibleTrayItems.indexOf(modelData)}`',
                                'name: modelData ? `traymenu${root.visibleTrayItems.indexOf(modelData)}` : "traymenu"')
    files.add(name)
    chunks.append(part)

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

if not args.check and (dest.exists() or dest.is_symlink()):
    raise SystemExit(f'Already exists: {dest}')
if not args.check:
    dest.parent.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory(dir=None if args.check else dest.parent) as tmp:
    stage = Path(tmp) / 'overlay'
    stage.mkdir()
    overlay(base, stage)
    result = subprocess.run(['patch', '--batch', '--forward', '--fuzz=0', '-p1'],
                            input=''.join(chunks), text=True, cwd=stage)
    if result.returncode:
        raise SystemExit('Incompatible shell. No overlay installed. Check the failing file above.')
    if not args.check:
        stage.rename(dest)
print('Compatibility check passed' if args.check else f'Created {dest}')
