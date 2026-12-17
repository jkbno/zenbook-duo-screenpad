# Migracja na Ubuntu 26.04 (Secure Boot, Wayland)

Stan (2026-12-17): **zrobione i działa** na Ubuntu 26.04.1, jądro 7.0, Secure Boot (lockdown=integrity), Wayland.
Klawisze nadal przychodzą jako `KEY_UNKNOWN` ze scancode `0x6a`/`0x9c`, więc `screenpad-keyd` został bez zmian.
ScreenPad to w `gdctl` wyjście `DP-1` (nie `DP-3`).

## Co przestanie działać i dlaczego

1. **`screenpad-wmi` (debugfs) zostanie zablokowany przy Secure Boot.**
   Z włączonym Secure Boot jądro Ubuntu startuje w trybie `lockdown=integrity`. W jądrze
   `LOCKDOWN_DEBUGFS` należy do poziomu integrity (`include/linux/security.h`), więc zapis do
   `/sys/kernel/debug/asus-nb-wmi/*` jest odrzucany. Cała obecna ścieżka
   (`dev_id` → `ctrl_param` → `devs`) przestanie działać.

2. **`xrandr` w `screenpad-toggle` / `screenpad-swap` nie zadziała pod Waylandem.**
   Ubuntu 26.04 z GNOME nie ma już sesji X11. `xrandr` widzi tam tylko wirtualne wyjścia XWaylanda
   i nie włącza ani nie wyłącza prawdziwych monitorów.

## Czym to zastąpić

### Zasilanie i podświetlenie: natywny sterownik jądra (bez debugfs, bez roota)

Od jądra 6.5/6.6 `asus-wmi` sam rejestruje urządzenie `asus_screenpad` w
`/sys/class/backlight/` na **tych samych identyfikatorach WMI**, których używa `screenpad-wmi`:
`0x00050031` (zasilanie) i `0x00050032` (jasność 0–255). Z kodu sterownika
(`drivers/platform/x86/asus-wmi.c`, `update_screenpad_bl_status`):

| Zapis | Efekt |
|---|---|
| `bl_power` = `4` | panel wyłączony (WMI power = 0) |
| `bl_power` = `0` | panel włączony, potem ustawiona jasność z `brightness` |
| `brightness` = `0`–`255` | jasność (gdy panel włączony) |

Uprawnienia bez sudo: reguła udev zamiast wpisu w sudoers, np. `/etc/udev/rules.d/71-screenpad-backlight.rules`:

```
ACTION=="add", SUBSYSTEM=="backlight", KERNEL=="asus_screenpad", RUN+="/bin/chgrp video /sys%p/brightness /sys%p/bl_power", RUN+="/bin/chmod g+w /sys%p/brightness /sys%p/bl_power"
```

oraz `sudo usermod -aG video $USER` (wylogowanie). Wtedy **`/etc/sudoers.d/screenpad` i
`/usr/local/bin/screenpad-wmi` nie są już potrzebne**, czyli znika też reguła `NOPASSWD`.

### Wyłączanie wyjścia obrazu: `gdctl` zamiast `xrandr`

GNOME (mutter 48+) ma narzędzie `gdctl` do konfiguracji monitorów pod Waylandem
(`gdctl show`, `gdctl set ...`). Do sprawdzenia na 26.04, czy wystarczy samo `bl_power=4`
(panel ciemny, ale GNOME dalej rozszerza na niego pulpit), czy trzeba też zdjąć monitor z układu.

### Klawisze ScreenPada

`screenpad-keyd` czyta surowe zdarzenia z urządzenia „Asus WMI hotkeys” po kodzie `MSC_SCAN`,
więc powinien działać bez zmian (reguła `uaccess` w `70-screenpad-keys.rules` zostaje).
Na nowym jądrze sprawdź `evtest`: część klawiszy może już mieć własne kody i wtedy wystarczy
skrót w GNOME.

## Checklista po instalacji Ubuntu 26.04

```bash
mokutil --sb-state                         # SecureBoot enabled
cat /sys/kernel/security/lockdown          # [integrity] lub [confidentiality]
uname -r                                   # 7.x
ls /sys/class/backlight/                   # jest asus_screenpad?
cat /sys/class/backlight/asus_screenpad/{bl_power,brightness,max_brightness}
echo 4 | sudo tee /sys/class/backlight/asus_screenpad/bl_power    # ScreenPad gaśnie?
echo 0 | sudo tee /sys/class/backlight/asus_screenpad/bl_power    # wraca?
echo 120 | sudo tee /sys/class/backlight/asus_screenpad/brightness
echo $XDG_SESSION_TYPE                     # wayland
gdctl show                                 # nazwa wyjścia ScreenPada (dawniej DP-3)
sudo evtest                                # kody klawiszy ScreenPada
```

Potem:

- [x] `screenpad-toggle`: zapis do `bl_power` + `gdctl` (zdjęcie / przywrócenie DP-1 w układzie, pod eDP-1)
- [ ] `screenpad-swap`: pod Waylandem nie da się przesuwać cudzych okien z zewnątrz (wmctrl działa tylko na XWayland); na razie klawisz wyłączony w `screenpad-keyd`
- [x] `install.sh`: reguła udev `71-screenpad-backlight.rules` + grupa `video`; usuwa stary `screenpad-wmi` i wpis w sudoers
- [x] (nie dotyczy, `asus_screenpad` jest) Jeśli `asus_screenpad` się **nie** pojawi: sprawdzić `dmesg | grep -i asus`; wyłączenie Secure Boot tylko dla debugfs to ostateczność
