#!/bin/bash
# Opens the .dmg the way a person would, starts Scrye and checks that it is still running,
# with nothing in its crash log, 20 seconds later. Used by the release workflow.
#
#     packaging/macos/smoke-test.sh dist/Scrye-v1.22.0-osx-arm64.dmg [screenshot.png]
#
# It cannot see what Gatekeeper says to someone who downloaded the file: that is only asked
# about files a browser marked as downloaded.
set -euo pipefail

dmg=${1:?usage: smoke-test.sh file.dmg [screenshot.png]}
work=$(mktemp -d)
pid=
cleanup() {
    [ -z "$pid" ] || kill "$pid" 2>/dev/null || true
    hdiutil detach "$work/mnt" >/dev/null 2>&1 || true
    rm -rf "${work:?}/Scrye.app" "${work:?}/home"
}
trap cleanup EXIT

mkdir "$work/mnt" "$work/home"
hdiutil attach "$dmg" -nobrowse -readonly -mountpoint "$work/mnt"
cp -R "$work/mnt/Scrye.app" "$work/Scrye.app"
codesign --verify --deep --strict "$work/Scrye.app"
[ -n "$(ls "$work/Scrye.app/Contents/Resources/plugins")" ] || { echo "No plugins in the app" >&2; exit 1; }

# A home folder of its own, so a run on someone's own Mac leaves their profiles alone. macOS
# itself goes by the second name. Crash logs are looked for in the real one too, in case.
touch "$work/started"
support="$HOME/Library/Application Support/Scrye"
HOME=$work/home CFFIXED_USER_HOME=$work/home "$work/Scrye.app/Contents/MacOS/Scrye.App" > "$work/output.txt" 2>&1 &
pid=$!
sleep 20

ok=yes
kill -0 "$pid" 2>/dev/null || { ok=no; echo "Scrye is not running any more." >&2; pid=; }
crash=$(find "$work/home" "$support" -name 'crash-*.log' -newer "$work/started" 2>/dev/null | head -1 || true)
[ -z "$crash" ] || { ok=no; echo "Scrye wrote a crash log:" >&2; cat "$crash" >&2; }
[ -z "${2:-}" ] || screencapture -x "$2" || echo "No screenshot: this session has no screen."
cat "$work/output.txt"
[ "$ok" = yes ] || exit 1
echo "Scrye started and kept running."
