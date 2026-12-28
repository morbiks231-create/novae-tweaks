#!/usr/bin/env python3
"""Temporarily switch Caelestia wallpaper during a PipeWire screencast."""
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
CONFIG = os.path.expanduser("~/.config/caelestia/shell.json")
QS = ["/usr/bin/qs", "-c", "caelestia", "ipc", "call", "wallpaper"]
GONE_AFTER = 0.4  # screencast absent this long -> capture over (renegotiation slack)


def log(*a):
    print("[captureguard]", *a, flush=True)


def ipc(action, *args):
    result = subprocess.run(QS + [action, *args], capture_output=True, text=True,
                            check=True, timeout=5)
    return result.stdout.strip()


def current_for(screen):
    return ipc("getFor", screen) if screen else ipc("get")


def ipc_set_for(screen, path):
    if screen:
        ipc("setFor", screen, path)
    else:
        ipc("set", path)


def read_json(path, default):
    try:
        return json.load(open(path))
    except Exception:
        return default


def monitors():
    # systemd can retain a missing or stale environment across compositor restarts.
    instances = json.loads(subprocess.check_output(["hyprctl", "-j", "instances"], timeout=5))
    if len(instances) == 1:
        os.environ.update(HYPRLAND_INSTANCE_SIGNATURE=instances[0]["instance"],
                          WAYLAND_DISPLAY=instances[0]["wl_socket"])
    result = subprocess.run(["hyprctl", "-j", "monitors"], capture_output=True,
                            text=True, check=True, timeout=5)
    return [m["name"] for m in json.loads(result.stdout)]


def pw_objects():
    result = subprocess.run(["pw-dump"], capture_output=True, text=True, timeout=5, check=True)
    return json.loads(result.stdout)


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
                proc = subprocess.Popen(["stdbuf", "-oL", "pw-mon"], stdout=subprocess.PIPE, text=True, bufsize=1)
            except Exception as e:
                log("pw-mon spawn fail", e)
                time.sleep(2)
                continue
            log("pw-mon subscribed")
            removed = False
            for line in proc.stdout:
                low = line.lower()
                if "screencast" in low or "portal" in low or "xdph-streaming" in low:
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
    os.makedirs(STATE_DIR, exist_ok=True)
    if not os.path.isfile(MISA):
        raise FileNotFoundError("CAPTURE_WALLPAPER must point to a local file")
    save_state(previous)
    events = queue.SimpleQueue()
    watcher = Watcher(events)
    watcher.start()
    absent = {}
    delay = 0
    while True:
        if delay != 0:
            try:
                events.get(timeout=delay)
                time.sleep(.05)
                while True:
                    events.get_nowait()
            except queue.Empty:
                pass
        delay = None
        try:
            objects = pw_objects()
            # A missing session or failed scan is not an end-of-capture event.
            names = monitors()
            if not names:
                raise RuntimeError("No monitors in this Hyprland session")
            now = captured_screens(objects, names)
            watcher.screencast_ids = set().union(*now.values())
            separate = read_json(CONFIG, {}).get("background", {}).get("perScreenWallpapers", False)
            targets = set(now) if separate else ({""} if now else set())
            # Sample every display before setFor changes the shared fallback.
            current = {scr: current_for(scr) for scr in targets}
            if separate and targets - previous.keys():
                own = read_json(SCREENS_FILE, {})
                for other in names:
                    if other not in targets and other not in own:
                        ipc_set_for(other, current_for(other))
            for scr, old in current.items():
                absent.pop(scr, None)
                if not old:
                    raise RuntimeError("Wallpaper not ready")
                if old == MISA:
                    continue
                if scr not in previous:
                    previous[scr] = old
                    save_state(previous)
                log("Switching", scr or "shared")
                ipc_set_for(scr, MISA)
            for scr in previous.keys() - targets:
                t = time.monotonic()
                if t - absent.setdefault(scr, t) < GONE_AFTER:
                    delay = GONE_AFTER + .05
                    continue
                log("Restoring", scr or "shared")
                ipc_set_for(scr, previous[scr])
                if current_for(scr) != previous[scr]:
                    delay = .6
                    continue
                del previous[scr], absent[scr]
                save_state(previous)
            if targets:
                delay = delay or 3  # Recover missed removals and shell restarts.
        except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as exc:
            log("Retrying:", exc)
            delay = 1


if __name__ == "__main__":
    main()
