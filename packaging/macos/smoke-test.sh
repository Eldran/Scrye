#!/bin/bash
# Opens the .dmg the way a person would, starts Scrye, waits for its window, and checks that
# it is still running 10 seconds after that with nothing in its crash log. Used by the release
# workflow. Needs Xcode's command line tools (for has-window.swift).
#
#     packaging/macos/smoke-test.sh dist/Scrye-v1.22.0-macos.dmg arm64 [screenshot.png]
#     packaging/macos/smoke-test.sh dist/Scrye-v1.22.0-macos.dmg x86_64 [screenshot.png]
#
# The app holds a Scrye for each kind of Mac; the second word says which one to try. On an
# Apple silicon Mac x86_64 needs Rosetta, and an Intel Mac can only try x86_64.
#
# It cannot see what Gatekeeper says to someone who downloaded the file: that is only asked
# about files a browser marked as downloaded.
set -euo pipefail

usage="usage: smoke-test.sh file.dmg arm64|x86_64 [screenshot.png]"
dmg=${1:?$usage}
arch=${2:?$usage}
case "$arch" in arm64) expected=Scrye-arm64 ;; x86_64) expected=Scrye-x64 ;; *) echo "$usage" >&2; exit 1 ;; esac
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
pid=
cleanup() {
    [ -z "$pid" ] || kill "$pid" 2>/dev/null || true
    hdiutil detach "$work/mnt" >/dev/null 2>&1 || true
    rm -rf "${work:?}/Scrye.app" "${work:?}/home"
}
trap cleanup EXIT

mkdir "$work/mnt" "$work/home"
swiftc "$here/has-window.swift" -o "$work/has-window"
hdiutil attach "$dmg" -nobrowse -readonly -mountpoint "$work/mnt"
cp -R "$work/mnt/Scrye.app" "$work/Scrye.app"
codesign --verify --deep --strict "$work/Scrye.app"
[ -n "$(ls "$work/Scrye.app/Contents/Resources/plugins")" ] || { echo "No plugins in the app" >&2; exit 1; }

# A home folder of its own, so a run on someone's own Mac leaves their profiles alone. macOS
# itself goes by the second name. Crash logs are looked for in the real one too, in case.
touch "$work/started"
support="$HOME/Library/Application Support/Scrye"
HOME=$work/home CFFIXED_USER_HOME=$work/home arch "-$arch" "$work/Scrye.app/Contents/MacOS/Scrye" > "$work/output.txt" 2>&1 &
pid=$!

# Running is not enough: a first version of this test passed while the Dock icon was still
# bouncing and there was no window. The first start of the Intel build is slow on an Apple
# silicon Mac, which has to translate all of it, so it gets up to four minutes.
ok=yes
SECONDS=0
until "$work/has-window" "$pid"; do
    if ! kill -0 "$pid" 2>/dev/null; then break; fi
    if [ "$SECONDS" -ge 240 ]; then ok=no; echo "No window after $SECONDS seconds." >&2; break; fi
    sleep 2
done
[ "$ok" = no ] || echo "Waited $SECONDS seconds for the window."
sleep 10

kill -0 "$pid" 2>/dev/null || { ok=no; echo "Scrye is not running any more." >&2; pid=; }
if [ -n "$pid" ]; then
    # The path itself, because a title could be cut short.
    running=$(ps -ww -p "$pid" -o comm=)
    [ "$(basename "$running")" = "$expected" ] || { ok=no; echo "Expected $expected, but this runs: $running" >&2; }
fi
crash=$(find "$work/home" "$support" -name 'crash-*.log' -newer "$work/started" 2>/dev/null | head -1 || true)
[ -z "$crash" ] || { ok=no; echo "Scrye wrote a crash log:" >&2; cat "$crash" >&2; }
[ -z "${3:-}" ] || screencapture -x "$3" || echo "No screenshot: this session has no screen."
cat "$work/output.txt"
[ "$ok" = yes ] || exit 1
echo "$expected opened its window and kept running."
