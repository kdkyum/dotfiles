#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

mkdir -p "$HOME/.gemini/config/hooks" "$HOME/.gemini/antigravity-cli"

install -m 0644 "$SCRIPT_DIR/config/hooks.json" "$HOME/.gemini/config/hooks.json"
install -m 0755 "$SCRIPT_DIR/config/hooks/tmux-notify.sh" "$HOME/.gemini/config/hooks/tmux-notify.sh"

SETTINGS_SRC="$SCRIPT_DIR/antigravity-cli/settings.json"
SETTINGS_DST="$HOME/.gemini/antigravity-cli/settings.json"
if [ -f "$SETTINGS_DST" ] && command -v jq >/dev/null 2>&1; then
  tmp=$(mktemp)
  # Apply repo settings while preserving machine-local keys such as trustedWorkspaces.
  jq -s '.[0] + .[1]' "$SETTINGS_DST" "$SETTINGS_SRC" > "$tmp" && mv "$tmp" "$SETTINGS_DST"
else
  install -m 0644 "$SETTINGS_SRC" "$SETTINGS_DST"
fi

echo "Installed Antigravity (gemini) settings & notification hooks:"
echo "  - $HOME/.gemini/config/hooks.json"
echo "  - $HOME/.gemini/config/hooks/tmux-notify.sh"
echo "  - $SETTINGS_DST"
