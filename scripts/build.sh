#!/usr/bin/env bash
# Build Backgrounds.app (release), sign it, install to /Applications and launch it.
set -euo pipefail
cd "$(dirname "$0")/.."
# Signing: ad-hoc ("-") by default. To sign with your own certificate (keeps macOS permissions like
# Documents access across rebuilds), set SIGN_IDENTITY or put `SIGN_IDENTITY=<cert SHA-1 or name>`
# in scripts/signing.local (git-ignored). List yours with: security find-identity -v -p codesigning
[ -f scripts/signing.local ] && . scripts/signing.local
IDENTITY="${SIGN_IDENTITY:--}"
APP=dist/Backgrounds.app

swift build -c release
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Backgrounds "$APP/Contents/MacOS/Backgrounds"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ ! -f Resources/AppIcon.icns ]; then
  tmp=$(mktemp -d)/AppIcon.iconset
  swift scripts/make_icon.swift "$tmp"
  iconutil -c icns "$tmp" -o Resources/AppIcon.icns
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
xattr -cr "$APP"
codesign --force --options runtime --timestamp=none --sign "$IDENTITY" "$APP"

osascript -e 'quit app "Backgrounds"' >/dev/null 2>&1 || true
sleep 1
rm -rf /Applications/Backgrounds.app
cp -R "$APP" /Applications/Backgrounds.app
open /Applications/Backgrounds.app
echo "Installed /Applications/Backgrounds.app"
