"""Ask GNOME Files for local layers. Return a single JSON record to Quickshell."""
import json
import os
from pathlib import Path
import subprocess
from gi.repository import Gio, GLib


def choose():
    directory = GLib.get_user_special_dir(GLib.UserDirectory.DIRECTORY_PICTURES)
    folder = Path(directory or Path.home())
    if not folder.is_dir():
        folder = Path.home()
    options = {
        'multiple': GLib.Variant('b', True),
        'directory': GLib.Variant('b', False),
        'accept_label': GLib.Variant('s', 'Добавить'),
        'current_folder': GLib.Variant('ay', os.fsencode(folder) + b'\0'),
        'filters': GLib.Variant('a(sa(us))', [
            ('Изображения и видео', [(1, 'image/*'), (1, 'video/*')]),
            ('Все файлы', [(0, '*')])]),
    }
    try:
        bus = Gio.bus_get_sync(Gio.BusType.SESSION)
        request = '/org/freedesktop/portal/desktop/request/novae/layers_' + str(os.getpid())
        response, result = bus.call_sync(
            'org.gnome.Nautilus', '/org/freedesktop/portal/desktop',
            'org.freedesktop.impl.portal.FileChooser', 'OpenFile',
            GLib.Variant('(osssa{sv})', (request, 'org.quickshell.Novae', '', 'Добавить слои', options)),
            GLib.VariantType.new('(ua{sv})'), Gio.DBusCallFlags.NONE, 2147483647, None
        ).unpack()
        if response == 0:
            return result.get('uris', [])
        if response == 1:
            return []
    except GLib.Error:
        pass
    # GTK fallback on installations without Nautilus' FileChooser interface.
    result = subprocess.run(['zenity', '--file-selection', '--multiple', '--separator=\n',
                             '--title=Добавить слои', '--filename=' + str(folder) + '/'],
                            stdout=subprocess.PIPE, text=True)
    if result.returncode not in (0, 1):
        raise OSError('File chooser unavailable')
    return [Path(p).as_uri() for p in result.stdout.splitlines() if p]


def media(uris):
    urls, errors = [], []
    for uri in uris:
        source = Gio.File.new_for_uri(uri)
        path = source.get_path()
        if path and os.path.isfile(path) and os.access(path, os.R_OK):
            urls.append(Path(path).as_uri())
        else:
            errors.append(source.get_basename() or uri)
    return dict(urls=urls, errors=errors)


if __name__ == '__main__':
    try:
        print(json.dumps(media(choose())))
    except (OSError, ValueError, GLib.Error):
        print(json.dumps({'error': 'Не удалось открыть «Файлы»'}))
