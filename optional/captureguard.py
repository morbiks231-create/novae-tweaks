#!/usr/bin/env python3
"""Swap the captured screen's wallpaper to Misa while a screen capture runs, restore after.

Event-driven only: pw-mon subscribes to the PipeWire registry and streams node add/remove
events; a matching event triggers an immediate pw-dump scan. No timers, no polling.
On capture start the screen's current wallpaper is saved, other screens are
pinned to their own entries (per-screen mode falls back to the shared wallpaper, which the
setFor below moves to Misa), and Misa is set on the captured screen via QS IPC. On capture
end the saved wallpaper is restored. Chain state in ~/.local/state/caelestia/captureguard.json
also pauses the QS wallpaper rotator.
"""
import json
import os
import queue
import re
import subprocess
import threading
import time

MISA = os.environ["CAPTURE_WALLPAPER"]
STATE_DIR = os.path.expanduser("~/.local/state/caelestia")
STATE = os.path.join(STATE_DIR, "captureguard.json")
SCREENS_FILE = os.path.join(STATE_DIR, "wallpaper-screens.json")
PATH_FILE = os.path.join(STATE_DIR, "wallpaper", "path.txt")
QS = ["qs", "-c", "caelestia", "ipc", "call", "wallpaper"]
GONE_AFTER = 0.4  # screencast absent this long -> capture over (renegotiation slack)


def log(*a):
    print("[captureguard]", *a, flush=True)


def ipc_set_for(screen, path):
    try:
        subprocess.run(QS + ["setFor", screen, path], capture_output=True, text=True, timeout=10)
    except Exception as e:
        log("ipc fail", screen, path, e)


def read_json(path, default):
    try:
        return json.load(open(path))
    except Exception:
        return default


def screen_paths():
    return read_json(SCREENS_FILE, {}) or {}


def current_for(screen):
    """What QS shows on a screen: its own entry, else the shared wallpaper."""
    own = screen_paths().get(screen)
    if own:
        return own
    try:
        return open(PATH_FILE).read().strip()
    except Exception:
        return ""


def monitors():
    try:
        out = subprocess.run(["hyprctl", "monitors", "-j"], capture_output=True, text=True, timeout=5)
        return [m["name"] for m in json.loads(out.stdout)]
    except Exception:
        return []


def pw_objects():
    try:
        out = subprocess.run(["pw-dump"], capture_output=True, text=True, timeout=5)
        return json.loads(out.stdout)
    except Exception as e:
        log("pw-dump fail", e)
        return []


def is_screencast(props):
    hay = " ".join(str(props.get(k, "")) for k in ("node.name", "media.name", "application.name", "node.description")).lower()
    if "screencast" in hay or "portal" in hay:
        return True
    return props.get("media.class") == "Stream/Output/Video" and "hyprland" in hay


def strings_of(obj):
    if isinstance(obj, dict):
        for v in obj.values():
            yield from strings_of(v)
    elif isinstance(obj, list):
        for v in obj:
            yield from strings_of(v)
    elif isinstance(obj, str):
        yield obj


def screen_of(node, objects, names):
    """Find the captured output: monitor name in the node's props, its ports, or its device."""
    candidates = list(strings_of(node.get("info", {})))
    dev_id = (node.get("info", {}).get("props", {}) or {}).get("device.id")
    if dev_id is not None:
        for o in objects:
            if o.get("id") == dev_id:
                candidates += list(strings_of(o.get("info", {})))
    for s in candidates:
        for n in names:
            if n in s:
                return n
    return None


def captured_screens(objects, names):
    """screen name -> screencast node ids. Unknown screen counts as all screens."""
    found = {}
    for o in objects:
        if not o.get("type", "").endswith("Node"):
            continue
        props = o.get("info", {}).get("props", {}) or {}
        if not is_screencast(props):
            continue
        scr = screen_of(o, objects, names)
        log("screencast node", o.get("id"), props.get("node.name"), "->", scr or "all",
            "| props:", json.dumps(props, ensure_ascii=False)[:400])
        for n in ([scr] if scr else names):
            found.setdefault(n, set()).add(o.get("id"))
    return found


