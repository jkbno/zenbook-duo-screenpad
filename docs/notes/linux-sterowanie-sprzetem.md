# Sterowanie sprzętem i klawiszami w Linuksie (na przykładzie ScreenPada)

Notatka z problemu: drugi ekran ASUS ZenBook Duo (ScreenPad Plus) po wyłączeniu
w ustawieniach GNOME nadal świecił na czarno (marnował prąd), a dedykowane
klawisze nic nie robiły. Poniżej metody, które się sprawdziły — przydatne do
każdego podobnego "ogarniania sprzętu" pod Linuksem.

## 1. Rozpoznanie środowiska (zawsze najpierw)

Zanim cokolwiek napiszesz, ustal fakty:

- Model sprzętu: `cat /sys/class/dmi/id/product_name /sys/class/dmi/id/sys_vendor`
- Sesja graficzna: `echo $XDG_SESSION_TYPE` (X11 vs Wayland — determinuje narzędzia)
- Wyjścia obrazu i status: `for f in /sys/class/drm/card*/status; do echo "$f: $(cat $f)"; done`
- Podświetlenia / diody: `ls /sys/class/backlight/ /sys/class/leds/`
- Załadowane moduły jądra: `lsmod | grep -E "asus|acpi"`
- Na X11 układ ekranów: `xrandr --query`, `xrandr --listmonitors`

## 2. Sterowanie sprzętem przez WMI/ACPI (firmware)

Rzeczy typu "zasilanie panelu", "podświetlenie klawiatury" itp. nie idą przez
sterownik obrazu, tylko przez firmware producenta (WMI). Na ASUS-ach moduł
`asus-nb-wmi` wystawia interfejs debug:

```
/sys/kernel/debug/asus-nb-wmi/{dev_id, ctrl_param, devs, dsts}
```

Wywołanie metody WMI wygląda tak (uwaga — **efekt następuje przy ODCZYCIE**
`devs`/`dsts`, nie przy zapisie parametrów!):

```bash
echo 0x00050031 > dev_id        # które urządzenie (u nas: zasilanie ScreenPada)
echo 1          > ctrl_param     # wartość (1 = włącz, 0 = wyłącz)
cat devs                         # DOPIERO to wykonuje DEVS (ustawienie)
# odczyt stanu:
echo 0x00050031 > dev_id; cat dsts   # DSTS (status)
```

Device ID-ki znajduje się metodą prób (sonda: iterujesz po kandydatach i patrzysz
na sprzęt). U nas: `0x00050031` = zasilanie, `0x00050032` = jasność (0–255).
Wybudzenie panelu wymagało kolejności: **zasilanie ON → pauza ~2 s → jasność**
(inaczej link eDP nie wstaje). Na jądrze 6.6+ jest gotowy sterownik
`asus_screenpad` (`/sys/class/backlight/asus_screenpad`) — wtedy tego nie trzeba.

## 3. Klawisze, których "nie ma" (evdev + scancode)

Dedykowane klawisze (blisko power) na starym jądrze nie były w keymapie
sterownika — jądro logowało `asus_wmi: Unknown key XX pressed`, a do userspace
docierały wszystkie jako `KEY_UNKNOWN`. Rozróżnić je można **tylko po scancode**
z warstwy evdev.

Podsłuch surowych zdarzeń (identyfikacja klawisza) — czytamy `/dev/input/eventN`:

```python
# EV_MSC/MSC_SCAN niesie scancode; EV_KEY code=240 (0xf0) to KEY_UNKNOWN
import struct
FMT="llHHi"; SIZE=struct.calcsize(FMT)
with open("/dev/input/event4","rb",buffering=0) as f:
    while True:
        _,_,t,c,v = struct.unpack(FMT, f.read(SIZE))
        if t==0x04 and c==0x04: print("scancode", hex(v))   # MSC_SCAN
```

Znalezione: `0x86` = Fn+F12, `0x9c` = klawisz zamiany ekranów,
`0x6a` = klawisz wł/wył ekranu.

**Dlaczego nie hwdb ani xmodmap:**
- udev **hwdb** potrafi tylko *przemapować* scancode, który już jest w keymapie
  (sparse keymap zwraca `EINVAL` na nieznany kod) — więc nie dało się.
- na poziomie X wszystkie trzy klawisze to ten sam keycode 248 → xmodmap ich
  nie rozróżni.

**Rozwiązanie:** mały demon czytający evdev i wołający akcje po scancode. Dostęp
do urządzenia bez roota daje reguła udev z tagiem `uaccess` (ACL per-seat od
logind), zamiast dodawania użytkownika do grupy `input`:

```
SUBSYSTEM=="input", KERNEL=="event*", ATTRS{name}=="Asus WMI hotkeys", TAG+="uaccess"
```

Demon startuje z sesji przez `~/.config/autostart/*.desktop` (dziedziczy `DISPLAY`).

## 4. Przenoszenie okien i pułapka fractional scaling (X11/mutter)

Zamiana ekranów miejscami przez `xrandr` przesuwa tylko *pulpity* — mutter
przypina okna do fizycznego monitora. Trzeba przenieść **okna**. I tu pułapka:
przy włączonym `x11-randr-fractional-scaling` przestrzenie współrzędnych się
rozjeżdżają:

