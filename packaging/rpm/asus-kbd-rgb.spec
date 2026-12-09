Name:           asus-kbd-rgb
Version:        1.1.0
Release:        1%{?dist}
Summary:        Linux driver (DKMS), CLI and GTK4 GUI for ASUS Vivobook ITE5570 RGB keyboard
License:        GPL-2.0-or-later
URL:            https://github.com/mc-ondros/asus-kbd-rgb
Source0:        %{url}/archive/refs/tags/v%{version}.tar.gz
BuildArch:      noarch

Requires:       dkms
Requires:       python3
Requires:       python3-gobject
Requires:       gtk4

%description
Linux kernel driver (hid-asus-lamparray via DKMS), CLI, and GTK 4 GUI
for the RGB keyboard backlight of ASUS Vivobook laptops using the
ITE5570 (0B05:5570) HID LampArray controller.

%prep
%autosetup -n %{name}-%{version}

%install
DKMS_VER=$(sed -n 's/^PACKAGE_VERSION="\(.*\)"/\1/p' driver/dkms.conf)
install -dm755 %{buildroot}%{_usrsrc}/hid-asus-lamparray-${DKMS_VER}
install -pm644 driver/hid-asus-lamparray.c driver/Makefile driver/dkms.conf \
    %{buildroot}%{_usrsrc}/hid-asus-lamparray-${DKMS_VER}/

install -dm755 %{buildroot}%{_sysconfdir}/modules-load.d
echo "hid-asus-lamparray" > %{buildroot}%{_sysconfdir}/modules-load.d/hid-asus-lamparray.conf

install -Dm755 tools/asus-kbd-rgb        %{buildroot}%{_bindir}/asus-kbd-rgb
install -Dm755 tools/asus-kbd-rgb-gui    %{buildroot}%{_bindir}/asus-kbd-rgb-gui
install -Dm755 tools/asus-kbd-rgb-state  %{buildroot}%{_bindir}/asus-kbd-rgb-state
install -Dm755 tools/asus-kbd-rgb-hotkey %{buildroot}%{_bindir}/asus-kbd-rgb-hotkey
install -Dm755 tools/asus-kbd-rgb-notify %{buildroot}%{_bindir}/asus-kbd-rgb-notify

install -Dm644 data/asus-kbd-rgb-gui.desktop \
    %{buildroot}%{_datadir}/applications/asus-kbd-rgb-gui.desktop
install -Dm644 data/asus-kbd-rgb-gui.svg \
    %{buildroot}%{_datadir}/icons/hicolor/scalable/apps/asus-kbd-rgb-gui.svg
install -Dm644 data/asus-kbd-rgb-restore.desktop \
    %{buildroot}%{_sysconfdir}/xdg/autostart/asus-kbd-rgb-restore.desktop
install -Dm644 data/asus-kbd-rgb-notify.desktop \
    %{buildroot}%{_sysconfdir}/xdg/autostart/asus-kbd-rgb-notify.desktop
install -Dm644 data/99-asus-kbd-rgb.rules \
    %{buildroot}%{_udevrulesdir}/99-asus-kbd-rgb.rules
sed 's|/usr/local/bin/|/usr/bin/|g' data/asus-kbd-rgb.service | \
    install -Dm644 /dev/stdin %{buildroot}%{_unitdir}/asus-kbd-rgb.service
sed 's|/usr/local/bin/|/usr/bin/|g' data/asus-kbd-rgb-hotkey.service | \
    install -Dm644 /dev/stdin %{buildroot}%{_unitdir}/asus-kbd-rgb-hotkey.service

%post
DKMS_VER=$(sed -n 's/^PACKAGE_VERSION="\(.*\)"/\1/p' %{_usrsrc}/hid-asus-lamparray-*/dkms.conf | head -1)
dkms add -m hid-asus-lamparray -v "$DKMS_VER" >/dev/null 2>&1 || true
dkms build -m hid-asus-lamparray -v "$DKMS_VER" >/dev/null 2>&1 || true
dkms install -m hid-asus-lamparray -v "$DKMS_VER" >/dev/null 2>&1 || true
install -dm775 -g users /var/lib/asus-kbd-rgb
udevadm control --reload >/dev/null 2>&1 || true
systemctl daemon-reload >/dev/null 2>&1 || true
systemctl enable asus-kbd-rgb.service asus-kbd-rgb-hotkey.service >/dev/null 2>&1 || true

%preun
if [ "$1" = 0 ]; then
    systemctl disable --now asus-kbd-rgb-hotkey.service asus-kbd-rgb.service >/dev/null 2>&1 || true
    modprobe -r hid_asus_lamparray >/dev/null 2>&1 || true
    DKMS_VER=$(sed -n 's/^PACKAGE_VERSION="\(.*\)"/\1/p' %{_usrsrc}/hid-asus-lamparray-*/dkms.conf | head -1)
    dkms remove -m hid-asus-lamparray -v "$DKMS_VER" --all >/dev/null 2>&1 || true
fi

%files
%license LICENSE
%doc README.md
%{_usrsrc}/hid-asus-lamparray-*
%{_sysconfdir}/modules-load.d/hid-asus-lamparray.conf
%{_bindir}/asus-kbd-rgb
%{_bindir}/asus-kbd-rgb-gui
%{_bindir}/asus-kbd-rgb-state
%{_bindir}/asus-kbd-rgb-hotkey
%{_bindir}/asus-kbd-rgb-notify
%{_datadir}/applications/asus-kbd-rgb-gui.desktop
%{_datadir}/icons/hicolor/scalable/apps/asus-kbd-rgb-gui.svg
%{_sysconfdir}/xdg/autostart/asus-kbd-rgb-restore.desktop
%{_sysconfdir}/xdg/autostart/asus-kbd-rgb-notify.desktop
%{_udevrulesdir}/99-asus-kbd-rgb.rules
%{_unitdir}/asus-kbd-rgb.service
%{_unitdir}/asus-kbd-rgb-hotkey.service
