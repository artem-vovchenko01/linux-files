#!/usr/bin/env bash
# menu: Hyprland: next keyboard layout, shown in a large popup at the top
#
# The popup is the artem.layout-osd shell plugin
# (~/linux-files/dotfiles/omarchy/plugins/). It lists all layouts and
# highlights the active one.
set -euo pipefail

# Set every keyboard to the same layout number, counted from the main one.
# "all next" would step each keyboard from its own position, and a keyboard
# plugged in later (a YubiKey is one) starts at the first layout, so the
# keyboards drift apart and the popup shows the wrong layout.
main='.keyboards | (map(select(.main)) + .)[0]'
next=$(hyprctl -j devices | jq "$main"' | (.active_layout_index + 1) % (.layout | split(",") | length)')
hyprctl switchxkblayout all "$next" >/dev/null

kb=$(hyprctl -j devices | jq -c "$main")

payload=$(jq -c '{
  layouts: (.layout | ascii_upcase | split(",")),
  index: .active_layout_index,
  duration: 1200
}' <<<"$kb")

omarchy-shell -q shell summon artem.layout-osd "$payload" >/dev/null
