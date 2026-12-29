"""Exercise both install modes in a temporary HOME using the staged build."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

stage = Path(sys.argv[1] if len(sys.argv) > 1 else 'stage').resolve()
profile = stage/'profile'
with tempfile.TemporaryDirectory() as tmp:
    home = Path(tmp)
    env = dict(os.environ, HOME=tmp, HYPRLAND_INSTANCE_SIGNATURE='')

    def run(script, *args, fail=False):
        result = subprocess.run([sys.executable, script, *args], env=env, capture_output=True, text=True)
        assert (result.returncode != 0) == fail, result.stdout + result.stderr
        return result.stdout

    panel = home/'.config/quickshell/caelestia'
    run('panel.py', '--check')
    assert not panel.exists()
    run('panel.py', '--only', 'launcher')
    launcher = panel/'modules/launcher/AppList.qml'
    assert 'Qt.callLater(selectFirst)' in launcher.read_text()
    assert (panel/'modules/bar').is_symlink()
    panel.rename(home/'launcher-only')
    run('panel.py', '--only', 'tray')
    assert launcher.parent.is_symlink()
    tray = 'modules/bar/popouts/Content.qml'
    patched = (panel/tray).read_text()
    assert 'visibleTrayItems.indexOf(modelData)' in patched
    upstream = (Path('/etc/xdg/quickshell/caelestia')/tray).read_text()
    if 'name: modelData ?' in upstream:
        assert 'name: modelData ?' in patched
    assert (panel/'modules/bar/HBar.qml').is_symlink()
    run('panel.py', fail=True)
    shutil.copytree(stage/'stock/hypr', home/'.config/hypr')
    prefs = home/'.config/caelestia/hypr-user.lua'
    prefs.parent.mkdir()
    prefs.write_text('-- local desktop')
    keys = home/'.config/hypr/hyprland/keybinds.lua'
    keys.write_text('-- local binding\n' + keys.read_text())
    original = keys.read_bytes()
    for mode in ('portable', 'personal'):
        backup = home/mode
        options = ['--profile',profile] + (['--personal'] if mode == 'personal' else [])
        plan = run('profile.py','plan',backup,*options)
        assert ('hwdec.conf' in plan) == (mode == 'personal')
        assert not backup.exists()
        run('profile.py','install',backup,*options)
        assert (prefs.read_text() == '-- local desktop') == (mode == 'portable')
        unit = home/'.config/systemd/user/caelestia-shell.service'
        assert 'Environment=QS_DISABLE_CRASH_HANDLER=1' in unit.read_text()
        assert 'vars.gestureFingersMore = 5' in (home/'.config/hypr/hyprland.lua').read_text()
        assert keys.read_text().startswith('-- local binding') and 'glitchclose.close' in keys.read_text()
        run('profile.py','install',backup,*options,fail=True)
        run('profile.py','restore',backup)
        assert keys.read_bytes() == original and prefs.read_text() == '-- local desktop'
        assert (panel/'modules/bar/HBar.qml').is_symlink()
    keys.write_text(keys.read_text().replace('hl.dsp.window.close()', 'customClose()'))
    run('profile.py','install',home/'conflict','--profile',profile,fail=True)
    assert not (home/'conflict').exists()
print('Install and rollback checks passed')
