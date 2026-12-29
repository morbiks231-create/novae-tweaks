"""Back up and copy only the paths this profile owns. Run outside Hyprland."""
import argparse
from pathlib import Path
import shutil
import json
import os
import subprocess

paths = ['.config/hypr/hyprland.lua', '.config/hypr/hyprland/execs.lua',
         '.config/hypr/hyprland/keybinds.lua', '.config/hypr/hyprland/glitchclose.lua',
         '.config/quickshell/caelestia', '.local/src/3LA-Plugins/3LA-GlitchClose',
         '.local/lib/caelestia-fps', '.local/bin/caelestia-shell-run',
         '.local/bin/novae-melt-start', '.local/bin/novae-melt-build', '.local/bin/qs',
         '.config/systemd/user/caelestia-shell.service',
         '.config/systemd/user/caelestia-shell.service.d/hwdec.conf',
         '.config/systemd/user/caelestia-shell.service.d/killmode.conf']
full = paths + ['.config/caelestia/' + name for name in
          ('hypr-vars.lua','hypr-user.lua','config.json','shell.json','theme-hooks.sh')]

portable = [p for p in paths if not p.endswith('/hwdec.conf')]

def copy(src, dst):
    dst.parent.mkdir(parents=True, exist_ok=True)
    if src.is_symlink():
        dst.symlink_to(os.readlink(src))
    elif src.is_dir():
        shutil.copytree(src, dst, symlinks=True)
    else:
        shutil.copy2(src, dst)

def replace(src, dst):
    if dst.is_symlink() or dst.is_file():
        dst.unlink()
    elif dst.is_dir():
        shutil.rmtree(dst)
    if src.exists() or src.is_symlink():
        copy(src, dst)

parser = argparse.ArgumentParser()
parser.add_argument('action', choices=['plan','install','restore'])
parser.add_argument('backup', type=Path, nargs='?', default=Path.home()/'.local/state/novae-tweaks/profile-backup')
parser.add_argument('--profile', type=Path, default=Path(__file__).resolve().parent/'stage/profile')
parser.add_argument('--personal', action='store_true', help='also replace desktop preferences and install the dual-monitor NVIDIA settings')
args = parser.parse_args()
home = Path.home().resolve()
if os.geteuid() == 0 or (args.action != 'plan' and os.environ.get('HYPRLAND_INSTANCE_SIGNATURE')):
    parser.error('Run as your user from a TTY after logout (plan also works in Hyprland)')
backup = args.backup.resolve()
paths = full if args.personal else portable
source = args.profile.resolve()
merged = {}
if args.action == 'restore':
    manifest = json.loads((backup / 'manifest.json').read_text())
    paths = manifest['paths']
    if paths not in (portable, full) or not all(r in paths and os.path.lexists(backup / r) for r in manifest['saved']):
        parser.error('Invalid or incomplete backup')
    source = backup
elif not (home / '.config/hypr/variables.lua').is_file():
    parser.error('Install Novae dotfiles first')

for rel in paths:
    dest = home / rel
    if (backup.is_relative_to(dest.resolve()) or source.is_relative_to(dest.resolve())
            or dest.parent.resolve() != dest.parent):
        parser.error(f'Unsafe destination or symlinked parent: {dest}')
    if args.action == 'restore':
        continue
    src = source / rel
    if not src.exists():
        parser.error(f'Missing {src}. Complete the build and panel steps first.')
    action = 'replace' if os.path.lexists(dest) else 'create'
    if rel.startswith('.config/hypr/') and dest.is_file():
        stock = source.parent/'stock'/rel.removeprefix('.config/')
        if not stock.is_file() and rel != '.config/hypr/hyprland/glitchclose.lua':
            parser.error(f'Missing merge baseline: {stock}')
        if stock.is_file():
            result = subprocess.run(['git','merge-file','-p',dest,stock,src], capture_output=True)
            if result.returncode:
                parser.error(f'Cannot merge {dest}. Review it against {stock} before installing.')
            merged[rel] = result.stdout
            action = 'merge'
    if args.action == 'plan':
        print(f'{action:8} {dest}')

if args.action == 'plan':
    print('Backup:', backup)
    if backup.exists():
        parser.error('Choose a new backup directory')
    raise SystemExit
if args.action == 'install':
    if backup.exists():
        parser.error('Choose a new backup directory')
    backup.mkdir(mode=0o700, parents=True)
    saved = []
    for rel in paths:
        src = home / rel
        if os.path.lexists(src):
            copy(src, backup / rel)
            saved.append(rel)
    (backup / 'manifest.json').write_text(json.dumps(dict(paths=paths, saved=saved)))
for rel in paths:
    replace(source / rel, home / rel)
    if rel in merged:
        (home / rel).write_bytes(merged[rel])
print(args.action, 'OK', backup)
