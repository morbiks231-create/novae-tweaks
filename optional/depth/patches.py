"""Incremental editing of existing frame packs. No whole-video inference."""
import tempfile
import uuid
import zlib
from pathlib import Path
import cv2 as cv
import numpy as np
import detail


def bounds(i, count, radius, actions):
    if radius >= 0:
        return max(0, i-radius), min(count-1, i+radius)
    lo, hi = 0, count-1
    for action in actions:
        if action.get('single'):
            continue
        k = action['i']
        if k < i:
            lo = max(lo, k+1)
        if k > i:
            hi = min(hi, k-1)
    return lo, hi


def changed_groups(old, new):
    # A change in one prompt only invalidates its own reference frame.
    def group(actions):
        result = {}
        for a in actions:
            result.setdefault((a['i'], bool(a.get('single'))), []).append(a)
        return result
    before, after = group(old), group(new)
    if before.keys()-after.keys():
        raise ValueError('Удалена опорная разметка. Выберите «Пересчитать всё».')
    for key in sorted(after):
        prev, group = before.get(key, []), after[key]
        if prev == group:
            continue
        extra = group[len(prev):] if group[:len(prev)] == prev else group
        semantic = any(p['tool'] in ('add','sub','box') for p in extra)
        if not semantic and group[:len(prev)] != prev:
            raise ValueError('Изменена старая разметка. Выберите «Пересчитать всё».')
        yield key, group if semantic else extra, semantic


def edit_seed(session, frame, items, semantic, original):
    image = session.frame(frame)
    if semantic:
        # Keep additions and removals separate so unchanged pixels are never
        # replaced by a newly segmented version of the entire character.
        after = session.edits(frame, image, items, original.copy())
        add = np.where(after > original, after, 0).astype(np.uint8)
        remove = np.where(after < original, 255-after, 0).astype(np.uint8)
    else:
        # Evaluate the ordered strokes on both extremes. This captures paint
        # followed by erase (and vice versa), even on an already solid pixel.
        add = session.edits(frame, image, items, np.zeros_like(original))
        remove = 255-session.edits(frame, image, items, np.full_like(original,255))
    return cv.merge([add, remove])


def apply(session, source, folder, i, seed, lo, hi, fixed, erase, pack, send):
    tracker = detail.Follow(session.frame(i), seed)
    origin = tracker.x, tracker.y
    pos = origin
    offsets = [0]
    missed = []
    output = session.folder / (uuid.uuid4().hex+'.bin')
    room = session.history.reserve()
    original = source['offsets']

    def charge(cost):
        nonlocal room
        room -= cost
        if room < 0:
            raise ValueError('Недостаточно места для правки. Исходная маска сохранена.')

    def raw(j):
        incoming.seek(original[j])
        size = original[j+1]-original[j]
        buf = incoming.read(size)
        if len(buf) != size:
            raise ValueError('Ошибка чтения кадра маски')
        return buf

    def patch_frame(j, image):
        nonlocal pos
        data = raw(j)
        if fixed or j == i:
            patch, pos = tracker.alpha, origin
        else:
            patch, pos = tracker.project(image, pos)
        if patch is None:
            missed.append(j+1)
            return data
        a = np.frombuffer(zlib.decompress(data[4:]), np.uint8).reshape(session.h, session.w).copy()
        x,y = pos
        h,w = patch.shape[:2]
        roi = a[y:y+h, x:x+w]
        saved = roi.copy()
        detail.merge(a, patch, pos, erase)
        return data if np.array_equal(saved, roi) else pack(a)

    try:
        with (folder/source['pack']).open('rb') as incoming, output.open('xb') as out, \
                tempfile.TemporaryDirectory(dir=session.folder) as temp:
            # Backward propagation starts at the same seed as forward movement.
            # Static edits bypass both the motion estimator and the video decoder.
            if not fixed:
                for end in range(i, lo, -6):
                    batch = [(j,session.frame(j)) for j in range(max(lo,end-6),end)]
                    for j,image in reversed(batch):
                        data = patch_frame(j,image)
                        charge(len(data)+4096)
                        (Path(temp)/str(j)).write_bytes(data)
                    send(progress=i-batch[0][0],status='Переношу правку назад')
                    del batch
            status = 'Переношу на месте' if fixed else 'Переношу правку'
            for j in range(session.n):
                if not lo <= j <= hi:
                    data = raw(j)
                elif not fixed and j < i:
                    piece = Path(temp)/str(j)
                    data = piece.read_bytes()
                    piece.unlink()
                    room += len(data)+4096
                else:
                    data = patch_frame(j, None if fixed else session.frame(j))
                charge(len(data))
                out.write(data)
                offsets.append(out.tell())
                if j%10 == 0:
                    send(progress=j+1,status=status)
    except Exception:
        output.unlink(missing_ok=True)
        raise
    return dict(source, pack=output.name, offsets=offsets), missed
