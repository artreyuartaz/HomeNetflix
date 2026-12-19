#!/usr/bin/env bash
# Home Flix installer for Linux Mint (and other Debian/Ubuntu-based systems).
# Installs for the current user only - no password / sudo needed, works offline.
# Safe to run again: it updates the program and keeps your settings and watch history.

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="$HOME/.local/share/HomeFlix"
VERSION="$(cat "$HERE/VERSION" 2>/dev/null || echo 1)"

# ---------- tiny UI helpers: pretty dialogs (zenity) when available, text otherwise ----------
HAVE_ZENITY=0
if command -v zenity >/dev/null 2>&1 && { [ -n "${DISPLAY:-}" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; }; then
    HAVE_ZENITY=1
fi

say()   { echo "$*"; }
info()  { if [ $HAVE_ZENITY = 1 ]; then zenity --info --no-wrap --title="Home Flix" --text="$1" 2>/dev/null; else echo -e "$1"; fi; }
fail()  { if [ $HAVE_ZENITY = 1 ]; then zenity --error --no-wrap --title="Home Flix" --text="$1" 2>/dev/null; else echo -e "ERROR: $1" >&2; fi
          if [ -t 0 ]; then read -r -p "Press Enter to close..." _; fi; exit 1; }
ask()   { # ask "question" -> returns 0 for yes
    if [ $HAVE_ZENITY = 1 ]; then zenity --question --no-wrap --title="Home Flix" --text="$1" 2>/dev/null
    elif [ -t 0 ]; then read -r -p "$(echo -e "$1") [y/N] " a; [[ "$a" =~ ^[Yy] ]]
    else return 1; fi
}

# ---------- 1. check Python ----------
command -v python3 >/dev/null 2>&1 || fail "Python 3 was not found on this computer.\n\nOpen a terminal and run:\n    sudo apt install python3\nthen run this installer again."
python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)' \
    || fail "Home Flix needs Python 3.10 or newer (this computer has $(python3 -V 2>&1))."
PYTAG="py$(python3 -c 'import sys; print("%d%d" % sys.version_info[:2])')"

# ---------- 2. choose the videos folder (first install only) ----------
EXISTING_ENV="$APP/.env"
if [ -f "$EXISTING_ENV" ]; then
    VIDEOS=""   # upgrade: keep the existing settings
else
    DEFAULT_VIDEOS="$HOME/Videos"
    [ -d "$DEFAULT_VIDEOS" ] || DEFAULT_VIDEOS="$HOME"
    if [ $HAVE_ZENITY = 1 ]; then
        info "Welcome to Home Flix!\n\nNext, choose the folder that contains your videos."
        VIDEOS="$(zenity --file-selection --directory --title="Choose your videos folder" --filename="$DEFAULT_VIDEOS/" 2>/dev/null)" \
            || fail "Installation cancelled - no videos folder was chosen."
    elif [ -t 0 ]; then
        read -r -p "Videos folder [$DEFAULT_VIDEOS]: " VIDEOS
        VIDEOS="${VIDEOS:-$DEFAULT_VIDEOS}"
    else
        VIDEOS="$DEFAULT_VIDEOS"
    fi
    VIDEOS="${VIDEOS/#\~/$HOME}"
    mkdir -p "$VIDEOS" 2>/dev/null || fail "Could not use the folder: $VIDEOS"
fi

# ---------- 3. stop a running copy so files can be replaced ----------
pkill -f "$APP/main.py" 2>/dev/null
pkill -f "python3 main.py" 2>/dev/null
sleep 0.5

# ---------- 4. copy the program ----------
say "Installing to $APP ..."
mkdir -p "$APP" || fail "Could not create $APP"
rm -rf "$APP/static" "$APP/lib" "$APP/ffmpeg"
cp -r "$HERE/app/static" "$APP/static" &&
cp "$HERE/app/main.py" "$HERE/app/config.py" "$HERE/app/requirements.txt" "$APP/" &&
cp "$HERE/extras/homeflix.svg" "$APP/homeflix.svg" &&
cp "$HERE/extras/env.example" "$APP/.env.example" &&
cp "$HERE/extras/uninstall.sh" "$APP/Uninstall Home Flix.sh" &&
cp "$HERE/VERSION" "$APP/VERSION" || fail "Could not copy the program files. Is the disk full?"
chmod +x "$APP/Uninstall Home Flix.sh"
if [ -d "$HERE/app/ffmpeg" ]; then
    cp -r "$HERE/app/ffmpeg" "$APP/ffmpeg" && chmod +x "$APP/ffmpeg/ffmpeg"
