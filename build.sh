#!/bin/bash
# Builds Hrana.app
#
#   ./build.sh               for this Mac, in build/
#   ./build.sh --universal   for Apple silicon and Intel, in dist/ with a zip next to it
#
# The app is signed without a certificate, so macOS sees every build as a new app and the permission has to be
# given again. KEEP_PERMISSION=1 avoids that: macOS then recognises the app by its identifier alone. Any other
# program on the Mac could use the same identifier and get the permission too, so use it only while developing.
set -euo pipefail
cd "$(dirname "$0")"

options=(-c release)
folder=build
if [ "${1:-}" = "--universal" ]; then
  options+=(--arch arm64 --arch x86_64)
  folder=dist
fi
if [ "$folder" = dist ] && [ "${KEEP_PERMISSION:-}" = "1" ]; then
  echo "KEEP_PERMISSION is only for your own Mac, not for a build to give to others." >&2
  exit 1
fi
swift build "${options[@]}"

app="$folder/Hrana.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build "${options[@]}" --show-bin-path)/Hrana" "$app/Contents/MacOS/Hrana"
# The debug symbols contain the full paths of the source files, with the name of the person who built the app.
strip -S "$app/Contents/MacOS/Hrana"
if grep -aqF "$PWD" "$app/Contents/MacOS/Hrana"; then
  echo "The app still contains the path $PWD" >&2
  exit 1
fi
cp Resources/Info.plist "$app/Contents/Info.plist"
cp -R Resources/AppIcon.icns Resources/*.lproj "$app/Contents/Resources/"

signing=(--force --sign - --identifier local.hrana)
[ "${KEEP_PERMISSION:-}" = "1" ] && signing+=(-r='designated => identifier "local.hrana"')
codesign "${signing[@]}" "$app"
codesign --verify --strict "$app"
echo "Built $PWD/$app"

if [ "${1:-}" = "--universal" ]; then
  version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
  zip="$folder/Hrana-$version.zip"
  rm -f "$zip"
  ditto -c -k --norsrc --noextattr --keepParent "$app" "$zip"
  echo "Packed $PWD/$zip"
  shasum -a 256 "$zip"
fi
