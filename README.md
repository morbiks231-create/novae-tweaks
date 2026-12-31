# Novae tweaks

A few changes I use with [Novae](https://github.com/novae-dots/shell) on Hyprland. Start with an existing Novae installation.

## Depth editor for video wallpapers

**Works with moving video wallpapers.** Pick a subject on one frame and track it through the clip. As the video plays, the subject passes in front of your clock, visualiser or any widget you choose. Still images work too.

![A frame from a video wallpaper with the foreground in front of the desktop clock](media/depth/video-wallpaper.jpg)

[Install the editor](optional/depth/README.md#install-the-editor) · [First video mask](optional/depth/README.md#first-video-mask) · [Optional SAM 2.1 download](optional/depth/README.md#optional-sam-21-small)

**No model download by default.** The smart brush, lasso, optical flow, layers and effects work without PyTorch. The desktop reuses saved masks during playback.

| Select and track a moving subject | Animate a layer on the timeline |
| :--- | :--- |
| [![Smart brush, frame controls and local mask edits](media/depth/mask.jpg)](media/depth/mask.jpg) | [![Separate parameter tracks and a Bézier curve in the video editor](media/depth/curves.jpg)](media/depth/curves.jpg) |

In simple mode, stack outlines, glow, shadows and colour effects. In advanced mode, keyframe position, size, rotation, opacity and effects. [See the layer and effects controls](optional/depth/README.md#layers-and-effects).

## Installation options

| I want to… | Start here |
| --- | --- |
| Put widgets behind moving subjects in my video wallpapers | [Depth editor](optional/depth/README.md) · optional add-on for the wallpaper-enabled shell |
| Fix launcher search, the bar, tray or keyboard notification, or tune the music widget | [Panel only](#panel-only) · no sudo or compilation |
| Add the melting close effect, wallpaper controls, gestures and mixed-refresh support | [Full install](INSTALL.md) · builds and replaces the system shell |
| Keep the desktop dark while accents follow the wallpaper | [Dark mode with wallpaper accents](#dark-mode-with-wallpaper-accents) · works with stock Novae |
| Use my own video at sign-in | [Optional login screen](#optional-login-screen) · requires greetd |
| Adjust an installed tweak | [Customisation](#customisation) |
| Update, troubleshoot or undo the full install | [Maintenance](INSTALL.md#maintenance) |

## Panel only

Requires Git, Python 3.10+, GNU patch and the Novae shell in `/etc/xdg/quickshell/caelestia`. Run as your regular user.

```bash
git clone https://github.com/morbiks231-create/novae-tweaks.git
cd novae-tweaks
python3 panel.py --check
python3 panel.py
```

The check tries the patch against your installed files in a temporary folder. If it fails, stop and check the reported module. The last command creates `~/.config/quickshell/caelestia` and refuses to overwrite an existing folder or link. Log out and back in to load it.

**For just a few fixes**, replace the last two commands with these. Pick any combination of `bar`, `tray`, `toast`, `launcher` and `visualiser`. The launcher fix waits for the search results to finish updating before selecting the first row. This avoids changing the selection while Qt is still moving list items.

```bash
python3 panel.py --check --only launcher tray
python3 panel.py --only launcher tray
```

**Update or undo.** Only if you created the overlay with these steps, move it to an unused backup path with `mv -nT ~/.config/quickshell/caelestia ~/.config/quickshell/caelestia.previous`. Log back in to use stock Novae, or run `git pull --ff-only` in the checkout and repeat your chosen panel commands before logging back in. Keep any edits you made to the old overlay. Full installations use [automatic recovery](INSTALL.md#recovery) instead.

## Dark mode with wallpaper accents

In **Nexus → Services**, turn **Smart scheme mode** off and leave **Smart scheme flavour** on. Then run these commands once in your desktop session.

```bash
caelestia scheme set -n dynamic
caelestia scheme set -m dark
```

Bright wallpapers now keep dark panels. The accent still comes from each wallpaper. If a specific wallpaper still switches to light mode, clear its **Light** override in **Wallpaper and Style** or set it to **Dark**.

The [personal profile](home/.config/caelestia/config.json) includes both switches. Run the commands above to select the active scheme and mode. The default installer leaves your preferences alone. To restore automatic light and dark switching, turn **Smart scheme mode** back on.

## Customisation

| Setting | Where to change it |
| --- | --- |
| Sensitivity, smoothing, colours and density | **Nexus → Panels → Widgets → Visualiser · Widget**. Play music to see the live preview. Wave mode has a line switch. Bar modes have a shape selector. |
| Widget defaults | **Reset** in the same section. All widget styles share `~/.config/caelestia/widget-spectrum.json`. The full-width equaliser keeps its own settings. |
| Close effect (full install) | Edit `duration` in milliseconds, `hold`, `strength` or `melt` in `~/.config/hypr/hyprland/glitchclose.lua`, then run `hyprctl reload`. The accent follows the current palette. |
| Wallpaper (full install) | Choose Fit, Crop or Stretch per file in **Nexus → Wallpaper and Style**. [CaptureGuard](INSTALL.md#optional-tools) can switch wallpapers during sharing. |
| Touchpad (full install) | With the default Novae gestures, swipe up or down with four fingers to open or close the overview. Swipe down with five to sleep. An explicit `gestureFingersMore` in `~/.config/caelestia/hypr-vars.lua` takes priority. |
| Displays, keyboard and apps | The full installer keeps your preferences by default. [My hardware profile](INSTALL.md#personal-profile) is optional. |

## Optional login screen

![Novae sign-in with a looping cherry blossom video and lavender accents](media/login.gif)

The login accent follows your desktop wallpaper. The video stays fixed until you choose another one.

A Quickshell greeter for **greetd + Hyprland**. It loops one silent video, focuses the password field immediately and shows the clock, date and account. Press Enter to sign in. Both the panel and full installs leave your login screen alone.

Preview your own clip from the repository root. Close the preview with your usual window shortcut. The password field is disabled in preview.

```bash
./optional/login/setup preview "$HOME/Videos/login.mp4"
```

[Install, change the video or roll back](optional/login/README.md). The GIF shows a demo account. Bring your own video and optional avatar.

## Screenshots

<img src="media/window-close.gif" alt="Slow-motion preview of the window close effect" width="460">

**Super + Q** holds the tile while the window melts away. The effect lasts 580 ms. The preview is slowed down. An app’s own close button can bypass the effect.

| Now playing | Keyboard layout |
| :--- | :--- |
| ![Before, during and after the media title appears on the bottom bar](media/panel-check.png) | ![Translucent English layout notification on a dark desktop](media/layout-check.png) |
| The active title yields its slot to the player and returns when the track banner closes. | The toast uses the current theme's surface colour. Only the background is translucent. |

Tray menus stay separate even when two apps share an icon ID. Screenshots use a Russian-language session.

<img src="media/widget-settings.png" width="480" alt="Desktop visualiser settings in Russian with a live waveform, sensitivity and smoothing sliders, and theme colours">

## Mixed-refresh displays and memory

The full install uses the [Qt helper](home/.local/lib/caelestia-fps/qsg_fix.cpp) to time animations against the fastest display. On my 60 Hz HDMI and 144 Hz DisplayPort setup, a Qt timer test went from 62.5 to 142.9 ticks per second. Actual frame rates depend on the workload.

After a crash, systemd restarts Quickshell through the same launcher so it loads the helper again. This disables Quickshell’s built-in crash dialog for this service. Check the logs with `journalctl --user -u caelestia-shell.service -b`.

On Quickshell builds linked to jemalloc the helper also releases unused memory in the background. In a short two-display test with the same 4K video wallpaper, average Quickshell PSS fell from 1,488 to 1,242 MiB. Results vary with workload and allocator.

---

Based on [Novae](https://github.com/novae-dots) and [3LA-GlitchClose](https://github.com/ne0tt/3LA-Plugins). Upstream projects retain their respective licences. The original login video and compiled binaries are excluded.
