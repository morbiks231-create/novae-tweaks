"""Check wallpaper transitions without touching the live desktop."""
import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
import queue
import subprocess

with patch.dict(os.environ, CAPTURE_WALLPAPER=__file__):
    import captureguard as guard


def cycle(separate):
    with TemporaryDirectory() as tmp:
        state = Path(tmp) / 'state.json'
        config = Path(tmp) / 'shell.json'
        config.write_text(json.dumps({'background': {'perScreenWallpapers': separate}}))
        screens = Path(tmp) / 'screens.json'
        screens.write_text('{"DP-1":"stale","HDMI-A-1":"stale"}')
        node = dict(type='PipeWire:Interface:Node', id=8,
                    info=dict(props={'node.name':'xdg-desktop-portal-hyprland',
                                     'node.description':'HDMI-A-1'}))
        target = 'HDMI-A-1' if separate else ''
        paths = {'': 'shared', 'DP-1': 'left', 'HDMI-A-1': 'right'}
        before = paths.copy()
        calls = []

        def ipc(action, *args):
            key = args[0] if action.endswith('For') else ''
            assert key == target
            if action.startswith('get'):
                return paths[key]
            calls.append(args[-1])
            if len(calls) == 2:
                raise subprocess.CalledProcessError(1, 'qs')
            if len(calls) == 3:
                assert json.loads(state.read_text())['previous'][key] == before[key]
            paths[key] = args[-1]

        def tick(self, timeout):
            raise queue.Empty

        with patch.multiple(guard, CONFIG=config, SCREENS_FILE=screens,
                            STATE=state, STATE_DIR=tmp, ipc=ipc, GONE_AFTER=0,
                            monitors=lambda: ['DP-1','HDMI-A-1']), \
             patch.object(guard.Watcher, 'start', lambda self: None), \
             patch.object(guard.queue, 'SimpleQueue', type('Events', (), {'get':tick})), \
             patch.object(guard, 'pw_objects', side_effect=[[node], [node], [], []]):
            try:
                guard.main()
            except StopIteration:
                pass
        assert paths == before and calls == [guard.MISA, before[target], before[target]]
        assert not json.loads(state.read_text())['previous']


if __name__ == '__main__':
    cycle(False)
    cycle(True)
    print('CaptureGuard checks passed')
