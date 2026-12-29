#!/usr/bin/env bash
# Build in the destination directory so a failed compile leaves the old library intact.
set -euo pipefail
lib=${1:-"$HOME/.local/lib/caelestia-fps"}
src="$(dirname "$0")/home/.local/lib/caelestia-fps/qsg_fix.cpp"
mkdir -p "$lib"
tmp=$(mktemp -d "$lib/.build.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
cp "$src" "$tmp/qsg_fix.cpp"
pkg-config --exists --print-errors Qt6Gui Qt6Core
g++ -std=c++20 -shared -fPIC -O2 "$tmp/qsg_fix.cpp" -o "$tmp/libqsg_fix.so" $(pkg-config --cflags --libs Qt6Gui Qt6Core) -ldl
mv "$tmp/qsg_fix.cpp" "$lib/"
mv "$tmp/libqsg_fix.so" "$lib/"
