#!/usr/bin/env bash
# menu: Hyprland: set keyboard layout by code (us, ua, ru, pl)
#
# Sets every keyboard to the matching layout index and shows the
# artem.layout-osd popup when running on Omarchy.
set -euo pipefail

if [[ $# -eq 1 ]]; then
  layout_code="$1"
  fallback_index=""
elif [[ $# -ge 2 ]]; then
  fallback_index="$1"
  layout_code="$2"
else
  echo "Usage: $0 <layout-code> | $0 <layout-index> <layout-code>" >&2
  exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
  notify-send "Keyboard layout" "jq is not installed" || true
  exit 1
fi

main='.keyboards | (map(select(.main)) + .)[0]'
idx=$(hyprctl -j devices | jq -r --arg code "$layout_code" "$main | (.layout | split(\",\") | index(\$code)) // empty")

if [[ -z "$idx" ]]; then
  if [[ "$fallback_index" =~ ^[0-9]+$ ]]; then
    idx="$fallback_index"
  else
    notify-send "Keyboard layout" "Layout '$layout_code' not configured" || true
    exit 1
  fi
fi

hyprctl switchxkblayout all "$idx" >/dev/null

if command -v omarchy-shell >/dev/null 2>&1; then
  kb=$(hyprctl -j devices | jq -c "$main")
  payload=$(jq -c '{
    layouts: (.layout | ascii_upcase | split(",")),
    index: .active_layout_index,
    duration: 1200
  }' <<<"$kb")
  omarchy-shell -q shell summon artem.layout-osd "$payload" >/dev/null || true
fi
