#!/usr/bin/env bash
set -euo pipefail
if [[ $EUID == 0 || $# -gt 1 ]]; then
    echo "Run as your user: $0 [wallpaper]" >&2
    exit 1
fi
for tool in pw-mon pw-dump stdbuf systemctl; do
    command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }
done
src=$(dirname "$0")
config="$HOME/.config/caelestia/captureguard.env"
if [[ $# == 1 ]]; then
    file=$(realpath -e -- "$1")
    [[ -f $file && -r $file ]] || { echo "Cannot read $file" >&2; exit 1; }
    if [[ $file == *$'\n'* || $file == *$'\r'* ]]; then
        echo "Choose a path without line breaks" >&2
        exit 1
    fi
    mkdir -p "$(dirname "$config")"
    # Preserve existing settings, including hand-edited environment files.
    if [[ -e $config || -L $config ]]; then
        echo "Already configured. Edit $config and rerun without arguments." >&2
        exit 1
    fi
    (umask 077; set -C; printf 'CAPTURE_WALLPAPER="%s"\n' "$(printf %s "$file" | sed 's/[\\"]/\\&/g')" > "$config")
elif [[ ! -s $config ]]; then
    echo "First install requires an image or video path." >&2
    exit 1
fi
unit=caelestia-captureguard.service
install -Dm755 "$src/captureguard.py" "$HOME/.local/bin/captureguard.py"
install -Dm644 "$src/$unit" "$HOME/.config/systemd/user/$unit"
systemctl --user daemon-reload
systemctl --user reenable "$unit"
systemctl --user restart "$unit"
systemctl --user is-active "$unit"