def save_state(previous):
    # In-place write, no rename: QS's FileView watcher tracks this inode, and a rename
    # replacement leaves it watching a deleted file (the rotator never saw the hold).
    with open(STATE, "w") as f:
        json.dump({"active": list(previous), "previous": previous}, f, indent=2, ensure_ascii=False)


class Watcher:
    """pw-mon event stream -> scan requests. A scan is cheap (one pw-dump) and event-rate."""

    def __init__(self, events):
        self.events = events
        self.thread = None
        self.screencast_ids = set()

    def start(self):
        self.thread = threading.Thread(target=self._run, daemon=True)
        self.thread.start()

    def _run(self):
        while True:
            try:
                proc = subprocess.Popen(["pw-mon"], stdout=subprocess.PIPE, text=True, bufsize=1)
            except Exception as e:
                log("pw-mon spawn fail", e)
                time.sleep(2)
                continue
            log("pw-mon subscribed")
            removed = False
            for line in proc.stdout:
                low = line.lower()
                if "screencast" in low or "portal" in low:
                    self.events.put("scan")
                elif line.startswith("removed:"):
                    removed = True
                elif removed:
                    removed = False
                    m = re.match(r"\s*id:\s*(\d+)", line)
                    if m and int(m.group(1)) in self.screencast_ids:
                        self.events.put("scan")
            log("pw-mon exited, resubscribing")
            time.sleep(1)


def main():
    previous = read_json(STATE, {}).get("previous", {}) or {}
    last_seen = {s: time.monotonic() for s in previous}
    scheduled = set()
    save_state(previous)  # ensure the file exists before QS's rotator watcher attaches
    log("start, restored state:", previous)

    events = queue.SimpleQueue()
    watcher = Watcher(events)
    watcher.start()

    def reconcile():
        names = monitors()
        now = captured_screens(pw_objects(), names)
        watcher.screencast_ids = set().union(*now.values()) if now else set()
        t = time.monotonic()

        for scr in list(previous):
            if scr in now:
                last_seen[scr] = t
            elif t - last_seen.get(scr, t) >= GONE_AFTER:
                prev = previous.pop(scr)
                last_seen.pop(scr, None)
                log("capture ended on", scr, "restoring", prev)
                ipc_set_for(scr, prev)
                save_state(previous)
            elif scr not in scheduled:
                # Absent but within the slack window: in event-only mode no further scan is
                # guaranteed, so schedule the confirming one instead of waiting forever.
                scheduled.add(scr)

                def recheck(scr=scr):
                    scheduled.discard(scr)
                    events.put("scan")

                threading.Timer(GONE_AFTER - (t - last_seen.get(scr, t)) + 0.05, recheck).start()

        for scr in now:
            if scr in previous:
                last_seen[scr] = t
                continue
            prev = current_for(scr)
            if not prev or prev == MISA:
                continue  # nothing sane to restore to; leave as is
            # Pin screens without their own entry first: per-screen mode falls back to the
            # shared wallpaper, and set_for below moves the shared one to Misa.
            own = screen_paths()
            for other in names:
                if other != scr and other not in own:
                    ipc_set_for(other, current_for(other))
            previous[scr] = prev
            last_seen[scr] = t
            save_state(previous)  # hold first: pauses the rotator before the swap lands
            log("capture on", scr, "prev:", prev, "-> Misa")
            ipc_set_for(scr, MISA)

    reconcile()
    while True:
        events.get()  # blocks until pw-mon reports a relevant node event; no timer anywhere
        # Coalesce bursts: one scan covers events queued during it.
        time.sleep(0.05)
        while True:
            try:
                events.get_nowait()
            except queue.Empty:
                break
        reconcile()


if __name__ == "__main__":
    main()
