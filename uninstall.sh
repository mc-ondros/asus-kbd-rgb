#!/bin/sh
# Remove everything installed by install.sh
[ "$(id -u)" = 0 ] || { echo "Please run with sudo: sudo $0"; exit 1; }
cd "$(dirname "$0")"
NAME=hid-asus-lamparray
VER=$(sed -n 's/^PACKAGE_VERSION="\(.*\)"/\1/p' driver/dkms.conf)
systemctl disable --now asus-kbd-rgb-hotkey.service 2>/dev/null || true
systemctl disable --now asus-kbd-rgb.service 2>/dev/null || true
modprobe -r $NAME 2>/dev/null
dkms remove -m $NAME -v "$VER" --all 2>/dev/null
rm -rf /usr/src/$NAME-"$VER" /etc/modules-load.d/$NAME.conf \
       /usr/local/bin/asus-kbd-rgb /usr/local/bin/asus-kbd-rgb-gui \
       /usr/local/bin/asus-kbd-rgb-state \
       /usr/local/bin/asus-kbd-rgb-hotkey \
       /usr/local/bin/asus-kbd-rgb-notify \
       /usr/local/share/applications/asus-kbd-rgb-gui.desktop \
       /usr/local/share/icons/hicolor/scalable/apps/asus-kbd-rgb-gui.svg \
       /etc/xdg/autostart/asus-kbd-rgb-restore.desktop \
       /etc/xdg/autostart/asus-kbd-rgb-notify.desktop \
       /etc/udev/rules.d/99-asus-kbd-rgb.rules \
       /etc/systemd/system/asus-kbd-rgb.service \
       /etc/systemd/system/asus-kbd-rgb-hotkey.service \
       /var/lib/asus-kbd-rgb
systemctl daemon-reload 2>/dev/null || true
udevadm control --reload
echo "Uninstalled."
