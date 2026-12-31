#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
root="$HOME/.local/share/novae-tweaks"
stock="${1:-$HOME/novae-dotfiles/hypr}"
mkdir -p "$root"/{stock/hyprland,patched,patches,saved} "$HOME/.config/systemd/user"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/hypr/hyprland"
for file in hyprland.lua hyprland/{execs,keybinds}.lua; do
    cp "$stock/$file" "$tmp/hypr/$file"
done
cp -r "$tmp/hypr/." "$root/stock/"
patch --batch --fuzz=0 -d "$tmp" -p1 <patches/hypr.patch
# Upgrade previously patched startup files without overwriting local edits.
for file in execs.lua glitchclose.lua; do
    rel=hyprland/$file
    live="$HOME/.config/hypr/$rel"
    if [[ -f "$root/patched/$rel" ]] && cmp -s "$root/patched/$rel" "$live" && ! cmp -s "$tmp/hypr/$rel" "$live"; then
        cp "$live" "$root/saved/$file.previous"
        install -m644 "$tmp/hypr/$rel" "$live"
    fi
done
cp -r "$tmp/hypr/." "$root/patched/"
# Upgrade the original unit only when the user has not edited it.
unit=.config/systemd/user/caelestia-shell.service
if cmp -s "$HOME/$unit" <(sed '/^Environment=QS_DISABLE_CRASH_HANDLER=1$/d' "home/$unit"); then
    install -m644 "home/$unit" "$HOME/$unit"
fi
cp panel.py repair.py "$root/"
# Keep the optional editor in the same patch that repair.py verifies.
overlay="$HOME/.config/quickshell/caelestia"
if [[ -f "$overlay/modules/background/DepthPage.qml" && -x "$HOME/.local/share/novae-depth/runtime/start" ]]; then
    python3 panel.py --depth --check
    { cat patches/panel.patch; printf '\n'; python3 optional/depth/overlay.py; } > "$tmp/panel.patch"
    cp "$tmp/panel.patch" "$root/patches/"
else
    cp patches/panel.patch "$root/patches/"
fi
install -Dm755 home/.local/bin/novae-melt-{start,build} -t "$HOME/.local/bin"
# Preserve this machine's settings outside the repository, with private permissions.
chmod 700 "$root/saved"
while read -r file; do
    [[ -f "$HOME/$file" ]] || continue
    install -D -m "$(stat -c %a "$HOME/$file")" "$HOME/$file" "$root/saved/$file"
done < <(
    find home -type f -printf '%P\n'
    printf '%s\n' .config/caelestia/captureguard.env .local/bin/captureguard.py .config/systemd/user/caelestia-captureguard.service \
        .local/lib/caelestia-fps/libqsg_fix.so
    (cd "$HOME"; find .local/src/3LA-Plugins/3LA-GlitchClose -maxdepth 1 -type f \
        \( -name '*.cpp' -o -name '*.hpp' -o -name Makefile \))
)
cp novae-repair.{service,timer} "$HOME/.config/systemd/user/"
systemctl --user daemon-reload
systemctl --user enable --now novae-repair.timer
systemctl --user start novae-repair.service
