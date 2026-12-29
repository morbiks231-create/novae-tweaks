# Novae tweaks

A few changes I use with [Novae](https://github.com/novae-dots/shell) on Hyprland. Start with an existing Novae installation.

| I want to… | Start here |
| --- | --- |
| Fix the bar, tray or keyboard notification, or tune the music widget | [Panel only](#panel-only) · no sudo or compilation |
| Add the melting close effect, wallpaper controls and Qt helper | [Full install](INSTALL.md) · builds and replaces the system shell |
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

**For just a few fixes**, replace the last two commands with these. Pick any combination of `bar`, `tray`, `toast` and `visualiser`.

```bash
python3 panel.py --check --only tray visualiser
python3 panel.py --only tray visualiser
```

**Update or undo.** Only if you created the overlay with these steps, move it to an unused backup path with `mv -nT ~/.config/quickshell/caelestia ~/.config/quickshell/caelestia.previous`. Log back in to use stock Novae, or run `git pull --ff-only` in the checkout and repeat your chosen panel commands before logging back in. Keep any edits you made to the old overlay. Full installations use [automatic recovery](INSTALL.md#recovery) instead.

## Customisation

| Setting | Where to change it |
| --- | --- |
| Sensitivity, smoothing, colours and density | **Nexus → Panels → Widgets → Visualiser · Widget**. Play music to see the live preview. Wave mode has a line switch. Bar modes have a shape selector. |
| Widget defaults | **Reset** in the same section. All widget styles share `~/.config/caelestia/widget-spectrum.json`. The full-width equaliser keeps its own settings. |
| Close effect (full install) | Edit `duration` in milliseconds, `hold`, `strength` or `melt` in `~/.config/hypr/hyprland/glitchclose.lua`, then run `hyprctl reload`. The accent follows the current palette. |
| Wallpaper (full install) | Choose Fit, Crop or Stretch per file in **Nexus → Wallpaper and Style**. [CaptureGuard](INSTALL.md#optional-tools) can switch wallpapers during sharing. |
| Displays, keyboard and apps | The full installer keeps your preferences by default. [My hardware profile](INSTALL.md#personal-profile) is optional. |

## Screenshots

<img src="media/window-close.gif" alt="Slow-motion preview of the window close effect" width="460">

**Super + Q** holds the tile while the window melts away. The effect lasts 580 ms. The preview is slowed down. An app’s own close button can bypass the effect.

| Now playing | Keyboard layout |
| :--- | :--- |
| ![Before, during and after the media title appears on the bottom bar](media/panel-check.png) | ![Translucent English layout notification on a dark desktop](media/layout-check.png) |
| The active title yields its slot to the player and returns when the track banner closes. | The toast uses the current theme's surface colour. Only the background is translucent. |

Tray menus stay separate even when two apps share an icon ID. Screenshots use a Russian-language session.

<img src="media/widget-settings.png" width="480" alt="Desktop visualiser settings in Russian with a live waveform, sensitivity and smoothing sliders, and theme colours">

## Memory use

The [Qt helper](home/.local/lib/caelestia-fps/qsg_fix.cpp) adjusts animation timing on mixed-refresh displays. On Quickshell builds linked to jemalloc it also releases unused memory in the background. In a short two-display test with the same 4K video wallpaper, average Quickshell PSS fell from 1,488 to 1,242 MiB. Results vary with workload and allocator.

---

Based on [Novae](https://github.com/novae-dots) and [3LA-GlitchClose](https://github.com/ne0tt/3LA-Plugins). Upstream projects retain their respective licences. Personal media and compiled binaries are excluded.
