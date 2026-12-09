#!/bin/sh
# Install hid-asus-lamparray (DKMS), the CLI/GUI tools, udev rule and desktop entries.
set -e
[ "$(id -u)" = 0 ] || { echo "Please run with sudo: sudo $0"; exit 1; }
cd "$(dirname "$0")"

NAME=hid-asus-lamparray
VER=$(sed -n 's/^PACKAGE_VERSION="\(.*\)"/\1/p' driver/dkms.conf)
SRC=/usr/src/$NAME-$VER

command -v dkms >/dev/null || { echo "dkms is required (e.g. pacman -S dkms / apt install dkms)"; exit 1; }

echo "==> Installing kernel module via DKMS"
dkms remove -m $NAME -v "$VER" --all >/dev/null 2>&1 || true
rm -rf "$SRC"
mkdir -p "$SRC"
cp driver/hid-asus-lamparray.c driver/Makefile driver/dkms.conf "$SRC/"
dkms install -m $NAME -v "$VER"
echo "$NAME" > /etc/modules-load.d/$NAME.conf

echo "==> Installing tools"
install -Dm755 tools/asus-kbd-rgb        /usr/local/bin/asus-kbd-rgb
install -Dm755 tools/asus-kbd-rgb-gui    /usr/local/bin/asus-kbd-rgb-gui
install -Dm755 tools/asus-kbd-rgb-state  /usr/local/bin/asus-kbd-rgb-state
install -Dm755 tools/asus-kbd-rgb-hotkey /usr/local/bin/asus-kbd-rgb-hotkey
install -Dm755 tools/asus-kbd-rgb-notify /usr/local/bin/asus-kbd-rgb-notify
install -Dm644 data/asus-kbd-rgb-gui.desktop     /usr/local/share/applications/asus-kbd-rgb-gui.desktop
install -Dm644 data/asus-kbd-rgb-gui.svg         /usr/local/share/icons/hicolor/scalable/apps/asus-kbd-rgb-gui.svg
install -Dm644 data/asus-kbd-rgb-restore.desktop /etc/xdg/autostart/asus-kbd-rgb-restore.desktop
install -Dm644 data/asus-kbd-rgb-notify.desktop  /etc/xdg/autostart/asus-kbd-rgb-notify.desktop
install -Dm644 data/99-asus-kbd-rgb.rules        /etc/udev/rules.d/99-asus-kbd-rgb.rules
install -Dm644 data/asus-kbd-rgb.service         /etc/systemd/system/asus-kbd-rgb.service
install -Dm644 data/asus-kbd-rgb-hotkey.service  /etc/systemd/system/asus-kbd-rgb-hotkey.service

install -dm775 -g users /var/lib/asus-kbd-rgb
if [ -f /var/lib/asus-kbd-rgb/hotkey.json ]; then
    chgrp users /var/lib/asus-kbd-rgb/hotkey.json
    chmod 664 /var/lib/asus-kbd-rgb/hotkey.json
fi

echo "==> Loading module"
udevadm control --reload
modprobe -r $NAME 2>/dev/null || true
modprobe $NAME
udevadm settle
systemctl daemon-reload
systemctl enable asus-kbd-rgb.service asus-kbd-rgb-hotkey.service >/dev/null 2>&1 || true
systemctl start asus-kbd-rgb.service >/dev/null 2>&1 || true
systemctl restart asus-kbd-rgb-hotkey.service >/dev/null 2>&1 || true

if [ -d /sys/class/leds/asus:rgb:kbd_backlight ]; then
    echo "Done: /sys/class/leds/asus:rgb:kbd_backlight is ready."
    echo "Open 'Keyboard RGB' from your app menu or run asus-kbd-rgb-gui."
else
    echo "Module installed but LED device not found; check: dmesg | grep -i lamparray"
fi
