#!/bin/bash
# A downloadable, notarized Claude Photo: dist/ClaudePhoto-<version>.zip (+ .sha256),
# copied into site/download/ with the version, size and checksum updated in site/.
#
# The upload uses the account signed in under Xcode › Settings › Accounts (team V783A2L763); no password here.
# 1. Archive with Developer ID and hardened runtime (project from project.yml via xcodegen).
# 2. xcodebuild -exportArchive with destination "upload" sends the app to Apple's notary service.
# 3. Once Apple is done, stapler staples the ticket onto a copy of the archived app (no account needed).
# 4. Check (stapler, codesign, Gatekeeper, the bundled skill, a dry run of the tool) and zip.
# --fetch: the archive is already uploaded; just wait for Apple, fetch, check and pack.
#
# New version: bump MARKETING_VERSION (and CURRENT_PROJECT_VERSION) in project.yml first.
set -euo pipefail
cd "$(dirname "$0")/.."
FETCH=0; [ "${1:-}" = "--fetch" ] && FETCH=1

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
TEAM=V783A2L763
NAME=ClaudePhoto
RELEASE=build/release
ARCHIVE="$RELEASE/$NAME.xcarchive"

if [ "$FETCH" = 0 ]; then
  xcodegen generate --quiet
  rm -rf "$RELEASE"; mkdir -p "$RELEASE" dist

  echo "→ archiving"
  xcodebuild -project "$NAME.xcodeproj" -scheme "$NAME" -configuration Release \
      -destination 'generic/platform=macOS' -archivePath "$ARCHIVE" \
      CODE_SIGN_IDENTITY="Developer ID Application" DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Manual \
      -quiet archive
fi
IN_ARCHIVE="$ARCHIVE/Products/Applications/$NAME.app"
VERSION=$(plutil -extract CFBundleShortVersionString raw "$IN_ARCHIVE/Contents/Info.plist")
BUILD=$(plutil -extract CFBundleVersion raw "$IN_ARCHIVE/Contents/Info.plist")

if [ "$FETCH" = 0 ]; then
  cat > "$RELEASE/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>$TEAM</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Developer ID Application</string>
</dict></plist>
PLIST

  echo "→ sending $VERSION ($BUILD) to Apple's notary service with Xcode's account"
  xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist "$RELEASE/ExportOptions.plist" \
      -exportPath "$RELEASE/uploaded" -allowProvisioningUpdates
fi

echo "→ waiting for Apple (usually a few minutes)"
# Staple the ticket onto a copy of the archived app: it carries the same signature Apple notarized,
# and stapler needs no account (xcodebuild -exportNotarizedApp does, and fails if Xcode's login lapses).
rm -rf "$RELEASE/notarized"; mkdir -p "$RELEASE/notarized"
ditto "$IN_ARCHIVE" "$RELEASE/notarized/$NAME.app"
for i in $(seq 1 60); do
  if xcrun stapler staple "$RELEASE/notarized/$NAME.app" >"$RELEASE/staple.log" 2>&1; then
    break
  fi
  [ "$i" = 60 ] && { echo "✗ no notarization ticket after 30 min:"; tail -5 "$RELEASE/staple.log"; exit 1; }
  /bin/sleep 30
done

APP="$RELEASE/notarized/$NAME.app"
echo "→ checking"
xcrun stapler validate "$APP"
codesign --verify --deep --strict "$APP"
SIG=$(codesign -dvv "$APP" 2>&1)   # into a variable first: grep -q closing the pipe trips pipefail
grep -q "Authority=Developer ID Application" <<<"$SIG" || { echo "✗ not Developer ID signed"; exit 1; }
grep -q "flags=.*runtime" <<<"$SIG" || { echo "✗ no hardened runtime"; exit 1; }
[ -f "$APP/Contents/Resources/skill/SKILL.md" ] || { echo "✗ the skill is missing from the app"; exit 1; }
HELP=$("$APP/Contents/MacOS/claude-photo" --help)
grep -q "claude-photo install" <<<"$HELP" || { echo "✗ the tool does not run"; exit 1; }
spctl --assess --type execute -vv "$APP" 2>&1 | tee "$RELEASE/gatekeeper.log"
grep -q 'Notarized Developer ID' "$RELEASE/gatekeeper.log" || { echo "✗ Gatekeeper does not see the app as notarized"; exit 1; }

ZIP="dist/$NAME-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
(cd dist && shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")
echo "✓ notarized and stapled: $ZIP"

# The website: replace the download with this version and update version, size and checksum.
if [ -d site ]; then
  rm -f site/download/$NAME-*.zip site/download/$NAME-*.zip.sha256
  mkdir -p site/download
  cp "$ZIP" "$ZIP.sha256" site/download/
  SIZE=$(du -k "$ZIP" | awk '{ if ($1 < 1024) printf "%d KB", $1; else printf "%.1f MB", $1/1024 }')
  SHA=$(cut -d' ' -f1 "$ZIP.sha256")
  sed -i '' -E \
      -e "s/$NAME-[0-9][0-9.]*\.zip/$NAME-$VERSION.zip/g" \
      -e "s/(data-version>)[^<]*/\1$VERSION/g" \
      -e "s/(data-size>)[^<]*/\1$SIZE/g" \
      -e "s/(data-sha>)[^<]*/\1$SHA/g" \
      site/index.html
  sed -i '' -E \
      -e "s/^VERSION=.*/VERSION=$VERSION/" \
      -e "s/^SHA256=.*/SHA256=$SHA/" \
      site/install.sh
  echo "✓ site/ updated: download/$NAME-$VERSION.zip ($SIZE)"
fi
