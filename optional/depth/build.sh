#!/bin/bash
set -eu
cd "$(dirname "$0")"
out="${DEPTH_BUILD:?Use ./setup install}"
mkdir -p "$out/native"
/usr/lib/qt6/moc $(pkg-config --cflags-only-I Qt6Quick Qt6Multimedia) native/depth.cpp -o "$out/depth.moc"
g++ -std=c++20 -O2 -fPIC -shared -I"$out" native/depth.cpp $(pkg-config --cflags --libs Qt6Multimedia Qt6Quick) -o "$out/plugin.tmp"
mv "$out/plugin.tmp" "$out/native/libdepth.so"
printf 'plugin depth\n' > "$out/native/qmldir"
/usr/lib/qt6/bin/qsb --qt6 -o "$out/cut.frag.qsb" native/cut.frag
/usr/lib/qt6/bin/qsb --qt6 -o "$out/portrait.frag.qsb" native/portrait.frag
cp native/Mask.qml "$out/"