fi

# ---------- 5. unpack the bundled Python packages (a wheel is just a zip file) ----------
mkdir -p "$APP/lib"
if [ -d "$HERE/wheels/$PYTAG" ]; then
    python3 - "$HERE/wheels/$PYTAG" "$APP/lib" <<'PY' || fail "Could not unpack the bundled Python packages."
import sys, zipfile, pathlib
src, dest = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
for whl in sorted(src.glob("*.whl")):
    with zipfile.ZipFile(whl) as z:
        z.extractall(dest)
PY
else
    say "No bundled packages for $PYTAG - trying to download them (needs internet)..."
    python3 -m pip install --quiet --target "$APP/lib" -r "$APP/requirements.txt" \
        || fail "This computer's Python ($PYTAG) is not bundled and downloading failed.\nConnect to the internet and try again."
fi

# quick self-test: can the server code be imported?
( cd "$APP" && PYTHONPATH="$APP/lib" PYTHONNOUSERSITE=1 python3 -c "import fastapi, uvicorn, dotenv, pydantic" ) 2>/dev/null \
    || fail "The installed packages do not work with this computer's Python ($PYTAG).\nPlease tell whoever gave you this installer."

# ---------- 6. settings ----------
if [ ! -f "$EXISTING_ENV" ]; then
    printf '# Home Flix settings (see .env.example for more)\nVIDEOS_DIR="%s"\n' "$VIDEOS" > "$EXISTING_ENV"
fi

# ---------- 7. launcher ----------
cat > "$APP/homeflix.sh" <<'LAUNCH'
#!/usr/bin/env bash
# Starts Home Flix in the background and opens it in your web browser.
APP="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$APP" || exit 1
export PYTHONPATH="$APP/lib" PYTHONNOUSERSITE=1 PYTHONUNBUFFERED=1
# keep the log small
if [ -f homeflix.log ] && [ "$(stat -c %s homeflix.log 2>/dev/null || echo 0)" -gt 1000000 ]; then
    tail -c 200000 homeflix.log > homeflix.log.tmp && mv homeflix.log.tmp homeflix.log
fi
exec python3 main.py >> homeflix.log 2>&1
LAUNCH
chmod +x "$APP/homeflix.sh"

# ---------- 8. menu entry + desktop icon ----------
make_desktop_file() {  # $1 = destination, $2 = extra lines
    cat > "$1" <<DESK
[Desktop Entry]
Type=Application
Version=1.0
Name=Home Flix
Comment=Your home videos, Netflix style
Exec="$APP/homeflix.sh"
Icon=$APP/homeflix.svg
Terminal=false
Categories=AudioVideo;Video;Player;
$2
DESK
    chmod +x "$1"
}
mkdir -p "$HOME/.local/share/applications"
make_desktop_file "$HOME/.local/share/applications/homeflix.desktop" ""
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$HOME/.local/share/applications" 2>/dev/null

DESKTOP_DIR="$(xdg-user-dir DESKTOP 2>/dev/null || echo "$HOME/Desktop")"
if [ -d "$DESKTOP_DIR" ]; then
    make_desktop_file "$DESKTOP_DIR/Home Flix.desktop" ""
    # Mint/Nemo needs the icon marked as trusted, otherwise it shows a warning when double-clicked
    gio set "$DESKTOP_DIR/Home Flix.desktop" metadata::trusted true 2>/dev/null
fi

# ---------- 9. optional: start at login ----------
if ask "Open Home Flix automatically every time you log in to this computer?"; then
    mkdir -p "$HOME/.config/autostart"
    make_desktop_file "$HOME/.config/autostart/homeflix.desktop" ""
else
    rm -f "$HOME/.config/autostart/homeflix.desktop"
fi

# ---------- 10. done ----------
if ask "Home Flix $VERSION is installed!\n\nYou can start it from the 'Home Flix' icon on your desktop or in the menu (Sound & Video).\n\nOpen it now?"; then
    nohup "$APP/homeflix.sh" >/dev/null 2>&1 &
    disown 2>/dev/null
fi
exit 0
