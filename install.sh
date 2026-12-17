#!/bin/bash
# Ubuntu 26.04 / Wayland / kernel 6.6+ install. Run from the repo:  sudo ./install.sh
#
# - screenpad-toggle and screenpad-keyd go to /usr/local/bin
# - udev: the logged-in user may read the "Asus WMI hotkeys" device (keys) and
#   members of `video` may write asus_screenpad's bl_power/brightness (power)
# - removes the old debugfs helper + NOPASSWD sudoers rule (not needed anymore)
set -eu

if [[ $EUID -ne 0 ]]; then
    echo "Run with sudo: sudo ./install.sh" >&2
    exit 1
fi
if [[ -z "${SUDO_USER:-}" || "$SUDO_USER" == "root" ]]; then
    echo "Run via sudo from your normal user account (SUDO_USER not set)." >&2
    exit 1
fi

cd "$(dirname "$0")"

install -m 755 -o root -g root screenpad-toggle /usr/local/bin/screenpad-toggle
install -m 755 -o root -g root screenpad-keyd /usr/local/bin/screenpad-keyd

# Leftovers from the Ubuntu 20.04 / debugfs version
rm -f /usr/local/bin/screenpad-wmi /etc/sudoers.d/screenpad
rm -f /usr/local/bin/screenpad-swap   # X11-only (wmctrl), see README

install -m 644 -o root -g root 70-screenpad-keys.rules /etc/udev/rules.d/70-screenpad-keys.rules
install -m 644 -o root -g root 71-screenpad-backlight.rules /etc/udev/rules.d/71-screenpad-backlight.rules
udevadm control --reload
udevadm trigger --subsystem-match=input --action=change
udevadm trigger --subsystem-match=backlight --action=add

usermod -aG video "$SUDO_USER"

echo "Installed:"
echo "  /usr/local/bin/screenpad-toggle   (gdctl layout + asus_screenpad bl_power)"
echo "  /usr/local/bin/screenpad-keyd     (listener for the dedicated keys)"
echo "  /etc/udev/rules.d/70-screenpad-keys.rules       (key device access)"
echo "  /etc/udev/rules.d/71-screenpad-backlight.rules  (bl_power for group video)"
echo
echo "Log out and back in (new group), then run as your user:  ./setup-autostart.sh"
