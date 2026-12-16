#!/bin/zsh
# For working on claude-photo: builds from source and links the skill folder, so edits show up at once.
# Everyone else: download the notarized app from https://bjarby.com/claude-photo/ (or the GitHub release).
set -euo pipefail
cd "${0:A:h}"
BIN=$(./build.sh)
"$BIN" install >/dev/null
rm -rf "$HOME/.claude/skills/photo"
ln -sfn "$PWD/skill" "$HOME/.claude/skills/photo"
echo "Installed from source:"
echo "  ~/.local/bin/claude-photo -> $BIN"
echo "  ~/.claude/skills/photo   -> $PWD/skill"
