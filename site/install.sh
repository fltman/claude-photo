#!/bin/zsh
# Installs Claude Photo: the notarized app into ~/Applications, `claude-photo` into ~/.local/bin
# and the /photo skill into ~/.claude/skills. No admin rights needed.
#   curl -fsSL https://bjarby.com/claude-photo/install.sh | zsh
# Source: https://github.com/fltman/claude-photo
set -euo pipefail

VERSION=1.0
SHA256=580c47489108363d258c7a55ab4d0388db7172bc65f827661a6d73ec8c974c56
URL="https://bjarby.com/claude-photo/download/ClaudePhoto-$VERSION.zip"
DEST="$HOME/Applications"

[[ "$(uname)" == Darwin ]] || { echo "Claude Photo runs on macOS only." >&2; exit 1; }
MAJOR=$(sw_vers -productVersion | cut -d. -f1)
(( MAJOR >= 14 )) || { echo "Claude Photo needs macOS 14 or later." >&2; exit 1; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "→ downloading Claude Photo $VERSION"
curl -fsSL "$URL" -o "$TMP/ClaudePhoto.zip"
GOT=$(shasum -a 256 "$TMP/ClaudePhoto.zip" | cut -d' ' -f1)
[[ "$GOT" == "$SHA256" ]] || { echo "✗ checksum mismatch (expected $SHA256, got $GOT). Nothing was installed." >&2; exit 1; }

ditto -x -k "$TMP/ClaudePhoto.zip" "$TMP"
APP="$TMP/ClaudePhoto.app"
spctl --assess --type execute "$APP" 2>/dev/null || { echo "✗ Gatekeeper does not accept the app. Nothing was installed." >&2; exit 1; }

mkdir -p "$DEST"
rm -rf "$DEST/ClaudePhoto.app"
ditto "$APP" "$DEST/ClaudePhoto.app"
echo "→ installed $DEST/ClaudePhoto.app"

"$DEST/ClaudePhoto.app/Contents/MacOS/claude-photo" install
