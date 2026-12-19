#!/usr/bin/env bash
# Publish a release: scripts/release.sh 1.2
# Bumps the version in Info.plist, runs the tests, builds a universal ad-hoc-signed app, zips it,
# commits + tags v<version>, pushes, and creates the GitHub release with the zip attached.
# The app's update check reads that release, so everyone running an older version is told about it.
set -euo pipefail
cd "$(dirname "$0")/.."

V="${1:-}"
[[ "$V" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || { echo "usage: scripts/release.sh <version, e.g. 1.2>"; exit 1; }
[ "$(git branch --show-current)" = main ] || { echo "Release from main."; exit 1; }
git diff --quiet && git diff --cached --quiet || { echo "Commit or stash your changes first."; exit 1; }
git fetch -q origin main
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "main isn't in sync with origin/main."; exit 1; }
if git rev-parse -q --verify "refs/tags/v$V" >/dev/null || gh release view "v$V" >/dev/null 2>&1; then
  echo "v$V already exists."; exit 1
fi

PLIST=Resources/Info.plist
OLD=$(plutil -extract CFBundleShortVersionString raw "$PLIST")
BUILD=$(( $(plutil -extract CFBundleVersion raw "$PLIST") + 1 ))
echo "Releasing $OLD → $V (build $BUILD)"
plutil -replace CFBundleShortVersionString -string "$V" "$PLIST"
plutil -replace CFBundleVersion -string "$BUILD" "$PLIST"
trap 'git checkout -- "$PLIST" 2>/dev/null || true' ERR

swift test
# Ad-hoc signed on purpose: a personal development certificate would put your name in a public download.
SIGN_IDENTITY=- UNIVERSAL=1 INSTALL=0 scripts/build.sh
ZIP="dist/Backgrounds-$V.zip"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent dist/Backgrounds.app "$ZIP"

git commit -q -m "Release $V" -- "$PLIST"
trap - ERR
git tag "v$V"
git push -q origin main "v$V"

NOTES=$(mktemp)
cat > "$NOTES" <<NOTES_END
**Install or update:** download **Backgrounds-$V.zip**, unzip it, and drag **Backgrounds** into Applications (replace the old one). Your library, rotation and settings are kept.

The app is not notarized by Apple, so the first time you open a downloaded copy macOS blocks it. Go to **System Settings → Privacy & Security** and click **Open Anyway**, or run \`xattr -dr com.apple.quarantine /Applications/Backgrounds.app\`.

Requires macOS 26.
NOTES_END
gh release create "v$V" "$ZIP" --title "Backgrounds $V" --notes-file "$NOTES" --generate-notes
rm -f "$NOTES"
echo "Released v$V"
