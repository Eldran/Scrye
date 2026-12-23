#!/bin/sh
# Adds Scrye to your applications menu, with its icon. Optional: Scrye runs without it.
#
#     sh install-desktop-entry.sh            add it
#     sh install-desktop-entry.sh --remove   take it away again
#
# Everything goes in your home folder; no root needed. The entry points at the folder this
# script is in, so run it again if you move Scrye.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
data=${XDG_DATA_HOME:-"$HOME/.local/share"}
entry=$data/applications/scrye.desktop
icon=$data/icons/hicolor/256x256/apps/scrye.png

if [ "${1:-}" = "--remove" ]; then
    rm -f "$entry" "$icon"
    echo "Removed Scrye from the applications menu."
    exit 0
fi

if [ ! -f "$here/Scrye.App" ]; then
    echo "Scrye.App is not in $here - run this from the folder you unpacked." >&2
    exit 1
fi

# Exec is quoted, and inside the quotes \ " ` $ need a backslash. A desktop file then reads
# backslashes once more itself, so every one is doubled; % is a field code there.
path=$(printf '%s' "$here/Scrye.App" |
    sed -e 's/\\/\\\\\\\\/g' -e 's/["`$]/\\\\&/g' -e 's/%/%%/g')

mkdir -p "$(dirname "$entry")" "$(dirname "$icon")"
cp "$here/scrye.png" "$icon"
cat > "$entry" <<END
[Desktop Entry]
Type=Application
Name=Scrye
Comment=MUD client
Exec="$path"
Icon=scrye
Terminal=false
Categories=Game;RolePlaying;
StartupWMClass=Scrye.App
END
update-desktop-database "$data/applications" 2>/dev/null || true
echo "Scrye is in your applications menu."
