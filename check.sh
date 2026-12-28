#!/usr/bin/env bash
set -euo pipefail
systemctl --user is-enabled caelestia-shell.service
systemctl --user is-active caelestia-shell.service
systemctl --user is-active novae-repair.timer
test "$(systemctl --user show novae-repair.service -p Result --value)" = success
p="$HOME/.config/quickshell/caelestia"
test -z "$(find "$p" -xtype l -print -quit)"
/usr/bin/qs list --all | grep -F "Config path: $p/shell.qml"
grep -q 'visible: !root.titleCovered' "$p/modules/bar/HBar.qml"
grep -q 'root.layoutNotice ? Qt.alpha' "$p/modules/utilities/toasts/ToastItem.qml"
grep -q 'novae-melt-start' "$HOME/.config/hypr/hyprland/execs.lua"
test -x "$HOME/.local/bin/novae-melt-start"
hyprctl plugin list | grep 'Plugin 3LA-GlitchClose '
hyprctl getoption plugin:3la_glitch_close:duration | grep 'int: 580'
hyprctl getoption plugin:3la_glitch_close:close_at | grep 'float: 1\.0'
hyprctl configerrors
