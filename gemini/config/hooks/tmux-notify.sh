#!/bin/bash

# Notification failures must never interrupt Antigravity.
allow() {
  printf '{"decision":"allow"}\n'
  exit 0
}

command -v jq >/dev/null 2>&1 || allow
input=$(cat) || allow

# Extract metadata from the Stop hook stdin payload.
eval "$(printf '%s' "$input" | jq -r '
  "reason=" + ((.terminationReason // "") | @sh),
  "idle=" + (if .fullyIdle == false then "false" else "true" end),
  "err_msg=" + ((.error // "") | @sh),
  "transcript_path=" + ((.transcriptPath // "") | @sh),
  "direct_reply=" + ((.lastAssistantMessage // .last_assistant_message // "") | @sh),
  "last_prompt=" + ((.lastUserInput // "") | @sh)
' 2>/dev/null)" || allow

# Skip notifications when the user canceled or background tasks are still running.
if [ "$reason" = "USER_CANCELED" ] || [ "$idle" = "false" ]; then
  allow
fi

# Extract the latest assistant reply from transcript.jsonl (after the last USER_INPUT).
reply="$direct_reply"
if [ -z "$reply" ] && [ -n "$transcript_path" ] && [ -r "$transcript_path" ]; then
  reply=$(tail -n 60 "$transcript_path" 2>/dev/null | jq -sr '
    (map(.type == "USER_INPUT") | indices(true) | last // -1) as $last_user
    | .[$last_user + 1:]
    | map(select(.type == "PLANNER_RESPONSE" and ((.content // "") | length > 0)))
    | last
    | .content // ""
  ' 2>/dev/null || true)
fi

# Sanitize untrusted model/user text before it reaches a terminal sequence.
# Truncation uses Unicode code points rather than bytes, so UTF-8 remains valid.
alert=$(jq -ner \
  --arg reason "$reason" \
  --arg err "$err_msg" \
  --arg reply "$reply" \
  --arg prompt "$last_prompt" '
  def clean($limit):
    tostring
    | explode
    | map(
        if . == 59 then 44
        elif . < 32 or (. >= 127 and . <= 159) then 32
        else .
        end
      )
    | implode
    | gsub(" +"; " ")
    | sub("^ +"; "")
    | sub(" +$"; "")
    | explode
    | .[:$limit]
    | implode
    | sub(" +$"; "");

  def strip_md:
    gsub("\\[(?<label>[^\\]]+)\\]\\([^)]+\\)"; "\(.label)")
    | gsub("[*`#]+"; "");

  if ($reason == "ERROR") or ($err != "") then
    ($err | if . == "" then "Execution error" else . end | clean(120)) as $e
    | "[ERROR] \($e)"
  else
    ($reply | strip_md | clean(120)) as $msg
    | if $msg != "" then
        "[DONE] \($msg)"
      else
        ($prompt | clean(120)) as $p
        | if $p != "" then
            "[DONE] \($p)"
          else
            "[DONE] Antigravity finished"
          end
      end
  end
' 2>/dev/null) || allow

[ -n "$alert" ] || allow

title="Antigravity"
if [ -n "${SSH_CONNECTION:-}" ]; then
  short_host=$(hostname -s 2>/dev/null || hostname 2>/dev/null || true)
  short_host=$(printf '%s' "$short_host" | tr -cd 'A-Za-z0-9._-')
  [ -n "$short_host" ] && title="Antigravity@${short_host}"
fi

find_ancestor_tty() {
  local pid=$$ ppid tty
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
    read -r ppid tty < <(ps -o ppid=,tty= -p "$pid" 2>/dev/null || true)
    if [ -n "$tty" ] && [ "$tty" != "??" ] && [ "$tty" != "?" ] && [ -w "/dev/$tty" ]; then
      printf '/dev/%s\n' "$tty"
      return 0
    fi
    [ -n "$ppid" ] && [ "$ppid" -gt 1 ] 2>/dev/null || break
    pid=$ppid
  done
  return 1
}

sent=0

# 1. Inside tmux: send DCS-wrapped OSC 777 to the pane TTY so Ghostty receives it
#    even for background panes/windows (requires `set -g allow-passthrough all`).
if [ -n "${TMUX:-}" ] && [ -n "${TMUX_PANE:-}" ] && command -v tmux >/dev/null 2>&1; then
  pane_tty=$(tmux display-message -p -t "$TMUX_PANE" '#{pane_tty}' 2>/dev/null || true)
  if [ -n "$pane_tty" ] && [ -w "$pane_tty" ]; then
    printf '\033Ptmux;\033\033]777;notify;%s;%s\033\033\\\033\\' "$title" "$alert" > "$pane_tty" 2>/dev/null && sent=1
  fi
fi

# 2. Direct terminal (e.g., Ghostty without tmux): send raw OSC 777 to ancestor TTY.
if [ "$sent" -eq 0 ]; then
  target_tty=$(find_ancestor_tty 2>/dev/null || true)
  if [ -n "$target_tty" ] && [ -w "$target_tty" ]; then
    printf '\033]777;notify;%s;%s\033\\' "$title" "$alert" > "$target_tty" 2>/dev/null && sent=1
  fi
fi

# 3. Fallback on macOS when hook process has no controlling/ancestor TTY.
if [ "$sent" -eq 0 ] && command -v osascript >/dev/null 2>&1; then
  osascript -e 'on run argv' \
    -e 'display notification (item 2 of argv) with title (item 1 of argv)' \
    -e 'end run' \
    "$title" "$alert" >/dev/null 2>&1 || true
fi

allow