| operacja           | narzędzie        | przestrzeń                     |
|--------------------|------------------|--------------------------------|
| zapis pozycji      | `wmctrl -e`      | prawdziwa (logiczna) ✔         |
| odczyt pozycji     | `xwininfo`       | prawdziwa (logiczna) ✔         |
| odczyt pozycji     | `wmctrl -l -G`   | **× skala** (np. 2×) -> pułapka |

Wniosek: **czytaj `xwininfo`, pisz `wmctrl`** — wszystko zostaje w prawdziwej
przestrzeni, niezależnie od skali. (Diagnoza: `_NET_WORKAREA` = (72,27) prawda,
a zmaksymalizowane okno `wmctrl -l -G` pokazywał na (144,54) = 2×.)

Druga lekcja: **samo `wmctrl -e` przenosi okno na drugi monitor zachowując
maksymalizację/fullscreen** (mutter dopasuje rozmiar). Zdejmowanie stanu przed
przenoszeniem było wręcz szkodliwe — apki Electron (VS Code) ignorują
`remove,maximized`/`remove,fullscreen` od WM i zostawały na złym ekranie.
Prawidłowo: przenieś, potem zweryfikuj pozycję i ewentualnie ponów.

## 5. Metoda pracy (meta-lekcja)

- Rób **małe skrypty-sondy** i sprawdzaj empirycznie (co realnie się dzieje),
  zamiast zakładać z dokumentacji.
- Zmiany **odwracalne** (xrandr, WMI resetuje się po restarcie) testuj śmiało;
  przy nieodwracalnych — najpierw kopia/plan.
- Instalacja "produkcyjna": skrypty do `/usr/local/bin`, wąska reguła
  `sudoers` (NOPASSWD tylko dla jednego helpera, walidowana `visudo -cf`),
  reguła udev dla dostępu, autostart w sesji.

## Fiszki

**P: Gdzie w Linuksie sterować rzeczami typu zasilanie panelu czy podświetlenie klawiatury na laptopie ASUS?**
O: Przez firmware/WMI — moduł `asus-nb-wmi` wystawia debugfs `/sys/kernel/debug/asus-nb-wmi/` (dev_id, ctrl_param, devs, dsts). To osobna ścieżka niż sterownik obrazu.

**P: W interfejsie debugfs asus-nb-wmi zapisałem dev_id i ctrl_param, ale nic się nie stało. Dlaczego?**
O: Metoda WMI wykonuje się dopiero przy **odczycie** pliku `devs` (DEVS = ustaw) lub `dsts` (DSTS = status). Sam zapis parametrów niczego nie robi — trzeba na końcu zrobić `cat devs`.

**P: Jak sprawdzić typ sesji graficznej i czemu to ważne?**
O: `echo $XDG_SESSION_TYPE` (albo `loginctl show-session ... -p Type`). Determinuje narzędzia: na X11 działa `xrandr`/`xwininfo`/`xmodmap`, na Wayland nie.

**P: Klawisz na klawiaturze nic nie robi, a `dmesg` pokazuje „Unknown key XX pressed”. Jak go zidentyfikować?**
O: Podsłuchać surowe evdev z `/dev/input/eventN` — zdarzenie `EV_MSC`/`MSC_SCAN` niesie scancode, a `EV_KEY` przychodzi jako `KEY_UNKNOWN` (code 240). Rozróżniamy klawisze po scancode.

**P: Dlaczego nie da się takiego „nieznanego” klawisza przemapować przez udev hwdb?**
O: hwdb potrafi tylko przemapować scancode już obecny w keymapie sterownika; sparse keymap zwraca `EINVAL` na kod, którego nie zna. Trzeba obsłużyć zdarzenie w userspace (własny demon evdev).

**P: Jak dać programowi użytkownika dostęp do `/dev/input/eventN` bez roota i bez grupy `input`?**
O: Reguła udev z `TAG+="uaccess"` dla tego urządzenia — logind nadaje ACL zalogowanemu użytkownikowi na aktywnym seat.

**P: Chcę, żeby program startował z sesji graficznej i widział `DISPLAY`. Gdzie go wpiąć?**
O: `~/.config/autostart/nazwa.desktop` (Type=Application, Exec=...). Dziedziczy środowisko sesji, w tym DISPLAY, i kończy się z sesją.

**P: Przy fractional scaling w mutter/X11 pozycje okien się „rozjeżdżają”. Które narzędzie mówi prawdę?**
O: `wmctrl -e` (zapis) i `xwininfo` (odczyt) używają prawdziwych współrzędnych logicznych. `wmctrl -l -G` (odczyt) zwraca pozycję pomnożoną przez skalę (np. 2×) — nie używać go do geometrii. Zasada: czytaj xwininfo, pisz wmctrl.

**P: Jak przenieść zmaksymalizowane/pełnoekranowe okno na drugi monitor?**
O: Samym `wmctrl -e "0,x,y,w,h"` — mutter zachowa stan i dopasuje rozmiar do nowego ekranu. NIE zdejmować maksymalizacji/fullscreena przed przeniesieniem (apki Electron ignorują to od WM i zostają na złym ekranie). Po ruchu warto zweryfikować i ewentualnie ponowić.

**P: Czemu zamiana ekranów przez `xrandr` przeniosła tylko tapety, a nie aplikacje?**
O: xrandr zamienia pozycje wyjść (pulpity), ale mutter przypina okna do fizycznego monitora. Żeby „przełożyć aplikacje”, trzeba przenieść same okna (wmctrl), a nie ruszać wyjść.
