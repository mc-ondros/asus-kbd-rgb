#!/bin/sh
# Build an Arch Linux / CachyOS .pkg.tar.zst package and refresh .SRCINFO.
# Usage: scripts/build-arch.sh [version]
set -e
cd "$(dirname "$0")/.."

VER="${1:-1.0.0}"
WORK=/tmp/asus-kbd-rgb-arch
OUT_DIR="$PWD/dist"

rm -rf "$WORK"
mkdir -p "$WORK" "$OUT_DIR"

# Refresh .SRCINFO from packaging/aur/PKGBUILD
(cd packaging/aur && makepkg --printsrcinfo > .SRCINFO)

# Build using a local source tarball matching the PKGBUILD layout
mkdir -p "$WORK/asus-kbd-rgb-${VER}"
cp -a driver tools data scripts install.sh uninstall.sh LICENSE README.md \
    "$WORK/asus-kbd-rgb-${VER}/"
tar -C "$WORK" -czf "$WORK/asus-kbd-rgb-${VER}.tar.gz" "asus-kbd-rgb-${VER}"
cp packaging/aur/PKGBUILD packaging/aur/asus-kbd-rgb.install "$WORK/"

(cd "$WORK" && PKGDEST="$OUT_DIR" makepkg -f --noconfirm --skipchecksums)
rm -rf "$WORK"
ls -lh "$OUT_DIR"/*.pkg.tar.*
