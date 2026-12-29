#!/usr/bin/env bash
# Prepare a fresh, pinned checkout. System installation is a separate explicit step.
set -euo pipefail
cd "$(dirname "$0")"
stage=$(realpath -m "${1:-stage}")
if [[ $EUID == 0 || -e $stage || -L $stage ]]; then
    echo "Run as a normal user and choose a new directory: ./build.sh PATH" >&2
    exit 1
fi
for tool in git cmake ninja make g++ pkg-config python3 patch; do
    command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }
done
pkg-config --exists --print-errors Qt6Gui Qt6Core pixman-1 libdrm hyprland
name=$(git config user.name || true)
email=$(git config user.email || true)
if [[ -z $name || -z $email ]]; then
    echo 'Set git config user.name and git config user.email in this checkout for the local wallpaper commit.' >&2
    exit 1
fi
./prepare.sh "$stage"
git -C "$stage/shell" add -u
git -C "$stage/shell" add services/WallpaperFill.qml
git -C "$stage/shell" -c user.name="$name" -c user.email="$email" commit -m "Keep wallpaper controls and CaptureGuard integration"
# The pinned shell is based on v1.0.0. Fetching a commit by hash can omit tags.
cmake -S "$stage/shell" -B "$stage/shell/build" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/ -DDISTRIBUTOR=novae -DVERSION=1.0.0
cmake --build "$stage/shell/build" --parallel "${JOBS:-4}"
printf 'Built locally. Review the changes before running:\nsudo cmake --install %q\n' "$stage/shell/build"
