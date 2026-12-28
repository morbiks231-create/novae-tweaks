#!/usr/bin/env bash
# Stage the complete profile outside HOME's active config. No sudo.
set -euo pipefail
root=$(cd "$(dirname "$0")" && pwd)
out=$(realpath -m "${1:?Specify a new build directory}")
mkdir "$out"
checkout() {
    local name=$1 repo=$2 rev=$3
    git init -q "$out/$name"
    git -C "$out/$name" fetch -q --update-shallow "$repo" "$rev"
    git -C "$out/$name" checkout -q --detach FETCH_HEAD
    test "$(git -C "$out/$name" rev-parse HEAD)" = "$rev"
}
checkout shell "${SHELL_SRC:-https://github.com/novae-dots/shell.git}" 80693f8a3012fd6c71a263655d4168ba18c9b407
git -C "$out/shell" remote add origin https://github.com/novae-dots/shell.git
git -C "$out/shell" switch -q -c main
checkout dots "${DOTS_SRC:-https://github.com/novae-dots/dotfiles.git}" 10a1334eb36ecf858ea56f0095ff96980646e591
checkout plugins "${PLUGIN_SRC:-https://github.com/ne0tt/3LA-Plugins.git}" 3374a4638d0e3f9d1406f7f45fffc61207f6b266
git -C "$out/shell" apply "$root/patches/wallpapers.patch"
git -C "$out/shell" apply --check "$root/patches/panel.patch"
mkdir "$out/stock"
cp -a "$out/dots/hypr" "$out/stock/"
git -C "$out/dots" apply "$root/patches/hypr.patch"
git -C "$out/plugins" apply "$root/patches/melt.patch"
cp -a "$root/home" "$out/profile"
p="$out/profile"
cp -a "$out/dots/hypr" "$p/.config/"
mkdir -p "$p/.local/src/3LA-Plugins"
cp -a "$out/plugins/3LA-GlitchClose" "$p/.local/src/3LA-Plugins/"
make -C "$p/.local/src/3LA-Plugins/3LA-GlitchClose"
lib="$p/.local/lib/caelestia-fps"
g++ -std=c++20 -shared -fPIC -O2 "$lib/qsg_fix.cpp" -o "$lib/libqsg_fix.so" $(pkg-config --cflags --libs Qt6Gui Qt6Core) -ldl
g++ -std=c++20 -O2 -pthread "$root/optional/start-hyprland.cpp" -o "$out/start-hyprland"
echo "Ready: $out"
