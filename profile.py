"""Back up and copy only the paths this profile owns. Run outside Hyprland."""
import argparse
from pathlib import Path
import shutil
import json
import os

paths = ['.config/hypr/hyprland.lua', '.config/hypr/hyprland/execs.lua',
         '.config/hypr/hyprland/keybinds.lua', '.config/hypr/hyprland/glitchclose.lua',
         '.config/quickshell/caelestia', '.local/src/3LA-Plugins/3LA-GlitchClose',
         '.local/lib/caelestia-fps', '.local/bin/caelestia-shell-run',
         '.local/bin/novae-melt-start', '.local/bin/novae-melt-build', '.local/bin/qs',
         '.config/systemd/user/caelestia-shell.service',
         '.config/systemd/user/caelestia-shell.service.d/hwdec.conf',
         '.config/systemd/user/caelestia-shell.service.d/killmode.conf']
paths += ['.config/caelestia/' + name for name in
          ('hypr-vars.lua','hypr-user.lua','config.json','shell.json','theme-hooks.sh')]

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
parser.add_argument('action', choices=['install','restore'])
parser.add_argument('backup', type=Path)
parser.add_argument('--profile', type=Path)
args = parser.parse_args()
home = Path.home().resolve()
if os.geteuid() == 0 or os.environ.get('HYPRLAND_INSTANCE_SIGNATURE'):
    parser.error('Run as your user from a TTY after logout')
backup = args.backup.resolve()
for rel in paths:
    dest = home / rel
    if backup.is_relative_to(dest.resolve()) or dest.parent.resolve() != dest.parent:
        parser.error(f'Unsafe destination or symlinked parent: {dest}')
if args.action == 'install':
    if not args.profile or not all((args.profile / rel).exists() for rel in paths):
        parser.error('Incomplete --profile, run prepare.sh and panel.py')
    if not (home / '.config/hypr/variables.lua').exists():
        parser.error('Install Novae dotfiles first')
    backup.mkdir(mode=0o700, parents=True)
    saved = []
    for rel in paths:
        src = home / rel
        if src.exists() or src.is_symlink():
            copy(src, backup / rel)
            saved.append(rel)
    (backup / 'manifest.json').write_text(json.dumps(dict(paths=paths, saved=saved)))
    source = args.profile
else:
    manifest = json.loads((backup / 'manifest.json').read_text())
    if manifest['paths'] != paths or not all(os.path.lexists(backup / r) for r in manifest['saved']):
        parser.error('Invalid or incomplete backup')
    source = backup
for rel in paths:
    replace(source / rel, home / rel)
print(args.action, 'OK', backup)
