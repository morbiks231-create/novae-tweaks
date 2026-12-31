"""One recoverable, unpublished result per wallpaper. The session lock serializes changes."""
import json
import os
import zlib
from versions import identity, validate


class Drafts:
    def __init__(self, session, root):
        self.session = session
        self.path = root / 'drafts' / session.key
        self.index = self.path / 'current.json'

    def base(self):
        return identity(self.session.saved) if self.session.saved else None

    def prune(self, keep=None):
        # Only our own immutable, UUID-named links. Retry cleanup on next open.
        for f in self.path.glob('[0-9a-f]' * 32 + '.bin'):
            if f.name != keep:
                try:
                    f.unlink(missing_ok=True)
                except OSError:
                    pass

    def commit(self, meta, missed=()):
        s = self.session
        source = validate(meta, s.folder, s.ident, True)
        record = dict(base=self.base(), mask=meta, missed=missed)
        data = json.dumps(record, ensure_ascii=False).encode()
        if s.history.reserve(len(data)*2 + 32768) < len(data)*2 + 32768:
            raise ValueError('Не хватает места для черновика. Предыдущая маска сохранена.')
        self.path.mkdir(exist_ok=True, parents=True)
        preview = s.folder / (meta['pack'] + '.json')
        preview.write_text(json.dumps(meta, ensure_ascii=False))
        target = self.path / meta['pack']
        pending = s.folder / 'pending.json'
        with pending.open('wb') as stream:
            stream.write(data)
            stream.flush()
            os.fsync(stream.fileno())
        os.link(source, target)
        try:
            os.replace(pending, self.index)
        except Exception:
            target.unlink(missing_ok=True)
            raise
        old = s.draft
        s.draft = meta
        s.last_actions = meta['actions']
        self.prune(meta['pack'])
        if old:
            for suffix in ('', '.json'):
                try:
                    (s.folder/(old['pack'] + suffix)).unlink(missing_ok=True)
                except OSError:
                    pass
        return str(preview)

    def recover(self):
        s = self.session
        if not self.index.exists():
            self.prune()
            return {}
        try:
            record = json.loads(self.index.read_text())
            meta = record['mask']
            if record['base'] != self.base():
                return {}
            source = validate(meta, self.path, s.ident, True)
            manifest = s.folder / (meta['pack'] + '.json')
            manifest.write_text(json.dumps(meta, ensure_ascii=False))
            os.link(source, s.folder / meta['pack'])
        except (KeyError, OSError, TypeError, ValueError, zlib.error, IndexError):
            return dict(status='Не удалось восстановить черновик. Исходная маска сохранена.')
        self.prune(meta['pack'])
        s.draft = meta
        s.last_actions = meta['actions']
        s.opts = {k:meta.get(k, v) for k,v in s.opts.items()}
        return dict(draft=str(manifest), missed=record.get('missed', []),
                    status='Черновик восстановлен')

    def discard(self):
        self.index.unlink(missing_ok=True)
        self.prune()
