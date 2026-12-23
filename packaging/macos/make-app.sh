#!/bin/bash
# Builds Scrye.app and packs it in a .dmg. Needs a Mac and the .NET 10 SDK.
#
#     packaging/macos/make-app.sh osx-arm64            Apple silicon
#     packaging/macos/make-app.sh osx-x64              Intel
#     packaging/macos/make-app.sh osx-arm64 v1.22.0    with a version in the file name
#
# The result is dist/Scrye-<version>-<rid>.dmg.
#
# The signature is "ad-hoc": it has no developer behind it. Apple silicon refuses to run
# code with no signature at all, so it has to be there, but it does not satisfy Gatekeeper -
# whoever downloads the app has to allow it once in System Settings. Getting rid of that
# takes a Developer ID certificate (sign with it, --options runtime, and an entitlement for
# JIT, which .NET needs) and then notarytool and stapler on the .dmg.
set -euo pipefail

rid=${1:?usage: make-app.sh osx-arm64|osx-x64 [version-for-the-file-name]}
case "$rid" in osx-arm64 | osx-x64) ;; *) echo "Not a Mac build: $rid" >&2; exit 1 ;; esac

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
version=$(sed -n 's:.*<Version>\(.*\)</Version>.*:\1:p' "$root/Directory.Build.props")
[ -n "$version" ] || { echo "No <Version> in Directory.Build.props" >&2; exit 1; }
label=${2:-v$version}

work=$(mktemp -d)
trap 'rm -rf "${work:?}"' EXIT
app=$work/image/Scrye.app
macos=$app/Contents/MacOS
resources=$app/Contents/Resources
mkdir -p "$resources" "$root/dist"

# Given here and not only in the profile, these reach the projects Scrye.App references too,
# whose .pdb and .xml files would otherwise land among the code.
dotnet publish "$root/src/Scrye.App/Scrye.App.csproj" \
    -p:PublishProfile="$rid" -p:PublishDir="$macos/" \
    -p:DebugType=none -p:PublishReferencesDocumentationFiles=false

# Only code stays in Contents/MacOS. Scrye looks for the plugins in Resources when it runs
# from an .app (BundledPlugins.cs).
mv "$macos/plugins" "$resources/plugins"
cp "$here/Scrye.icns" "$resources/Scrye.icns"
sed "s/@VERSION@/$version/g" "$here/Info.plist" > "$app/Contents/Info.plist"
chmod 755 "$macos/Scrye.App"

stray=$(find "$macos" -type f ! -name 'Scrye.App' ! -name '*.dylib')
if [ -n "$stray" ]; then
    echo "Not code, so it does not belong in Contents/MacOS:" >&2
    echo "$stray" >&2
    exit 1
fi

# Inside out: the libraries first, then the app that contains them.
for lib in "$macos"/*.dylib; do codesign --force --sign - "$lib"; done
codesign --force --sign - "$app"
codesign --verify --deep --strict --verbose=2 "$app"

# The usual window: Scrye on one side, a shortcut to drag it onto on the other.
ln -s /Applications "$work/image/Applications"
dmg=$root/dist/Scrye-$label-$rid.dmg
# hdiutil fails now and then with "Resource busy" on a build server. Trying again is the cure.
for try in 1 2 3 4; do
    if hdiutil create -ov -volname Scrye -srcfolder "$work/image" -fs HFS+ -format UDZO "$dmg"; then break; fi
    [ "$try" -lt 4 ] || exit 1
    sleep 5
done
echo "Done: $dmg"
