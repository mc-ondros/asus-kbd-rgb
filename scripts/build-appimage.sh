#!/bin/sh
# Build a standalone x86_64 AppImage for the GUI and CLI.
# Usage: scripts/build-appimage.sh [version]
set -e
cd "$(dirname "$0")/.."

VER="${1:-$(git describe --tags --always 2>/dev/null || echo 1.0.0)}"
ARCH=x86_64
APPDIR=/tmp/asus-kbd-rgb.AppDir
OUT_DIR="$PWD/dist"
OUT="$OUT_DIR/asus-kbd-rgb-${VER}-${ARCH}.AppImage"

# Find or download appimagetool
if command -v appimagetool >/dev/null 2>&1; then
    TOOL=$(command -v appimagetool)
elif [ -x /tmp/squashfs-root/AppRun ]; then
    TOOL=/tmp/squashfs-root/AppRun
else
    echo "==> Downloading appimagetool"
    curl -fsSL -o /tmp/appimagetool \
        https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage
    chmod +x /tmp/appimagetool
    (cd /tmp && /tmp/appimagetool --appimage-extract >/dev/null)
    TOOL=/tmp/squashfs-root/AppRun
fi

rm -rf "$APPDIR"
mkdir -p "$APPDIR/usr/bin" \
         "$APPDIR/usr/share/applications" \
         "$APPDIR/usr/share/icons/hicolor/scalable/apps" \
         "$OUT_DIR"

install -Dm755 tools/asus-kbd-rgb-gui "$APPDIR/usr/bin/asus-kbd-rgb-gui"
install -Dm755 tools/asus-kbd-rgb     "$APPDIR/usr/bin/asus-kbd-rgb"
install -Dm644 data/asus-kbd-rgb-gui.svg "$APPDIR/usr/share/icons/hicolor/scalable/apps/asus-kbd-rgb-gui.svg"
rsvg-convert -w 256 -h 256 data/asus-kbd-rgb-gui.svg -o "$APPDIR/asus-kbd-rgb-gui.png"
install -Dm644 "$APPDIR/asus-kbd-rgb-gui.png" "$APPDIR/usr/share/icons/hicolor/256x256/apps/asus-kbd-rgb-gui.png"

sed 's/^Icon=.*/Icon=asus-kbd-rgb-gui/' data/asus-kbd-rgb-gui.desktop \
    > "$APPDIR/asus-kbd-rgb-gui.desktop"
cp "$APPDIR/asus-kbd-rgb-gui.desktop" \
   "$APPDIR/usr/share/applications/asus-kbd-rgb-gui.desktop"

cat > "$APPDIR/AppRun" <<'EOF'
#!/bin/sh
HERE=$(dirname "$(readlink -f "$0")")
case "$(basename "$0")::$1" in
    asus-kbd-rgb::*|*::--cli)
        [ "$1" = "--cli" ] && shift
        exec python3 "$HERE/usr/bin/asus-kbd-rgb" "$@"
        ;;
    *)
        exec python3 "$HERE/usr/bin/asus-kbd-rgb-gui" "$@"
        ;;
esac
EOF
chmod +x "$APPDIR/AppRun"

desktop-file-validate "$APPDIR/asus-kbd-rgb-gui.desktop"
ARCH=$ARCH "$TOOL" --no-appstream "$APPDIR" "$OUT"
rm -rf "$APPDIR"
echo "Built: $OUT"
