# Full install

This replaces the system Novae shell and installs user-level Hyprland changes. For QML fixes alone, use [panel only](README.md#panel-only).

**Before starting**

- Tested on Arch-based Linux with Hyprland 0.57.2, Qt 6, Quickshell and NVIDIA. Install the matching Novae CLI, dotfiles and shell build dependencies first. The [pinned revisions](prepare.sh) are the compatibility baseline.
- You also need Git, Bash, Python 3.10+, GNU patch, jq, flock, systemd, trash-cli, make, CMake, Ninja, GCC with C++26, pkg-config, Qt6Gui, Hyprland headers, pixman and libdrm.
- Back up the system shell or keep a working previous build. The profile backup covers user files only.
- **Trash cleanup runs at login.** `trash-empty -f 30` permanently removes items trashed more than 30 days ago without prompting. Review [the startup patch](patches/hypr.patch) before building if you want a different policy.

## Build

Clone the repository once. If you have it already, start in its root directory. Git needs a name and email for a local commit in the shell checkout. No push is involved.

```bash
git clone https://github.com/morbiks231-create/novae-tweaks.git
cd novae-tweaks
./build.sh
```

This creates `stage/`, checks the patches and builds the shell, plugin, helper and optional supervisor. Set `JOBS=2` for a smaller build footprint. To use local mirrors, set `SHELL_SRC`, `DOTS_SRC` and `PLUGIN_SRC`. The build refuses to reuse an existing directory. Keep `stage/shell` for Nexus and `stage/stock/hypr` for recovery.

## Install the shell

Review the build first. The first command below changes system files and may prune obsolete QML. Skip it if this exact patched shell is already installed. Stop if any command fails.

```bash
sudo cmake --install stage/shell/build
python3 panel.py stage/profile/.config/quickshell/caelestia
python3 profile.py plan
```

**Optional video wallpaper editor.** To include it, replace the `python3 panel.py` command above with the [Depth installation steps](optional/depth/README.md#install-the-editor) using the staging destination. Run `python3 profile.py plan` afterwards. The default install skips the editor and SAM.

The plan lists user files to create, replace or merge. The installer merges the three upstream Lua files with local changes and stops on conflicts. It replaces the user Quickshell overlay, the plugin directory, helper and launch scripts. Review existing edits before continuing.

### Personal profile

By default your Caelestia preferences and GPU settings stay in place. To use [my settings](home/.config/caelestia), add `--personal` to **both** `profile.py plan` and `profile.py install`. This replaces the keyboard layout, app defaults, widget layout and monitor configuration, and enables CUDA video decoding.

Only use this option after checking `hyprctl monitors`. The profile cycles DP-1 at 1920×1080, 144 Hz at login and places HDMI-A-1 to its right. Review `stage/profile/.config/caelestia/` and the `hwdec.conf` drop-in before installing.

## Apply from a TTY

Log out of Hyprland, sign in at a text console and return to this repository. Run as your normal user.

```bash
python3 profile.py install
systemctl --user daemon-reload
systemctl --user enable caelestia-shell.service
```

Keep the printed backup path. It defaults to `~/.local/state/novae-tweaks/profile-backup`. For another installation pass a fresh backup directory after `plan` and `install`, then use that same directory after `restore`. Existing backups are never reused.

Log back in. Set the Nexus repository path to the absolute path of `stage/shell` and make sure `~/.local/bin` is on your PATH.

## Recovery

Run from this checkout in Hyprland. Use the original **unmodified** dotfiles directory if you built elsewhere.

```bash
./enable.sh stage/stock/hypr
./check.sh
```

The timer checks locally at login and about every two minutes. It waits for pacman to finish. Use `systemctl --user list-timers novae-repair.timer` to check the schedule.

| Change | What recovery does |
| --- | --- |
| Hyprland update | Rebuilds GlitchClose when the binary, headers or sources change. Loads it only in a matching session. If the API changed, the plugin may need a source update. |
| Dotfiles update | Merges startup hooks and bindings. Conflicts stop the merge before writing. Backups go to `~/.local/state/novae-tweaks/backups`. |
| Novae update | Rebuilds the local QML overlay and restarts the shell when needed. A failed patch leaves the previous overlay in place. For persistent edits, change [panel.patch](patches/panel.patch) and rerun `enable.sh`. |
| Missing profile files | Restores missing files from `~/.local/share/novae-tweaks/saved`. Rerun `enable.sh` after customising to refresh this private snapshot. |

Keep the local wallpaper commit and use the Nexus merge updater. A package replacement or a hard reset can discard native changes. Resolve any Git conflicts before rebuilding.

## Maintenance

Use your original stock directory below. Older installations may use `~/novae-dotfiles/hypr` if it matches the pinned revision. Pull the changes and review the diff before applying them. If you customised the Qt helper, merge your changes first. The helper build replaces the installed source and library.

```bash
git pull --ff-only
./build-helper.sh
./enable.sh stage/stock/hypr
./check.sh
```

`enable.sh` updates the original shell service only if it is unchanged. If you customised the unit, keep `Restart=always` and add `Environment=QS_DISABLE_CRASH_HANDLER=1` under `[Service]` with `systemctl --user edit caelestia-shell.service`. This lets systemd reload the timing helper after a crash.

Log out and back in to load the rebuilt helper. These commands refresh the helper, recovery scripts and managed patches. Native shell changes require a fresh build. For a different build folder use `./build.sh /absolute/new/folder`, substitute that path for `stage` and pass `--profile /absolute/new/folder/profile` to plan and install.

## Troubleshooting

```bash
systemctl --user start novae-repair.service
journalctl --user -u novae-repair.service -b -n 40
hyprctl plugin list
hyprctl configerrors
python3 test_repair.py stage/stock/hypr
python3 test_install.py stage
```

The tests use disposable directories for a reset, unrelated upstream edits, a conflicting keybinding and QML recovery. Check the shell journal if a module was renamed. After a Qt upgrade, check the timing helper against the new Qt ABI. A newly installed Hyprland build is picked up at the next matching login.

## Optional tools

**CaptureGuard** starts with the Hyprland session. It uses pw-mon, pw-dump, stdbuf and Quickshell IPC. Shared wallpaper mode switches the whole desktop. In per-screen mode, a stream without an output name protects all connected screens. Supply an existing local image or video and keep the environment file private. Capture detection has latency and cannot guarantee that a frame stays hidden.

```bash
./optional/install-captureguard.sh "$HOME/Pictures/capture.png"
```

Replace the example path with your file. To change it later, edit `~/.config/caelestia/captureguard.env`. For an update or to apply that edit, run `./optional/install-captureguard.sh` without arguments. Check the log with `journalctl --user -u caelestia-captureguard.service -b -n 10`.

If recovery is enabled, run enable.sh again with the same stock directory to refresh the saved copies.

**Session supervisor.** Install the staged start-hyprland as /usr/local/bin/novae-start-hyprland. Create a separate copy of /usr/share/wayland-sessions/hyprland.desktop named novae-watchdog.desktop with Name=Novae Watchdog and Exec=/usr/local/bin/novae-start-hyprland. Keep the original login option available.

## Rollback

Disable recovery first. Stop CaptureGuard if enabled. If the shell service was previously disabled, disable it before restoring. Log out of Hyprland, return to the repository from a TTY and use the backup from installation.

```bash
systemctl --user disable --now novae-repair.timer
systemctl --user stop novae-repair.service
python3 profile.py restore
systemctl --user daemon-reload
```

Restoring replaces managed files with the backup. Save later edits first. Restore the system shell from a snapshot or reinstall its previous build. Optional tools, recovery snapshots and compiled caches are separate from the user profile backup.
