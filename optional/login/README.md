# Live login screen

![Live login preview with a custom video](../../media/login.gif)

This optional greeter is for an existing **greetd** setup with a working greeter account and `/usr/bin/start-hyprland`. It does not switch display managers. Keep your current login setup if you use GDM or SDDM.

## Preview and install

Use Quickshell with `Quickshell.Services.Greetd`, Qt 6 Multimedia with H.264 playback, systemd user services, Cage, agreety, FFmpeg with libx264, jq and sudo. Install Material Symbols Rounded for the buttons. Rubik is optional.

Run these commands from the repository root as the desktop user who should be selected at sign-in. Replace the example path with a short local clip. Append a photo path to either command for an avatar. Otherwise the greeter shows your initial.

```bash
./optional/login/setup preview "$HOME/Videos/login.mp4"
./optional/login/setup install "$HOME/Videos/login.mp4"
```

Preview does not authenticate. Installation converts the clip to a silent H.264 loop at 30 fps, up to 1920 × 1080, and saves a still frame for fallback. Only copying the prepared files into `/etc/greetd/novae-live` needs sudo. Your username, clip, avatar and current Novae accent colours are visible before login and readable by local users. Choose media accordingly.

The default keyboard layout is US unless `XKB_DEFAULT_LAYOUT` is set. For two layouts and a custom avatar, use the same options when previewing and installing.

```bash
XKB_DEFAULT_LAYOUT=us,de XKB_DEFAULT_OPTIONS=grp:alt_shift_toggle \
  ./optional/login/setup install "$HOME/Videos/login.mp4" "$HOME/Pictures/avatar.png"
```

## Activate once

Keep a working TTY login available. Back up your config and edit it. If the backup already exists, keep it and choose another unused name.

```bash
sudo cp -an /etc/greetd/config.toml /etc/greetd/config.toml.before-novae
sudoedit /etc/greetd/config.toml
```

Change **only** the `command` in the existing `[default_session]` section. Keep its unprivileged `user` and your existing terminal settings.

```toml
command = "/etc/greetd/novae-live/launch"
```

Save your work and reboot. Restarting greetd during a desktop session can close that session. The account button opens agreety for text login. A failed graphical launch also falls back to agreety.

## Change the wallpaper

Repeat the install command with a new clip. Include your avatar and keyboard options again if you use them. The next login uses the new files. The screen has one shared background per machine. Changing desktop wallpapers does not replace it. The accent and its foreground colour follow the selected account’s Novae desktop palette automatically.

## Automatic accent updates

Already installed? Pull the latest changes and repeat the install command once. Keep your existing greetd command.

The installer enables a user path watcher and a one-shot service. They copy only `primary` and `onPrimary` from Novae’s scheme into `/var/lib/novae-live/<uid>/theme.json`. The greeter reads the latest colours on startup. Capture Guard’s temporary wallpaper is ignored. If no palette is available, the greeter uses the installation colours or lavender defaults.

To check the watcher or refresh the colours manually, run:

```bash
systemctl --user status novae-live-accent.path
systemctl --user start novae-live-accent.service
```

## Roll back

Disable the accent watcher as your desktop user.

```bash
systemctl --user disable --now novae-live-accent.path novae-live-accent.service
```

From a working TTY (for example Ctrl + Alt + F3), restore your saved configuration and reboot.

```bash
sudo cp -a /etc/greetd/config.toml.before-novae /etc/greetd/config.toml
```

The inactive files remain in `/etc/greetd/novae-live`. Remove your media there if you no longer want it on the machine.
