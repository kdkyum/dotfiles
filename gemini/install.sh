#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

mkdir -p "$HOME/.gemini/config/hooks" "$HOME/.gemini/antigravity-cli"

install -m 0644 "$SCRIPT_DIR/config/hooks.json" "$HOME/.gemini/config/hooks.json"
install -m 0755 "$SCRIPT_DIR/config/hooks/tmux-notify.sh" "$HOME/.gemini/config/hooks/tmux-notify.sh"

SETTINGS_DST="$HOME/.gemini/antigravity-cli/settings.json"
if [ -f "$SETTINGS_DST" ] && command -v jq >/dev/null 2>&1; then
  tmp=$(mktemp)
  jq '. + {notifications: true}' "$SETTINGS_DST" > "$tmp" && mv "$tmp" "$SETTINGS_DST"
elif [ ! -f "$SETTINGS_DST" ]; then
  install -m 0644 "$SCRIPT_DIR/antigravity-cli/settings.json" "$SETTINGS_DST"
fi

echo "Installed Antigravity (gemini) notification hooks:"
echo "  - $HOME/.gemini/config/hooks.json"
echo "  - $HOME/.gemini/config/hooks/tmux-notify.sh"
echo "  - $SETTINGS_DST (notifications: true)"
