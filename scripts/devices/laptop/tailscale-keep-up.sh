#!/usr/bin/env bash
# Turns Tailscale back on when it sits in the Stopped state, so the phone
# can always reach this machine. One right-click on the Omarchy bar icon
# runs `tailscale down`, and that state survives reboots.
# To keep Tailscale off on purpose: systemctl --user stop tailscale-keep-up.timer
set -u

SOCK=/var/run/tailscale/tailscaled.sock
API=http://local-tailscaled.sock/localapi/v0

state=$(tailscale status --json 2>/dev/null | jq -r .BackendState)
case "$state" in
Stopped)
	# The local API, because `tailscale up` wants every non-default flag
	# repeated. The user is the tailscale operator, so no root is needed.
	curl -fsS -m 5 --unix-socket "$SOCK" "$API/prefs" -X PATCH \
		-d '{"WantRunning":true,"WantRunningSet":true}' >/dev/null || exit 1
	echo "Tailscale was stopped; turned it back on"
	pulpit-notify --category=system "Tailscale" "Tailscale was off. Turned it back on." || true
	;;
NeedsLogin)
	echo "Tailscale needs a sign-in"
	;;
esac
