#!/bin/bash
# Installs the ScreenPad scripts to /usr/local/bin, a sudoers rule so the WMI
# helper runs without a password prompt, and a udev rule granting the logged-in
# user access to the hotkeys device. Run from the repo:  sudo ./install.sh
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

# screenpad-swap needs wmctrl (move windows) and xwininfo/xprop (from
# x11-utils; read true window geometry). Install whatever's missing.
missing=()
command -v wmctrl   >/dev/null || missing+=(wmctrl)
command -v xwininfo >/dev/null || missing+=(x11-utils)
command -v xprop    >/dev/null || missing+=(x11-utils)
if (( ${#missing[@]} > 0 )) && command -v apt-get >/dev/null; then
    apt-get install -y "${missing[@]}"
fi

install -m 755 -o root -g root screenpad-wmi /usr/local/bin/screenpad-wmi
install -m 755 -o root -g root screenpad-toggle /usr/local/bin/screenpad-toggle
install -m 755 -o root -g root screenpad-swap /usr/local/bin/screenpad-swap
install -m 755 -o root -g root screenpad-keyd /usr/local/bin/screenpad-keyd

# Remove leftovers from the earlier hwdb-based approach (didn't work: the
# driver's sparse keymap rejects scancodes it doesn't already know).
if [[ -f /etc/udev/hwdb.d/90-zenbook-screenpad-key.hwdb ]]; then
    rm -f /etc/udev/hwdb.d/90-zenbook-screenpad-key.hwdb
    systemd-hwdb update
fi

install -m 644 -o root -g root 70-screenpad-keys.rules /etc/udev/rules.d/70-screenpad-keys.rules
udevadm control --reload
udevadm trigger --subsystem-match=input

SUDOERS=/etc/sudoers.d/screenpad
echo "$SUDO_USER ALL=(root) NOPASSWD: /usr/local/bin/screenpad-wmi" > "$SUDOERS"
chmod 0440 "$SUDOERS"
if ! visudo -cf "$SUDOERS"; then
    rm -f "$SUDOERS"
    echo "sudoers validation failed — rule removed, aborting." >&2
    exit 1
fi

echo "Installed:"
echo "  /usr/local/bin/screenpad-toggle   (full on/off: video output + panel power)"
echo "  /usr/local/bin/screenpad-swap     (swap content between the two screens)"
echo "  /usr/local/bin/screenpad-keyd     (listener for the dedicated keys)"
echo "  /usr/local/bin/screenpad-wmi      (root helper, NOPASSWD via $SUDOERS)"
echo "  /etc/udev/rules.d/70-screenpad-keys.rules  (device access for the listener)"
echo
echo "Now run as your user:  ./setup-autostart.sh"
