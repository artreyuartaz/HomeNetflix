#!/usr/bin/env bash
# Removes Home Flix from this computer. Your videos are never touched.
APP="$HOME/.local/share/HomeFlix"

HAVE_ZENITY=0
command -v zenity >/dev/null 2>&1 && { [ -n "${DISPLAY:-}" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; } && HAVE_ZENITY=1
ask() {
    if [ $HAVE_ZENITY = 1 ]; then zenity --question --no-wrap --title="Home Flix" --text="$1" 2>/dev/null
    elif [ -t 0 ]; then read -r -p "$(echo -e "$1") [y/N] " a; [[ "$a" =~ ^[Yy] ]]
    else return 1; fi
}

ask "Remove Home Flix from this computer?\n\n(Your video files are not touched.)" || exit 0

pkill -f "$APP/main.py" 2>/dev/null
pkill -f "python3 main.py" 2>/dev/null
sleep 0.5

DESKTOP_DIR="$(xdg-user-dir DESKTOP 2>/dev/null || echo "$HOME/Desktop")"
rm -f "$HOME/.local/share/applications/homeflix.desktop" \
      "$HOME/.config/autostart/homeflix.desktop" \
      "$DESKTOP_DIR/Home Flix.desktop"

if ask "Also delete your watch history, resume points and settings?\n\nChoose 'No' to keep them in case you reinstall later."; then
    rm -rf "$APP"
else
    # keep only the user's own data
    find "$APP" -mindepth 1 -maxdepth 1 ! -name history.json ! -name prefs.json ! -name .env -exec rm -rf {} +
fi

if [ $HAVE_ZENITY = 1 ]; then zenity --info --no-wrap --title="Home Flix" --text="Home Flix has been removed." 2>/dev/null; else echo "Home Flix has been removed."; fi
