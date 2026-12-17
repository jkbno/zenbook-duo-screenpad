# zenbook-duo-screenpad

> **Ubuntu 26.04 / Wayland / kernel 6.6+ (current version):** `screenpad-toggle` now uses
> the native `asus_screenpad` backlight device (`bl_power`, no debugfs, no sudo) and
> `gdctl` instead of `xrandr`. Install: `sudo ./install.sh`, log out and back in (group
> `video`), then `./setup-autostart.sh`. The swap key is disabled for now (`screenpad-swap`
> is X11-only). Background in [docs/migracja-ubuntu-26.04.md](docs/migracja-ubuntu-26.04.md).
> The rest of this README describes the original X11 / kernel 5.15 version.

Make the ScreenPad Plus keys of an ASUS ZenBook Duo actually work on Linux:

- **screen-off key** → truly turn the ScreenPad off/on (panel power incl.
  backlight, not just a black image),
- **swap key** → swap the content of the two screens.

Disabling the ScreenPad in GNOME's Display settings only blanks the image —
the panel keeps glowing black and wasting battery, because its power and
backlight are controlled by ASUS firmware (WMI), not by the video output.
And the dedicated keys do nothing out of the box.

Tested on: **ZenBook Duo UX482EA**, Ubuntu (kernel 5.15), X11 / GNOME.

## How it works

### Panel power (WMI)

The `asus-nb-wmi` kernel module exposes a debugfs interface
(`/sys/kernel/debug/asus-nb-wmi/`) that lets you call ASUS WMI methods
directly. Two device IDs matter here (verified on UX482EA):

| dev_id       | function                          |
|--------------|-----------------------------------|
| `0x00050031` | ScreenPad power (0 = off, 1 = on) |
| `0x00050032` | ScreenPad backlight (0–255)       |

Quirks discovered along the way:

- Writing `dev_id`/`ctrl_param` alone does nothing — the WMI call executes
  when you **read** the `devs` file.
- Cutting power makes the panel disconnect from DRM entirely (`DP-3`
  reports `disconnected`).
- To bring it back you must set power **and then brightness after a ~2 s
  delay**; only then does the eDP link retrain and the connector reappear.

`screenpad-toggle` wraps this: **off** = `xrandr --off` + WMI power 0;
**on** = WMI power 1 → wait → brightness → wait for the connector →
`xrandr --auto --below eDP-1`.

### The dedicated keys (evdev listener)

On kernel 5.15 the ScreenPad keys are not in the driver's keymap. They all
reach userspace as `KEY_UNKNOWN` (the kernel logs `Unknown key XX pressed`),
distinguishable **only** by the `MSC_SCAN` scancode preceding each press:

| key                   | scancode | action             |
|-----------------------|----------|--------------------|
| screen-off (icon 🖵✕) | `0x6a`   | `screenpad-toggle` |
| swap screens (icon ⇅) | `0x9c`   | `screenpad-swap`   |
| Fn+F12                | `0x86`   | unbound (edit `ACTIONS` in `screenpad-keyd` to add) |

That rules out the usual remapping routes: udev **hwdb can't add** scancodes
a sparse keymap doesn't already contain (`EVIOCSKEYCODE` returns `EINVAL`),
and at the X level all three keys are the same keycode 248, so xmodmap can't
tell them apart either.

Hence `screenpad-keyd`: a ~60-line Python daemon that reads the evdev stream
of the "Asus WMI hotkeys" device and dispatches on the scancode. A udev
`uaccess` rule grants the logged-in user read access to that one device
(no root, no `input` group). It autostarts with the session, so it inherits
`DISPLAY` for the xrandr calls.

On kernel **6.6+** you may not need any of this: the `asus_screenpad` driver
exposes `/sys/class/backlight/asus_screenpad` and maps the keys.

### Swapping windows between screens

The swap key should move your app windows to the other screen, not just swap
the desktops (repositioning the outputs via xrandr leaves mutter pinning
windows to their physical monitor). `screenpad-swap` moves each window to the
opposite screen with `wmctrl`.

Two quirks under mutter's `x11-randr-fractional-scaling`:

- **Coordinate spaces disagree.** `wmctrl -e` (write) and `xwininfo` (read)
  use true logical coordinates, but `wmctrl -l -G` (read) reports positions
  multiplied by the display scale (e.g. 2×). So the script reads geometry
  with `xwininfo` and writes with `wmctrl` — everything stays in true logical
  space, independent of the scale factor.
- **Just move; don't touch window state.** A plain `wmctrl -e` move relocates
  a maximized *or* fullscreen window to the other monitor and mutter resizes
  it to fit — no unmaximize/re-maximize needed. Toggling those states is in
  fact counter-productive: Electron apps (VS Code) ignore a WM unmaximize/
  unfullscreen request, which used to strand them on the wrong screen. The
  script just moves, then verifies and retries any straggler.

## Install

```bash
sudo ./install.sh      # scripts, sudoers rule, udev rule
./setup-autostart.sh   # start the key listener + autostart entry
```

The sudoers rule (`/etc/sudoers.d/screenpad`) allows your user to run only
`/usr/local/bin/screenpad-wmi` without a password, so the keys work without
a prompt. The helper is root-owned and validates its arguments.

## Usage

Press the dedicated keys, or run manually:

```bash
screenpad-toggle              # full off/on toggle (on takes ~3-4 s)
screenpad-toggle off          # force off   (used by the login autostart)
screenpad-toggle on           # force on
screenpad-swap                # swap content between screens
sudo screenpad-wmi light 40   # set ScreenPad backlight (0-255)
```

`setup-autostart.sh` also installs an autostart entry that runs
`screenpad-toggle off` a few seconds after login, so the ScreenPad starts
each session powered down instead of glowing black. Remove
`~/.config/autostart/screenpad-off.desktop` if you'd rather it stay on.

## Notes

- X11 only (`xrandr`). On Wayland the WMI part and the key listener still
  work, but you'd need to replace the xrandr calls (e.g. with
  `gnome-monitor-config`).
- Output names (`DP-3`, `eDP-1`) and panel heights are variables at the top
  of `screenpad-toggle` / `screenpad-swap`; adjust if your model differs
  (check `xrandr --query`).
- Everything resets to "on" after reboot; the scripts are stateless — they
  check the current state via xrandr.
