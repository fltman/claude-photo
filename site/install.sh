#!/bin/zsh
# Installs Claude Drop: the notarized app into ~/Applications, `claude-drop` into ~/.local/bin
# and the /photo skill into ~/.claude/skills. No admin rights needed.
#   curl -fsSL https://bjarby.com/claude-photo/install.sh | zsh
# Source: https://github.com/fltman/claude-drop
set -euo pipefail

VERSION=1.0
SHA256=952804495a7ec1bf7a14f47dc9bb43d55b477326730eb4df8ff88c9031028ca2
URL="https://bjarby.com/claude-photo/download/ClaudeDrop-$VERSION.zip"
DEST="$HOME/Applications"

[[ "$(uname)" == Darwin ]] || { echo "Claude Drop runs on macOS only." >&2; exit 1; }
MAJOR=$(sw_vers -productVersion | cut -d. -f1)
(( MAJOR >= 14 )) || { echo "Claude Drop needs macOS 14 or later." >&2; exit 1; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "→ downloading Claude Drop $VERSION"
curl -fsSL "$URL" -o "$TMP/ClaudeDrop.zip"
GOT=$(shasum -a 256 "$TMP/ClaudeDrop.zip" | cut -d' ' -f1)
[[ "$GOT" == "$SHA256" ]] || { echo "✗ checksum mismatch (expected $SHA256, got $GOT). Nothing was installed." >&2; exit 1; }

ditto -x -k "$TMP/ClaudeDrop.zip" "$TMP"
APP="$TMP/ClaudeDrop.app"
spctl --assess --type execute "$APP" 2>/dev/null || { echo "✗ Gatekeeper does not accept the app. Nothing was installed." >&2; exit 1; }

mkdir -p "$DEST"
rm -rf "$DEST/ClaudeDrop.app"
ditto "$APP" "$DEST/ClaudeDrop.app"
echo "→ installed $DEST/ClaudeDrop.app"

"$DEST/ClaudeDrop.app/Contents/MacOS/claude-drop" install
