# Migracja na Ubuntu 26.04 (Secure Boot, Wayland)

Stan: opis przygotowany na Ubuntu 20.04 / jądrze 5.15, **jeszcze nieprzetestowany na 26.04**.
Po instalacji przejdź checklistę na dole i popraw skrypty.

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

- [ ] `screenpad-toggle`: `sudo -n screenpad-wmi on|off` → zapis do `bl_power`; `xrandr` → `gdctl` (albo usunąć, jeśli wystarczy `bl_power`)
- [ ] `screenpad-swap`: przepisać na `gdctl`
- [ ] `install.sh`: zamiast sudoers i `screenpad-wmi` instalować regułę udev z grupą `video`
- [ ] Jeśli `asus_screenpad` się **nie** pojawi: sprawdzić `dmesg | grep -i asus`; wyłączenie Secure Boot tylko dla debugfs to ostateczność
