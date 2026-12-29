"""Run the restore logic against disposable files, never the user's live session."""
import os
from pathlib import Path
import shutil
import subprocess as sp
import tempfile
from unittest.mock import patch
import repair as r


def check(stock):
    with tempfile.TemporaryDirectory() as t:
        root = Path(t)
        r.HOME = root/'home'
        r.STATE = root/'state'
        r.ROOT = root/'bundle'
        r.PANEL = r.HOME/'.config/quickshell/caelestia'
        r.STATE.mkdir()
        r.ROOT.mkdir()
        shutil.copy('panel.py', r.ROOT)
        shutil.copytree('patches', r.ROOT/'patches')
        cfg = r.HOME/'.config/hypr'
        for name in r.LUA[:-1]:
            for dest in (cfg,r.ROOT/'stock',root/'hypr'):
                (dest/name).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy(stock/name,dest/name)
        sp.run(['patch','-s','-p1','-d',root,'-i',Path('patches/hypr.patch').resolve()],check=True)
        (root/'hypr').rename(r.ROOT/'patched')
        keys = cfg/'hyprland/keybinds.lua'
        keys.write_text('-- new upstream binding\n'+keys.read_text())
        r.hypr()
        assert 'hl.exec_cmd("trash-empty -f 30")' in (cfg/'hyprland/execs.lua').read_text()
        # A fresh compositor parses Lua before the plugin registers its keys.
        if shutil.which('Hyprland'):
            cold = sp.run(['Hyprland', '--verify-config', '-c', cfg/'hyprland/glitchclose.lua'],
                          capture_output=True, text=True)
            assert cold.returncode == 0 and 'config ok' in cold.stdout + cold.stderr, cold.stdout + cold.stderr
        assert keys.read_text().startswith('-- new upstream') and 'glitchclose.close' in keys.read_text()
        r.hypr()
        assert keys.read_text().count('glitchclose.close') == 1
        keys.write_text((stock/'hyprland/keybinds.lua').read_text().replace(
            'create_bind(vars.kbCloseWindow, hl.dsp.window.close())','-- conflicting upstream close'))
        before = keys.read_bytes()
        try:
            r.hypr()
        except sp.CalledProcessError:
            assert keys.read_bytes() == before
        else:
            raise AssertionError('Conflict was not detected')
        if r.BASE.exists():
            real_run = sp.run
            def safe_run(args, **kwargs):
                if args[0] == 'systemctl':
                    return
                return real_run(args, **kwargs)
            with patch.object(sp,'run',safe_run):
                r.panel()
                launcher = r.PANEL/'modules/launcher'
                shutil.rmtree(launcher)
                launcher.symlink_to(r.BASE/'modules/launcher')
                bar = r.PANEL/'modules/bar/HBar.qml'
                shutil.copy(r.BASE/'modules/bar/HBar.qml', bar)
                view = r.PANEL/"modules/background/widgets/SpectrumView.qml"
                view.unlink()
                r.panel()
                assert 'Qt.callLater(selectFirst)' in (launcher/'AppList.qml').read_text()
                assert 'titleCovered' in bar.read_text()
                assert 'maskSource: clipShape' in view.read_text()
                assert 'layoutNotice' in (r.PANEL/'modules/utilities/toasts/ToastItem.qml').read_text()
        print('Recovery checks passed')


if __name__ == '__main__':
    import sys
    with patch.dict(os.environ, {'HYPRLAND_INSTANCE_SIGNATURE':''}):
        check(Path(sys.argv[1]).resolve())
