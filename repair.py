#!/usr/bin/env python3
"""Reapply the user's deltas without replacing an updated upstream checkout."""
from pathlib import Path
import hashlib
import os
import shutil
import subprocess as sp
import sys
import tempfile
import time

HOME = Path.home()
ROOT = Path(__file__).resolve().parent
STATE = HOME / '.local/state/novae-tweaks'
PANEL = HOME / '.config/quickshell/caelestia'
BASE = Path('/etc/xdg/quickshell/caelestia')
LUA = ('hyprland.lua', 'hyprland/keybinds.lua', 'hyprland/execs.lua', 'hyprland/glitchclose.lua')


def replace(src, dst):
    dst.parent.mkdir(parents=True, exist_ok=True)
    if dst.is_symlink():
        raise RuntimeError(f'Refusing to replace symlink: {dst}')
    if dst.exists():
        backup = STATE / 'backups' / str(time.time_ns()) / dst.relative_to(HOME)
        backup.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(dst, backup)
    with tempfile.TemporaryDirectory(dir=dst.parent) as tmp:
        path = Path(tmp) / dst.name
        shutil.copy2(src, path)
        path.replace(dst)
    print('Restored', dst)


def hypr():
    config = HOME / '.config/hypr'
    changes = []
    with tempfile.TemporaryDirectory() as tmp:
        for rel in LUA:
            current = config / rel
            stock = ROOT / 'stock' / rel
            desired = ROOT / 'patched' / rel
            if not current.exists():
                changes.append((desired, current))
                continue
            if current.read_bytes() == desired.read_bytes() or not stock.exists():
                continue
            # Merge the patch with newer upstream code and unrelated user edits.
            merged = sp.check_output(['git', 'merge-file', '-p', current, stock, desired])
            if merged != current.read_bytes():
                result = Path(tmp) / current.name
                result.write_bytes(merged)
                changes.append((result, current))
        for src, dst in changes:
            replace(src, dst)
    if changes and os.environ.get('HYPRLAND_INSTANCE_SIGNATURE'):
        sp.run(['hyprctl', 'reload'], check=True)


def panel():
    patch = (ROOT / 'patches/panel.patch').read_text().splitlines()
    files = ['shell.qml'] + [line[6:] for line in patch if line.startswith('+++ b/')]
    upstream = ['shell.qml'] + [line[6:] for line in patch if line.startswith('--- a/')]
    sha = hashlib.sha256((ROOT / 'patches/panel.patch').read_bytes())
    for rel in upstream:
        sha.update((BASE / rel).read_bytes())
    stamp = STATE / 'panel.sha256'
    if stamp.exists() and all((PANEL / rel).is_file() for rel in files):
        for rel in files:
            sha.update((PANEL / rel).read_bytes())
        if (stamp.read_text() == sha.hexdigest()
                and all((PANEL / name).exists() for name in ('components','services','modules/notch'))):
            return
    PANEL.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=PANEL.parent) as tmp:
        stage = Path(tmp) / 'panel'
        sp.run([sys.executable, ROOT / 'panel.py', stage], check=True)
        changed = False
        for src in stage.rglob('*'):
            dst = PANEL / src.relative_to(stage)
            if src.is_symlink():
                if not os.path.lexists(dst):
                    dst.parent.mkdir(parents=True, exist_ok=True)
                    dst.symlink_to(src.readlink())
                    changed = True
            elif src.is_dir() and dst.is_symlink():
                # A newly managed subtree used to link directly to the system shell.
                if dst.readlink() != BASE / src.relative_to(stage):
                    raise RuntimeError(f"Unexpected overlay link: {dst}")
                dst.unlink()
                dst.mkdir()
                changed = True
            elif src.is_file() and (not dst.exists() or src.read_bytes() != dst.read_bytes()):
                replace(src, dst)
                changed = True
        sha = hashlib.sha256((ROOT / 'patches/panel.patch').read_bytes())
        for tree in (BASE, PANEL):
            for rel in (upstream if tree == BASE else files):
                sha.update((tree / rel).read_bytes())
        if changed:
            sp.run(['systemctl','--user','try-restart','caelestia-shell.service'], check=True)
        stamp.write_text(sha.hexdigest())


def missing():
    units = False
    for src in (ROOT / 'saved').rglob('*'):
        if src.is_file():
            dst = HOME / src.relative_to(ROOT / 'saved')
            if not os.path.lexists(dst):
                replace(src, dst)
                units |= 'systemd' in dst.parts
    if units:
        sp.run(['systemctl','--user','daemon-reload'], check=True)


def plugin():
    sp.run([HOME / '.local/bin/novae-melt-build'], check=True)
    if os.environ.get('HYPRLAND_INSTANCE_SIGNATURE'):
        sp.run([HOME / '.local/bin/novae-melt-start'], check=True)


if __name__ == '__main__':
    STATE.mkdir(parents=True, exist_ok=True, mode=0o700)
    if Path('/var/lib/pacman/db.lck').exists():
        sys.exit(0)
    failed = False
    for task in (missing, hypr, panel, plugin):
        try:
            task()
        except (OSError, RuntimeError, sp.CalledProcessError) as err:
            print(task.__name__, err, file=sys.stderr)
            failed = True
    sys.exit(int(failed))
