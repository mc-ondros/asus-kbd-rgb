#!/bin/sh
# Collect LampArray diagnostics into diag.txt (attach it to bug reports).
# Usage: sudo scripts/diagnose.sh
cd "$(dirname "$0")/.."
OUT=diag.txt
exec > $OUT 2>&1
set -x
cat /sys/class/dmi/id/product_name /sys/class/dmi/id/bios_version
uname -r
for d in /sys/bus/hid/devices/*; do grep -H . $d/uevent | grep -E "HID_ID|HID_NAME|DRIVER"; done
xxd /sys/bus/hid/devices/0018:0B05:5570.*/report_descriptor
tools/asus-kbd-rgb info
tools/asus-kbd-rgb lamps | head -20
tools/asus-kbd-rgb color ff0000; sleep 2
tools/asus-kbd-rgb color 00ff00; sleep 2
tools/asus-kbd-rgb auto
dmesg | grep -iE "lamparray|5570" | tail -20
ls /sys/class/leds/
chmod 666 $OUT
