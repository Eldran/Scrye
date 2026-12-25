#!/bin/bash
# Builds Scrye.app, for Apple silicon and Intel Macs alike, and packs it in a .dmg. Needs a
# Mac with Xcode's command line tools, and the .NET 10 SDK.
#
#     packaging/macos/make-app.sh              version from Directory.Build.props
#     packaging/macos/make-app.sh v1.22.0      another version in the file name
#
# The result is dist/Scrye-<version>-macos.dmg.
#
# Inside are both Scryes, Scrye-arm64 and Scrye-x64, and a small Scrye that starts the right
# one (launcher.c says why). They share the libraries and the plugins.
#
# The signature is "ad-hoc": it has no developer behind it. Apple silicon refuses to run
# code with no signature at all, so it has to be there, but it does not satisfy Gatekeeper -
# whoever downloads the app has to allow it once in System Settings. Getting rid of that
# takes a Developer ID certificate (sign with it, --options runtime, and an entitlement for
# JIT, which .NET needs) and then notarytool and stapler on the .dmg.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
version=$(sed -n 's:.*<Version>\(.*\)</Version>.*:\1:p' "$root/Directory.Build.props")
[ -n "$version" ] || { echo "No <Version> in Directory.Build.props" >&2; exit 1; }
label=${1:-v$version}

work=$(mktemp -d)
trap 'rm -rf "${work:?}"' EXIT
app=$work/image/Scrye.app
macos=$app/Contents/MacOS
resources=$app/Contents/Resources
mkdir -p "$macos" "$resources" "$root/dist"

# Given here and not only in the profile, these reach the projects Scrye.App references too,
# whose .pdb and .xml files would otherwise land among the code.
for arch in arm64 x64; do
    dotnet publish "$root/src/Scrye.App/Scrye.App.csproj" \
        -p:PublishProfile="osx-$arch" -p:PublishDir="$work/$arch/" \
        -p:DebugType=none -p:PublishReferencesDocumentationFiles=false
    mv "$work/$arch/Scrye.App" "$macos/Scrye-$arch"
done
clang -Os -Wall -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 \
    "$here/launcher.c" -o "$macos/Scrye"

# Most libraries come with both kinds of code in them and are the same file twice. One that
# is not gets its two halves joined.
mv "$work/arm64/plugins" "$work/plugins"
rm -rf "${work:?}/x64/plugins"
for lib in "$work"/arm64/*; do
    name=$(basename "$lib")
    other=$work/x64/$name
    [ -f "$other" ] || { echo "Only in the Apple silicon build: $name" >&2; exit 1; }
    if cmp -s "$lib" "$other"; then mv "$lib" "$macos/$name"
    else lipo -create "$lib" "$other" -output "$macos/$name"; fi
    rm -f "$lib" "$other"
done
left=$(ls -A "$work/x64")
[ -z "$left" ] || { echo "Only in the Intel build: $left" >&2; exit 1; }

# Only code stays in Contents/MacOS. Scrye looks for the plugins in Resources when it runs
# from an .app (BundledPlugins.cs).
mv "$work/plugins" "$resources/plugins"
cp "$here/Scrye.icns" "$resources/Scrye.icns"
sed "s/@VERSION@/$version/g" "$here/Info.plist" > "$app/Contents/Info.plist"
chmod 755 "$macos/Scrye" "$macos/Scrye-arm64" "$macos/Scrye-x64"

stray=$(find "$macos" -type f ! -name Scrye ! -name Scrye-arm64 ! -name Scrye-x64 ! -name '*.dylib')
if [ -n "$stray" ]; then
    echo "Not code, so it does not belong in Contents/MacOS:" >&2
    echo "$stray" >&2
    exit 1
fi
for lib in "$macos"/*.dylib "$macos/Scrye"; do
    for arch in arm64 x86_64; do
        lipo "$lib" -verify_arch "$arch" || { echo "No $arch code in $lib" >&2; exit 1; }
    done
done

# Inside out: the libraries and the two Scryes first, then the app that contains them.
for code in "$macos"/*.dylib "$macos/Scrye-arm64" "$macos/Scrye-x64"; do codesign --force --sign - "$code"; done
codesign --force --sign - "$app"
codesign --verify --deep --strict --verbose=2 "$app"

# The usual window: Scrye on one side, a shortcut to drag it onto on the other.
ln -s /Applications "$work/image/Applications"
dmg=$root/dist/Scrye-$label-macos.dmg
# hdiutil fails now and then with "Resource busy" on a build server. Trying again is the cure.
for try in 1 2 3 4; do
    if hdiutil create -ov -volname Scrye -srcfolder "$work/image" -fs HFS+ -format UDZO "$dmg"; then break; fi
    [ "$try" -lt 4 ] || exit 1
    sleep 5
done
echo "Done: $dmg"
