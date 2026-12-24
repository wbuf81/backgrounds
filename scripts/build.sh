#!/usr/bin/env bash
# Build Backgrounds.app (release), sign it, install to /Applications and launch it.
# INSTALL=0 only builds dist/Backgrounds.app. UNIVERSAL=1 builds for Apple silicon and Intel.
set -euo pipefail
cd "$(dirname "$0")/.."
# Signing: ad-hoc ("-") by default. To sign with your own certificate (keeps macOS permissions like
# Documents access across rebuilds), set SIGN_IDENTITY or put `SIGN_IDENTITY=<cert SHA-1 or name>`
# in scripts/signing.local (git-ignored). List yours with: security find-identity -v -p codesigning
if [ -z "${SIGN_IDENTITY:-}" ] && [ -f scripts/signing.local ]; then . scripts/signing.local; fi
IDENTITY="${SIGN_IDENTITY:--}"
APP=dist/Backgrounds.app

if [ "${UNIVERSAL:-0}" = 1 ]; then
  swift build -c release --arch arm64 --arch x86_64
  BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Backgrounds"
else
  swift build -c release
  BIN=.build/release/Backgrounds
fi
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Backgrounds"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ ! -f Resources/AppIcon.icns ]; then
  tmp=$(mktemp -d)/AppIcon.iconset
  swift scripts/make_icon.swift Resources/AppIcon-source.png "$tmp"
  iconutil -c icns "$tmp" -o Resources/AppIcon.icns
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
xattr -cr "$APP"
codesign --force --options runtime --timestamp=none --sign "$IDENTITY" "$APP"
[ "${INSTALL:-1}" = 1 ] || { echo "Built $APP"; exit 0; }

osascript -e 'quit app "Backgrounds"' >/dev/null 2>&1 || true
sleep 1
rm -rf /Applications/Backgrounds.app
cp -R "$APP" /Applications/Backgrounds.app
open /Applications/Backgrounds.app
echo "Installed /Applications/Backgrounds.app"
