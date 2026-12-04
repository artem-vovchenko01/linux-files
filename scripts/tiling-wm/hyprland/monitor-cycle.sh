#!/usr/bin/env bash
# menu: Hyprland: focus or move the active window to the next monitor, with OSD
#
# Usage: monitor-cycle.sh focus|move
#   focus  focus the next monitor (left to right, then wraps)
#   move   move the active window to the next monitor and follow it
# Then shows the artem.display-osd hint on the monitor that now has focus.
set -euo pipefail

action="${1:-}"
case "$action" in
  focus) label="Focused" ;;
  move) label="Window moved here" ;;
  *) echo "Usage: $0 focus|move" >&2; exit 1 ;;
esac

# Same numbering as Pulpit's display hint: left to right, top to bottom.
mons=$(hyprctl -j monitors | jq -c 'map(select(.disabled | not)) | sort_by(.x, .y, .name)')
next=$(jq -c '(map(.focused) | index(true) // -1) as $i | .[($i + 1) % length]' <<<"$mons")
name=$(jq -r '.name' <<<"$next")
ws=$(jq -r '.activeWorkspace.id' <<<"$next")

if [[ "$action" == "focus" ]]; then
  hyprctl dispatch "hl.dsp.focus({ monitor = \"$name\" })" >/dev/null
elif [[ "$(hyprctl -j activewindow | jq -r '.address // empty')" ]]; then
  hyprctl dispatch "hl.dsp.window.move({ workspace = \"$ws\" })" >/dev/null
fi

command -v omarchy-shell >/dev/null 2>&1 || exit 0
payload=$(jq -c --arg focus "$name" --arg label "$label" '{
  mode: "focus",
  focus: $focus,
  label: $label,
  duration: 1200,
  displays: (to_entries | map({
    name: .value.name,
    number: (.key + 1),
    title: (.value.name as $n | (.value.make // "") as $mk | (.value.model // "") as $md
      | if $mk != "" and $md != "" then
          (if ($md | ascii_downcase | startswith($mk | split(" ")[0] | ascii_downcase))
           then $md else "\($mk) \($md)" end)
        else ($md + $mk) end
      | if . == "" then $n else . end),
    sub: "\(.value.width)×\(.value.height) · \((.value.scale * 100) | round)%",
    ws: .value.activeWorkspace.name
  }))
}' <<<"$mons")
omarchy-shell -q shell summon artem.display-osd "$payload" >/dev/null || true
