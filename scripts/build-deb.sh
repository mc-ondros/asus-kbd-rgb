#!/bin/sh
# Build a Debian/Ubuntu .deb package (DKMS + CLI + GTK4 GUI + systemd service).
# Uses standard tar + ar so it works even on non-Debian hosts.
# Usage: scripts/build-deb.sh [version]
set -e
cd "$(dirname "$0")/.."

VER="${1:-1.0.0}"
DKMS_VER=$(sed -n 's/^PACKAGE_VERSION="\(.*\)"/\1/p' driver/dkms.conf)
WORK=/tmp/asus-kbd-rgb-deb
OUT_DIR="$PWD/dist"
OUT="$OUT_DIR/asus-kbd-rgb_${VER}_all.deb"

rm -rf "$WORK"
mkdir -p "$WORK/data" "$WORK/ctrl" "$OUT_DIR"

# Payload
install -dm755 "$WORK/data/usr/src/hid-asus-lamparray-${DKMS_VER}"
install -Dm644 driver/hid-asus-lamparray.c driver/Makefile driver/dkms.conf \
    "$WORK/data/usr/src/hid-asus-lamparray-${DKMS_VER}/"

install -dm755 "$WORK/data/etc/modules-load.d"
echo "hid-asus-lamparray" > "$WORK/data/etc/modules-load.d/hid-asus-lamparray.conf"

install -Dm755 tools/asus-kbd-rgb        "$WORK/data/usr/bin/asus-kbd-rgb"
install -Dm755 tools/asus-kbd-rgb-gui    "$WORK/data/usr/bin/asus-kbd-rgb-gui"
install -Dm755 tools/asus-kbd-rgb-state  "$WORK/data/usr/bin/asus-kbd-rgb-state"
install -Dm755 tools/asus-kbd-rgb-hotkey "$WORK/data/usr/bin/asus-kbd-rgb-hotkey"
install -Dm755 tools/asus-kbd-rgb-notify "$WORK/data/usr/bin/asus-kbd-rgb-notify"

install -Dm644 data/asus-kbd-rgb-gui.desktop \
    "$WORK/data/usr/share/applications/asus-kbd-rgb-gui.desktop"
install -Dm644 data/asus-kbd-rgb-gui.svg \
    "$WORK/data/usr/share/icons/hicolor/scalable/apps/asus-kbd-rgb-gui.svg"
install -Dm644 data/asus-kbd-rgb-restore.desktop \
    "$WORK/data/etc/xdg/autostart/asus-kbd-rgb-restore.desktop"
install -Dm644 data/asus-kbd-rgb-notify.desktop \
    "$WORK/data/etc/xdg/autostart/asus-kbd-rgb-notify.desktop"
install -Dm644 data/99-asus-kbd-rgb.rules \
    "$WORK/data/lib/udev/rules.d/99-asus-kbd-rgb.rules"
sed 's|/usr/local/bin/|/usr/bin/|g' data/asus-kbd-rgb.service | \
    install -Dm644 /dev/stdin "$WORK/data/lib/systemd/system/asus-kbd-rgb.service"
sed 's|/usr/local/bin/|/usr/bin/|g' data/asus-kbd-rgb-hotkey.service | \
    install -Dm644 /dev/stdin "$WORK/data/lib/systemd/system/asus-kbd-rgb-hotkey.service"

SIZE=$(du -sk "$WORK/data" | awk '{print $1}')
cat > "$WORK/ctrl/control" <<EOF
Package: asus-kbd-rgb
Version: ${VER}
Section: utils
Priority: optional
Architecture: all
Installed-Size: ${SIZE}
Depends: dkms, python3, python3-gi, gir1.2-gtk-4.0
Maintainer: mc-ondros <popandrei2005ab@gmail.com>
Homepage: https://github.com/mc-ondros/asus-kbd-rgb
Description: RGB keyboard backlight driver, CLI and GUI for ASUS Vivobook
 Linux kernel driver (hid-asus-lamparray via DKMS), CLI, and GTK 4 GUI
 for the RGB keyboard backlight of ASUS Vivobook laptops using the
 ITE5570 (0B05:5570) HID LampArray controller.
EOF

cat > "$WORK/ctrl/postinst" <<EOF
#!/bin/sh
set -e
if [ "\$1" = configure ]; then
    dkms add -m hid-asus-lamparray -v "${DKMS_VER}" >/dev/null 2>&1 || true
    dkms build -m hid-asus-lamparray -v "${DKMS_VER}" || true
    dkms install -m hid-asus-lamparray -v "${DKMS_VER}" || true
    udevadm control --reload >/dev/null 2>&1 || true
    modprobe hid-asus-lamparray >/dev/null 2>&1 || true
    udevadm settle >/dev/null 2>&1 || true
    systemctl daemon-reload >/dev/null 2>&1 || true
    install -dm775 -g users /var/lib/asus-kbd-rgb
    systemctl enable --now asus-kbd-rgb.service asus-kbd-rgb-hotkey.service >/dev/null 2>&1 || true
fi
EOF

cat > "$WORK/ctrl/prerm" <<EOF
#!/bin/sh
set -e
if [ "\$1" = remove ] || [ "\$1" = purge ]; then
    systemctl disable --now asus-kbd-rgb-hotkey.service asus-kbd-rgb.service >/dev/null 2>&1 || true
    modprobe -r hid_asus_lamparray >/dev/null 2>&1 || true
    dkms remove -m hid-asus-lamparray -v "${DKMS_VER}" --all >/dev/null 2>&1 || true
fi
EOF

chmod 755 "$WORK/ctrl/postinst" "$WORK/ctrl/prerm"
printf "2.0\n" > "$WORK/debian-binary"

(cd "$WORK/ctrl" && tar --numeric-owner --owner=0 --group=0 -czf "$WORK/control.tar.gz" .)
(cd "$WORK/data" && tar --numeric-owner --owner=0 --group=0 -czf "$WORK/data.tar.gz" .)
rm -f "$OUT"
(cd "$WORK" && ar r "$OUT" debian-binary control.tar.gz data.tar.gz >/dev/null 2>&1)
rm -rf "$WORK"
echo "Built: $OUT"
