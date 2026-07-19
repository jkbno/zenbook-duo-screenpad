# Pliki startowe shella i pułapka snapowego $HOME

Notatka z problemu: przy każdym logowaniu do Ubuntu wyskakiwał komunikat
„Error found when loading /home/kuba/.profile: line 30:
`/home/kuba/snap/code/248/.local/share/../bin/env`: No such file or directory".

## Co się stało (łańcuch przyczynowy)

1. Instalator `uv` został uruchomiony z **terminala VS Code zainstalowanego
   jako snap**. Starsza rewizja snapa miała buga: procesy widziały
   `$HOME = ~/snap/code/248` (katalog danych konkretnej rewizji snapa)
   zamiast prawdziwego home.
2. Instalator zrobił to, co zawsze: dopisał `. "$HOME/.local/bin/env"` do
   plików startowych — ale z **rozwiniętym** złym `$HOME`, czyli ścieżką
   `~/snap/code/248/...` na sztywno. I to aż w 5 miejscach: `.profile`,
   `.bash_profile`, `.bashrc`, `.zshrc`, `~/.config/fish/conf.d/uv.env.fish`.
3. Snap się zaktualizował (rewizje 250, 252), katalog `248` został usunięty
   → każdy shell logowania próbował załadować nieistniejący plik.

## Naprawa

- Usunięcie martwych linii ze wszystkich 5 plików. Nic nie zginęło: prawdziwe
  `uv`/`uvx` były w `~/.local/bin`, a ten katalog i tak jest dodawany do PATH
  przez standardowy fragment `.profile`.
- Weryfikacja w czystym środowisku (bez dziedziczenia zmiennych):
  `env -i HOME=/home/kuba TERM=xterm bash -lc 'echo OK'`.
- Nowe wersje snapa VS Code mają to naprawione (uruchamiają edytor z flagą
  `--force-user-env`, procesy mają poprawne HOME) — sprawdzone na żywych
  procesach przez `/proc/PID/environ`.

## Kolejność plików startowych (ważne!)

- **bash, shell logowania**: czyta `~/.bash_profile` **ALBO** `~/.profile` —
  jeśli istnieje `.bash_profile`, to `.profile` jest **pomijany**!
- **bash, shell interaktywny nie-logowania** (np. karta terminala): `~/.bashrc`.
- **Sesja graficzna GNOME**: czyta `~/.profile` (przez sh) niezależnie od
  powyższego — dlatego błąd pokazywał się przy logowaniu do GNOME, mimo że
  bash by tego pliku nie ruszył.
- Wniosek: przy sprzątaniu dotfiles trzeba sprawdzić **wszystkie** pliki
  (`.profile`, `.bash_profile`, `.bashrc`, `.zshrc`, `~/.config/fish/conf.d/`),
  bo instalatory dopisują się do każdego, który znajdą.

## Dobre praktyki na przyszłość

1. **Instaluj narzędzia CLI z normalnego terminala systemowego**, nie z
   terminala wbudowanego w aplikację ze snapa/flatpaka — spakowane aplikacje
   mogą podmieniać `$HOME`, `$PATH` itp., a instalatory zapisują te wartości
   na sztywno w dotfiles.
2. **Czytaj komunikat błędu dosłownie**: podana ścieżka + numer linii to 90%
   diagnozy. `cat -n plik` i `ls ścieżka-z-błędu` od razu pokazują sedno.
3. Po znalezieniu jednego śladu **przeszukaj wszystko**:
   `grep -rn "podejrzana/ścieżka" ~/.bashrc ~/.zshrc ~/.profile ~/.bash_profile ~/.config/fish/`.
4. Sourcowanie w dotfiles warto **zabezpieczać warunkiem**:
   `[ -f "$HOME/.cargo/env" ] && . "$HOME/.cargo/env"` — wtedy zniknięcie
   pliku nie wysypuje logowania.
5. Zmiany w dotfiles testuj w czystym shellu (`env -i HOME=... bash -lc ...`),
   zanim się wylogujesz — błąd w `.profile` potrafi zepsuć całą sesję.

## Fiszki

**P: Przy logowaniu do GNOME wyskakuje „Error found when loading ~/.profile". Od czego zacząć?**
O: Od dosłownego przeczytania komunikatu: jest tam plik i numer linii. `cat -n ~/.profile`, spojrzeć na wskazaną linię i sprawdzić `ls` czy ścieżka z niej istnieje.

**P: Bash przy logowaniu nie czyta mojego ~/.profile. Dlaczego?**
O: Bo istnieje `~/.bash_profile` — bash czyta `.bash_profile` ALBO `.profile` (pierwszy znaleziony), nigdy oba. Za to sesja GNOME czyta `.profile` niezależnie, więc oba pliki mają znaczenie.

**P: Który plik czyta bash w zwykłej karcie terminala, a który przy logowaniu?**
O: Karta terminala (interaktywny, nie-logowania) → `~/.bashrc`. Logowanie (konsola, ssh) → `~/.bash_profile` lub `~/.profile`.

**P: Czym grozi instalowanie narzędzi CLI z terminala aplikacji ze snapa?**
O: Snap może podmieniać `$HOME` na `~/snap/<app>/<rewizja>`. Instalator rozwinie i zapisze tę ścieżkę na sztywno w dotfiles; po aktualizacji snapa katalog rewizji znika i logowanie sypie błędami. Narzędzia instalować z normalnego terminala.

**P: Znalazłem w ~/.profile martwą linię od starego instalatora. Co jeszcze sprawdzić przed uznaniem sprawy za zamkniętą?**
O: Pozostałe pliki startowe — instalatory dopisują się do wszystkich, które znajdą: `.bash_profile`, `.bashrc`, `.zshrc`, `~/.config/fish/conf.d/`. Najlepiej `grep -rn` po charakterystycznej ścieżce.

**P: Jak przetestować poprawkę w ~/.profile bez wylogowywania się?**
O: W czystym środowisku: `env -i HOME=/home/kuba TERM=xterm bash -lc 'echo OK'` (login shell) — brak błędów i `OK` na końcu oznacza, że plik przechodzi.

**P: Jak zabezpieczyć sourcowanie opcjonalnego pliku w dotfiles, żeby jego brak nie psuł logowania?**
O: Warunkiem: `[ -f "$HOME/.cargo/env" ] && . "$HOME/.cargo/env"` zamiast gołego `. "$HOME/.cargo/env"`.

**P: Jak sprawdzić, z jakim $HOME działa uruchomiony proces (np. VS Code)?**
O: `tr '\0' '\n' < /proc/PID/environ | grep ^HOME=` — środowisko żywego procesu, bez zgadywania.
