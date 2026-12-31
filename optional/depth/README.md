# Depth for video wallpapers

**The mask follows the subject through the video.** A widget can disappear behind moving hair and reappear as the subject shifts. The editor uses the wallpaper’s frame timestamps to select the matching mask. It also works with a single image.

[![Foreground crossing a desktop clock during video playback](../../media/depth/video-wallpaper.jpg)](../../media/depth/video-wallpaper.jpg)

The editor is an optional part of [Novae tweaks](../../README.md). It uses the Novae desktop editor in Quickshell. The screenshots show its Russian interface. The demo wallpaper, user settings, masks, neural network weights and caches are excluded.

## Install the editor

Use the wallpaper-enabled Novae shell from the [full installation guide](../../INSTALL.md#install-the-shell) on Arch Linux with Hyprland. The editor needs the patched video player and `WallpaperFill.qml`. A stock panel-only installation may lack these. Run the compatibility check against the installed system shell before changing your user overlay.

Install the build and runtime tools if missing. The file picker uses GNOME Files with Zenity as a fallback.

```bash
sudo pacman -S --needed git base-devel python python-gobject uv ffmpeg qt6-base qt6-declarative qt6-multimedia qt6-shadertools nautilus zenity
```

From the repository root, as your **regular user**:

```bash
python3 panel.py --depth --check
./optional/depth/setup install
./optional/depth/setup test
```

The installer builds the Qt plugin and shaders locally. It creates a private Python 3.12 environment with NumPy and headless OpenCV. **This step downloads no AI weights or PyTorch packages.** The tests use small synthetic images and video.

Choose **one** destination:

- **During a full install**, use `python3 panel.py --depth stage/profile/.config/quickshell/caelestia` in place of the ordinary panel step. Continue with `python3 profile.py plan` and the rest of the [full install](../../INSTALL.md#install-the-shell). The recovery setup includes Depth when it detects the editor in your installed overlay.
- **With the patched shell already installed and no existing user overlay**, run `python3 panel.py --depth`. The new overlay loads at the next login.
- **With an existing overlay**, first generate a separate preview with `python3 panel.py --depth "$HOME/novae-depth-preview"`. Compare it with `~/.config/quickshell/caelestia` and save any local edits. For a managed installation, use the staged full-install route and refresh [recovery](../../INSTALL.md#recovery). For an unmanaged overlay, move the old directory to an unused backup location before installing the preview in its place. Keep the backup for rollback.

The panel tool refuses to overwrite an existing destination. The editor needs the full panel overlay, so `--depth` and `--only` cannot be combined. If the check fails, leave the active overlay in place and verify your shell revision against [prepare.sh](../../prepare.sh).

## First video mask

1. Set a video as your wallpaper. Right-click the desktop, open the editor and select **Глубина → Маска** (Depth → Mask).
2. Pick a clear frame. Use **Умная кисть** (smart brush) on the foreground or **Умное лассо** (smart lasso) around it. Lower the tolerance to exclude nearby background colours. Use the pencil and eraser for exact edits. Zoom in with the wheel.
3. Select **Проследить движение** (Track motion). Without the optional model, the editor transfers the selection using CPU optical flow. Check fast motion and occlusions on several frames.
4. Open **Виджеты** (Widgets). Choose widgets by type or individually, even if several instances share a type. Select **Применить** (Apply) to publish the result for this wallpaper.

[![Mask overlay on a video frame with tracking options](../../media/depth/mask.jpg)](../../media/depth/mask.jpg)

**Corrections.** Choose **Деталь** (Detail) to add or subtract a small area. Transfer it to one frame, ±15 frames, the interval between anchors or the entire clip. Use **На месте** (Fixed position) for stationary pixels. Normal edits reuse the existing mask. **Весь объект → Пересчитать всё** rebuilds the mask from the reference frames. Separate detail corrections may need to be reapplied.

**Drafts.** You can switch to Widgets while tracking runs. The last completed draft reopens automatically for the same source and active mask. Closing the entire desktop editor interrupts an unfinished run. A draft stays separate from the live wallpaper until you apply it. Use **История** (History) for side-by-side comparisons, naming, pinning and rollback.

## Layers and effects

Add a photo, transparent PNG, GIF or video in **Слои** (Layers). Drag it on the canvas. Move it above or below the subject in the layer list. Media files are referenced by their original paths, so keep them available.

| Layer order and transforms | Effects on the selected layer |
| :--- | :--- |
| [![Two media layers and the foreground in the layer list](../../media/depth/layers.jpg)](../../media/depth/layers.jpg) | [![Outline and light controls with editable numeric values](../../media/depth/effects.jpg)](../../media/depth/effects.jpg) |

**Простой** (Simple) applies styles across the clip. Combine presets, tune the sliders or enter numbers, then choose the shell accent, a HEX colour or the wallpaper eyedropper.

**Расширенный** (Advanced) adds separate parameter tracks. Click a diamond, move to another frame and change the value. Open **Кривая** (Curve) to adjust the transition.

[![Video timeline with separate effect tracks and an editable Bézier curve](../../media/depth/curves.jpg)](../../media/depth/curves.jpg)

## Optional SAM 2.1 Small

Skip this section to keep the manual tools and CPU optical flow only. To add point and box selection and SAM video tracking, install **one** local backend from the repository root. You need Git, curl and a recent `uv` with `--torch-backend` support.

**CPU** — no NVIDIA driver required.

```bash
./optional/depth/setup model cpu
```

**NVIDIA** — requires a driver compatible with the CUDA 13.0 PyTorch build. This is the larger download.

```bash
./optional/depth/setup model cuda
```

The script fetches [Meta’s SAM 2 source](https://github.com/facebookresearch/sam2/tree/2b90b9f5ceec907a1c18123530e92e794ad901a4) and the [SAM 2.1 Small checkpoint](https://dl.fbaipublicfiles.com/segment_anything_2/092824/sam2.1_hiera_small.pt), verifies the revision and checkpoint SHA-256, then tests loading the model. The checkpoint is about **184 MB**. PyTorch, torchvision and CUDA libraries can take several additional gigabytes. Allow extra temporary disk space during setup. [SAM 2 licence](https://github.com/facebookresearch/sam2/blob/2b90b9f5ceec907a1c18123530e92e794ad901a4/LICENSE).

Reopen Depth. Use a box or positive and negative points on a reference frame, then select **SAM 2** for tracking. The editor can fall back to CPU when GPU memory is low. Saved masks play without inference. Processing stays on the machine.

To remove the model or switch backends, finish any running job and leave the Depth page. Run the following command and optionally install the other backend.

```bash
./optional/depth/setup remove-model
```

This removes the managed SAM source, weights and Python packages. Existing masks, drafts, history and the base editor remain. Rebuilding an old mask from SAM prompts requires reinstalling the model.

## Storage and rollback

The runtime lives under `~/.local/share/novae-depth/`. Its `data/`, `drafts/` and `history/` directories are local. The editor budgets 12 GB for its runtime, model, masks and caches. When space runs low, it can prune old unpinned versions. Active, pinned and backup versions are protected.

For an unmanaged overlay, restore your previous overlay from backup. For a full install, use the [profile rollback instructions](../../INSTALL.md#rollback). Removing the overlay leaves your mask data on disk.
