#!/bin/sh
# Build and temporarily load the module from this checkout, then test it.
# Usage: sudo scripts/test-module.sh   (keyboard goes magenta, dims, then back to firmware)
cd "$(dirname "$0")/../driver"
make -s || exit 1
OUT=../diag-module.txt
exec > $OUT 2>&1
set -x
modprobe led-class-multicolor
rmmod hid_asus_lamparray 2>/dev/null
insmod ./hid-asus-lamparray.ko
sleep 1
dmesg | grep -iE "lamparray|5570" | tail -10
grep DRIVER /sys/bus/hid/devices/0018:0B05:5570.*/uevent
L=/sys/class/leds/asus:rgb:kbd_backlight
ls $L
echo "255 0 255" > $L/multi_intensity; echo 255 > $L/brightness; sleep 2
echo 60 > $L/brightness; sleep 2
grep . $L/brightness $L/multi_intensity $L/autonomous $L/lamp_count $L/min_update_interval_us
echo 1 > $L/autonomous
chmod 666 $OUT
