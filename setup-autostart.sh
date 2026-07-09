#!/bin/bash
# Sets up screenpad-keyd to start with the session (and starts it now), and an
# autostart entry that turns the ScreenPad off at login so it doesn't sit there
# glowing black. Also cleans up the GNOME keybinding left by an earlier version.
# Run as your normal user (NOT sudo):  ./setup-autostart.sh
set -eu

if [[ $EUID -eq 0 ]]; then
    echo "Run as your normal user, not with sudo." >&2
    exit 1
fi

# Autostart entry (inherits the session's DISPLAY, dies with the session)
mkdir -p ~/.config/autostart
cat > ~/.config/autostart/screenpad-keyd.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=ScreenPad keys
Comment=Listener for the ZenBook Duo ScreenPad hotkeys
Exec=/usr/local/bin/screenpad-keyd
X-GNOME-Autostart-enabled=true
EOF

# Turn the ScreenPad off at login. The delay lets GNOME finish applying its
# saved monitor config first, otherwise it can re-enable DP-3 right after us.
cat > ~/.config/autostart/screenpad-off.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=ScreenPad off at login
Comment=Turn the ZenBook Duo ScreenPad off after login
Exec=/bin/bash -c "sleep 5; /usr/local/bin/screenpad-toggle off"
X-GNOME-Autostart-enabled=true
EOF

# Remove the "ScreenPad toggle" GNOME custom keybinding from the earlier,
# keysym-based approach (harmless if it's not there).
BASE=org.gnome.settings-daemon.plugins.media-keys
PATH_PREFIX=/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings
current=$(gsettings get $BASE custom-keybindings)
for i in $(seq 0 20); do
    p="$PATH_PREFIX/custom$i/"
    if [[ "$current" == *"$p"* ]] && \
       [[ $(gsettings get $BASE.custom-keybinding:$p name 2>/dev/null) == "'ScreenPad toggle'" ]]; then
        gsettings reset-recursively $BASE.custom-keybinding:$p 2>/dev/null || true
        new=$(python3 -c "import ast,sys; l=ast.literal_eval('''$current'''); l.remove('$p'); print(l)")
        gsettings set $BASE custom-keybindings "$new"
        echo "Removed old GNOME keybinding ($p)"
    fi
done

# (Re)start the listener now
pkill -f '^/usr/bin/env python3 /usr/local/bin/screenpad-keyd|python3? /usr/local/bin/screenpad-keyd' 2>/dev/null || true
nohup /usr/local/bin/screenpad-keyd >/dev/null 2>&1 &
disown
echo "screenpad-keyd running (PID $!) and set to autostart with the session."
echo "ScreenPad will also be turned off automatically at each login."
