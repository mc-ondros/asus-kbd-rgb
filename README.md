# asus-kbd-rgb – RGB keyboard backlight for ASUS Vivobook on Linux

Linux driver, CLI and GUI for the **RGB keyboard backlight** of ASUS Vivobook
laptops whose keyboard lighting is controlled by the **ITE5570** I2C-HID
controller (`0B05:5570`), such as the **ASUS Vivobook S 16 (M5606WA)**.

On Windows the colour is set through *Dynamic Lighting* / MyASUS. On Linux the
keyboard is lit, but nothing can change the colour – this project fixes that.

## Features

- **Kernel module** `hid-asus-lamparray` – exposes the keyboard as a standard
  multicolor LED: `/sys/class/leds/asus:rgb:kbd_backlight`
- **GUI** (`asus-kbd-rgb-gui`, GTK 4) – colour picker, presets, RGB +
  brightness sliders, off / firmware-default buttons, restores colour at login
- **CLI** (`asus-kbd-rgb`) – works through `/dev/hidraw` even **without** the
  kernel module
- Colour is re-applied after suspend/resume; unloading the module hands
  control back to the firmware
- Normal functions of the controller (Fn radio key etc.) keep working
- DKMS packaging – rebuilt automatically on kernel updates

## How it works

The ITE5570 controller exposes a standard
[HID LampArray](https://learn.microsoft.com/en-us/windows-hardware/design/component-guidelines/dynamic-lighting-devices)
collection (HID usage page `0x59`, report IDs `0x41`–`0x46`) – the protocol
behind Windows 11 Dynamic Lighting. Linux has no generic LampArray driver, so
the device is only bound to `hid-generic`, and `asus-nb-wmi` merely provides
the brightness level (`asus::kbd_backlight`, 0–3), not the colour.

On the M5606WA the keyboard reports a **single lamp** (single-zone RGB, 255
levels per channel). The driver switches the LampArray to host mode
(`LampArrayControl`, autonomous = 0) and paints the lamps with
`LampRangeUpdate`.

| Report | ID | Used for |
|---|---|---|
| LampArrayAttributes | `0x41` | lamp count, update interval |
| LampAttributesRequest / Response | `0x42` / `0x43` | colour level counts |
| LampMultiUpdate | `0x44` | per-lamp colours (CLI) |
| LampRangeUpdate | `0x45` | set all lamps |
| LampArrayControl | `0x46` | autonomous (firmware) / host mode |

## Supported hardware

| Laptop | Controller | Status |
|---|---|---|
| ASUS Vivobook S 16 M5606WA | ITE5570 `0B05:5570` | ✅ tested (single zone) |

Other ASUS laptops with the same controller will probably work. Check with:

```sh
grep -l 0B05:5570 /sys/bus/hid/devices/*/uevent
```

If your laptop has a different ID but supports Dynamic Lighting on Windows,
please open an issue and attach the output of `sudo scripts/diagnose.sh`.

## Installation

Requirements: kernel headers for the running kernel, `dkms`, `make` and the
compiler your kernel was built with (the Makefile automatically uses `LLVM=1`
for clang-built kernels such as CachyOS). The GUI needs Python 3 with
PyGObject and GTK 4.

```sh
# Arch / CachyOS (from GitHub Releases, or AUR PKGBUILD in packaging/aur/)
sudo pacman -U asus-kbd-rgb-1.1.0-1-x86_64.pkg.tar.zst

# Debian / Ubuntu (from GitHub Releases)
sudo apt install ./asus-kbd-rgb_1.1.0_all.deb
```

Or build and install from source:

```sh
# Arch / CachyOS
sudo pacman -S --needed dkms linux-headers python-gobject gtk4
# Debian / Ubuntu
sudo apt install dkms linux-headers-$(uname -r) python3-gi gir1.2-gtk-4.0
# Fedora
sudo dnf install dkms kernel-devel python3-gobject gtk4
```

```sh
git clone https://github.com/mc-ondros/asus-kbd-rgb.git
cd asus-kbd-rgb
sudo ./install.sh
```

`install.sh` builds and installs the module with DKMS, loads it at boot,
installs the CLI and GUI to `/usr/local/bin`, a udev rule (so your user can
change the colour without root), an app-menu entry, a systemd service
(`asus-kbd-rgb.service`) that saves the colour on shutdown and restores it on
boot, and a login autostart entry.

Uninstall with `sudo ./uninstall.sh`.

### Try without installing (AppImage or repo)

Download the AppImage from the [Releases](https://github.com/mc-ondros/asus-kbd-rgb/releases) page (requires Python 3, PyGObject, and GTK 4 on the host):

```sh
chmod +x asus-kbd-rgb-*-x86_64.AppImage
./asus-kbd-rgb-*-x86_64.AppImage                  # launch GUI
./asus-kbd-rgb-*-x86_64.AppImage --cli color ff0000
```

Click **Grant access** in the GUI if prompted to install the udev rule without root. (For the kernel LED sysfs interface and boot-time persistence before login, use `sudo ./install.sh` below.)

Or run directly from the repo:

```sh
sudo tools/asus-kbd-rgb color ff0000     # keyboard turns red
sudo tools/asus-kbd-rgb auto             # back to firmware control
sudo scripts/test-module.sh              # temporarily load the module and test it
```

## Usage

### GUI

Launch **Keyboard RGB** from the application menu, or run `asus-kbd-rgb-gui`.

In the **Global shortcut** section you can enable a custom key combination (for
example `Ctrl + Alt + C`, or any single key) and customize the list of colours
it cycles through. Once enabled, `asus-kbd-rgb-hotkey.service` listens at the
evdev level so the shortcut works even when the GUI is closed, right after boot,
and on both Wayland and X11.

It also drives smooth software lighting **Effects** (**Static**, **Breathing**,
**Rainbow cycle**, **Palette fade**, **Pulse / Strobe**, **Candle flicker**,
and **Battery status**) with adjustable speed and brightness, plus an
optional **Effect shortcut** and **Notification flash** (pulses the keyboard
when a desktop notification arrives).

### CLI

```sh
asus-kbd-rgb info                  # lamp count, colour capabilities
asus-kbd-rgb color 00aaff          # set colour (RRGGBB)
asus-kbd-rgb color ff0000 -b 40    # ... at 40 % brightness
asus-kbd-rgb lamp 0 ff00ff         # set a single lamp (per-key keyboards)
asus-kbd-rgb lamps                 # list lamps and their positions
asus-kbd-rgb off                   # all lamps off
asus-kbd-rgb auto                  # hand control back to the firmware
```

### sysfs (kernel module)

```sh
L=/sys/class/leds/asus:rgb:kbd_backlight
echo "255 0 128" > $L/multi_intensity   # colour: R G B (0-255)
echo 200         > $L/brightness        # 0-255
echo 1           > $L/autonomous        # firmware controls lighting again
cat $L/lamp_count $L/min_update_interval_us
```

## Notes & troubleshooting

- **Keyboard stays dark:** the overall backlight level is still controlled by
  the Fn brightness keys through `asus::kbd_backlight` (asus-wmi). If that
  level is 0 the keyboard is off regardless of colour.
- **`Unknown symbol` on `insmod`:** run `sudo modprobe led-class-multicolor`
  first (`modprobe` / DKMS installs resolve this automatically).
- **Secure Boot:** the module must be signed with a key enrolled in MOK, as
  with any DKMS module.
- **Permission denied in the GUI:** click *Grant access* (installs the udev
  rule via `pkexec`), or run `sudo ./install.sh`.

## Repository layout

```
driver/   hid-asus-lamparray.c, Makefile, dkms.conf
tools/    asus-kbd-rgb (CLI), asus-kbd-rgb-gui (GTK 4 GUI), asus-kbd-rgb-state
data/      udev rule, systemd service, icon, .desktop files
packaging/ AUR PKGBUILD, Flatpak manifest, RPM spec
scripts/   diagnose.sh, test-module.sh, build-*.sh
```

## License

GPL-2.0-or-later – see [LICENSE](LICENSE).

Not affiliated with or endorsed by ASUSTeK Computer Inc.
