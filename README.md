# Novae tweaks

A few changes I use with [Novae](https://github.com/novae-dots/shell) on Hyprland. I keep them here so I can reapply them after updates or a reinstall. Some settings are specific to my two monitors and NVIDIA card.

[Install](#install) · [Automatic recovery](#automatic-recovery) · [Troubleshooting](#troubleshooting) · [Rollback](#rollback)

## Screenshots

<img src="media/window-close.gif" alt="Slow-motion preview of the window close effect" width="460">

The close animation runs for 580 ms. The preview is slowed down.

| Now playing | Keyboard layout |
| :--- | :--- |
| ![Before, during and after the media title appears on the bottom bar](media/panel-check.png) | ![Translucent English layout notification on a dark desktop](media/layout-check.png) |
| The active title yields its slot to the player and returns when the track banner closes. | The toast uses the current theme's surface colour. Only the background is translucent. |

Captured on the secondary display in a Russian-language session. The notification was triggered through Caelestia IPC.

| Component | Behaviour |
| --- | --- |
| [GlitchClose](patches/melt.patch) | **Super + Q** holds the tile, distorts its snapshot and breaks it into staggered vertical fragments. The window's own close button can bypass the effect. Save prompts wait for the animation. |
| [Wallpaper controls](patches/wallpapers.patch) | Remember Fit, Crop or Stretch per file. Adjust texture caching and suspend rotation while CaptureGuard is active. |
| [Bar and toasts](patches/panel.patch) | Screen-specific title visibility and a keyboard toast that follows the palette. |
| [Session](home/.config/systemd/user) | Restart the shell on failure, wait for both outputs and use NVIDIA video decoding. |
| [Desktop profile](home/.config/caelestia) | Bottom bar, desktop widgets, US/RU on Alt + Shift, pointer settings and application defaults. |

## Desktop visualiser

Open **Nexus → Panels → Widgets** and scroll to **Visualiser · Widget**. Play some music to see the preview respond as you adjust sensitivity, smoothing, density, colours and the response curve. Choose **Theme** to follow the desktop palette.

Wave mode has a line switch. Bar modes let you choose rounded or square bars. All widget styles share these settings, independently of the full-width desktop equaliser. **Reset** restores just the widget defaults. The shell saves changes in `~/.config/caelestia/widget-spectrum.json`.

<img src="media/widget-settings.png" width="480" alt="Desktop visualiser settings in Russian with a live waveform, sensitivity and smoothing sliders, and theme colours">

Already using automatic recovery? Run `git pull --ff-only` in this checkout and repeat [step 4](#4--enable-recovery) with the same stock dotfiles to update the installed patch and recovery scripts.

## Shell memory and trash cleanup

The [Qt timing helper](home/.local/lib/caelestia-fps/qsg_fix.cpp) also tunes jemalloc for Quickshell. It limits the number of allocation arenas and releases unused pages in the background. This requires a Quickshell build that uses jemalloc. Wallpaper resolution, frame rates, widgets and effects keep their existing settings.

In a short test on my two displays with the same 4K video wallpaper, Quickshell averaged **1,488 MiB before and 1,242 MiB after** (about 245 MiB saved using unrounded figures). I measured proportional set size (PSS) from the process's `smaps_rollup`. Results depend on the workload and allocator. The test covered short-term RAM usage only.

**Automatic deletion at login.** The [Hyprland startup patch](patches/hypr.patch) runs `trash-empty -f 30` from `trash-cli`. It permanently deletes items trashed more than 30 days ago without asking for confirmation. This prevents a hidden prompt from waiting on the login terminal.

### Updating an existing installation

For an unmodified copy of the timing helper, run these commands in Bash from this checkout as your regular user. If you customised `qsg_fix.cpp`, merge your changes before compiling.

```bash
(set -e
git pull --ff-only
lib="$HOME/.local/lib/caelestia-fps"
src=home/.local/lib/caelestia-fps/qsg_fix.cpp
g++ -std=c++20 -shared -fPIC -O2 "$src" -o "$lib/libqsg_fix.so.new" \
    $(pkg-config --cflags --libs Qt6Gui Qt6Core) -ldl
install -m644 "$src" "$lib/qsg_fix.cpp"
mv "$lib/libqsg_fix.so.new" "$lib/libqsg_fix.so"
)
```

Repeat [step 4](#4--enable-recovery) with the same stock dotfiles to update the login hook and refresh the recovery snapshot. Log out and back in to load the rebuilt helper.

## Automatic recovery

The user timer checks the installation after login and roughly every two minutes. It runs locally without root access, a GitHub token or a network connection. It skips checks while pacman holds its database lock.

- **Hyprland upgrade.** The builder fingerprints the binary, version header and plugin sources. It compiles in a temporary directory and replaces the cached library only after a successful build. A running session keeps its existing plugin. A fresh session loads the build matching its commit, subject to the plugin's own API check. Incompatible headers or API changes may require a source port. The normal close binding remains available if the plugin is missing.
- **Dotfiles update.** A three-way merge restores the startup hook and shortcuts, retaining unrelated changes. A conflicting Lua edit stops that merge before writing. The original files are backed up under `~/.local/state/novae-tweaks/backups`.
- **Shell update.** The timer regenerates the local QML overlay from the installed shell and restarts Caelestia when those files change. A failed patch leaves the previous overlay in place. The overlay manages `shell.qml` and the files listed in [panel.patch](patches/panel.patch), including the widget controls. Edit the patch to keep local changes across repairs.
- **Wallpaper engine.** Native code must be in the build before installation. Keep the wallpaper patch as a local commit and update through **Nexus** using its merge-based updater. A conflicting upstream change requires manual resolution. Replacing the system shell from a package, resetting the checkout or using a fast-forward-only updater can bypass or block this step.
- **Personal files.** Enabling recovery snapshots the local profile, plugin sources and installed helper files under `~/.local/share/novae-tweaks/saved`. Missing files are restored. Existing personal settings are left alone. Re-run enable.sh after deliberate profile changes to refresh the snapshot. Keep it private.

## Install

> **Hardware-specific profile.** Tested on Arch-based Linux with Hyprland 0.57.2, Quickshell, Qt 6, Wayland and NVIDIA. Read [hardware notes](#hardware-notes) before applying the profile. Back up your system before replacing the system shell.

Install the matching Novae dotfiles, CLI and shell dependencies first. You also need Git, Bash, Python 3.10+, trash-cli, patch, jq, flock, systemd, make, CMake, Ninja, GCC with C++26, pkg-config, Qt6Gui, Hyprland development headers, pixman and libdrm.

### 1 · Stage a clean build

Run these commands as your normal user. The three upstream revisions are pinned in [prepare.sh](prepare.sh). The script builds the plugin, Qt timing helper and optional supervisor. It leaves your live profile untouched.

```bash
# Clone this repository using the Code button above, then enter the folder.
cd novae-tweaks
stage="$HOME/novae-build-$(date +%Y%m%d-%H%M%S)"
./prepare.sh "$stage"
echo "$stage"
```

Keep the printed path. Local Git mirrors can be supplied through SHELL_SRC, DOTS_SRC and PLUGIN_SRC. The tested baseline is [Novae Shell](https://github.com/novae-dots/shell/tree/80693f8a3012fd6c71a263655d4168ba18c9b407), [Novae Dotfiles](https://github.com/novae-dots/dotfiles/tree/10a1334eb36ecf858ea56f0095ff96980646e591) and [3LA-Plugins](https://github.com/ne0tt/3LA-Plugins/tree/3374a4638d0e3f9d1406f7f45fffc61207f6b266).

### 2 · Install the patched shell

Keep this checkout for Nexus. Set the Git identity for this checkout if you have no global identity. The commit stays local.

```bash
git -C "$stage/shell" add -u
git -C "$stage/shell" add services/WallpaperFill.qml
git -C "$stage/shell" commit -m "Keep wallpaper controls and CaptureGuard integration"
cmake -S "$stage/shell" -B "$stage/shell/build" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/ -DDISTRIBUTOR=novae
cmake --build "$stage/shell/build" --parallel 4
sudo cmake --install "$stage/shell/build"
python3 panel.py "$stage/profile/.config/quickshell/caelestia"
```

The panel script links unchanged modules to /etc/xdg/quickshell/caelestia. If you already have the matching patched shell, run just the panel command and keep your current shell checkout.

### Hardware notes

Run `hyprctl monitors` before logging out. The supplied profile cycles **DP-1 at 1920×1080, 144 Hz** during login to work around an NVIDIA modeset problem. HDMI-A-1 sits to the right. On different hardware adjust the staged hypr-user.lua, qs and caelestia-shell-run scripts and the hwdec.conf drop-in before installing. Review the idle and suspend timers in shell.json. The app defaults use Zen Browser via Flatpak, Dolphin, GNOME Text Editor and Resources.

### 3 · Apply from a TTY

Log out of Hyprland. In a TTY, sign in as your user, return to this repository and set stage to the path from step 1. Review the managed paths in [profile.py](profile.py). Installation backs them up first, including the entire local Quickshell overlay. Keep the backup outside this repository.

```bash
backup="$HOME/novae-backup-$(date +%Y%m%d-%H%M%S)"
echo "$backup"
python3 profile.py install "$backup" --profile "$stage/profile"
systemctl --user daemon-reload
systemctl --user enable caelestia-shell.service
```

After logging in, set the Nexus repository path to the absolute path of your patched shell checkout. Choose your own wallpaper and weather location. Ensure ~/.local/bin is on your PATH. The desktop locale is independent of this guide.

### 4 · Enable recovery

From the repository in a running Hyprland session, point the installer to the **unmodified** dotfiles from step 1. Existing installations can use ~/novae-dotfiles/hypr if it matches the pinned baseline.

```bash
./enable.sh "$stage/stock/hypr"
./check.sh
systemctl --user list-timers novae-repair.timer
```

## Troubleshooting

```bash
systemctl --user start novae-repair.service
journalctl --user -u novae-repair.service -b -n 40
hyprctl plugin list
hyprctl configerrors
python3 test_repair.py "$stage/stock/hypr"
```

The test uses disposable directories for a reset, unrelated upstream edits, a conflicting keybinding and QML recovery. Check the shell journal if a module was renamed. After a Qt upgrade, check the timing helper against the new Qt ABI. A newly installed Hyprland build is picked up at the next matching login.

## Optional tools

**CaptureGuard** starts with the Hyprland session. It uses pw-mon, pw-dump, stdbuf and Quickshell IPC. Shared wallpaper mode switches the whole desktop. In per-screen mode, a stream without an output name protects all connected screens. Supply an existing local image or video and keep the environment file private. Capture detection has latency and cannot guarantee that a frame stays hidden.

```bash
install -Dm755 optional/captureguard.py ~/.local/bin/captureguard.py
install -Dm644 optional/caelestia-captureguard.service ~/.config/systemd/user/caelestia-captureguard.service
umask 077
printf 'CAPTURE_WALLPAPER="%s"\n' "$HOME/Pictures/capture.png" > ~/.config/caelestia/captureguard.env
systemctl --user daemon-reload
test -f "$HOME/Pictures/capture.png" && systemctl --user enable --now caelestia-captureguard.service
```

For an existing installation, keep your configured wallpaper path. Replace the script and unit with the two install commands above, then run:

```bash
systemctl --user daemon-reload
systemctl --user reenable caelestia-captureguard.service
systemctl --user restart caelestia-captureguard.service
journalctl --user -u caelestia-captureguard.service -b -n 10
python3 optional/test_captureguard.py
```

If recovery is enabled, run enable.sh again with the same stock directory to refresh the saved copies.

**Session supervisor.** Install the staged start-hyprland as /usr/local/bin/novae-start-hyprland. Create a separate copy of /usr/share/wayland-sessions/hyprland.desktop named novae-watchdog.desktop with Name=Novae Watchdog and Exec=/usr/local/bin/novae-start-hyprland. Keep the original login option available.

## Rollback

Disable recovery first. Stop CaptureGuard if enabled. If the shell service was previously disabled, disable it before restoring. Log out of Hyprland, return to the repository from a TTY and set backup to the saved path.

```bash
systemctl --user disable --now novae-repair.timer
systemctl --user stop novae-repair.service
python3 profile.py restore "$backup"
systemctl --user daemon-reload
```

Restoring replaces managed files with the backup. Save later edits first. Restore the system shell from a snapshot or reinstall its previous build. Optional tools, recovery snapshots and compiled caches are separate from the user profile backup.

---

Based on [Novae](https://github.com/novae-dots) and [3LA-GlitchClose](https://github.com/ne0tt/3LA-Plugins). Upstream projects retain their respective licences. Personal media and compiled binaries are excluded.
