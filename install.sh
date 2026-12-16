#!/bin/zsh
# Builds ClaudeDrop.app, puts `claude-drop` on your PATH and installs the /foto skill for Claude Code.
set -euo pipefail
cd "${0:A:h}"

./build.sh >/dev/null
BIN="$PWD/build/ClaudeDrop.app/Contents/MacOS/claude-drop"

mkdir -p "$HOME/.local/bin" "$HOME/.claude/skills"
ln -sfn "$BIN" "$HOME/.local/bin/claude-drop"
ln -sfn "$PWD/skill" "$HOME/.claude/skills/foto"

echo "Installed:"
echo "  ~/.local/bin/claude-drop -> $BIN"
echo "  ~/.claude/skills/foto    -> $PWD/skill"
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) echo "Note: ~/.local/bin is not on your PATH. Add it, e.g. in ~/.zshrc:  export PATH=\"\$HOME/.local/bin:\$PATH\"" ;;
esac
