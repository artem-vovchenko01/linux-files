#!/usr/bin/env bash
# menu: Connect the EPAM GlobalProtect VPN (~/.work-vpn-server)

set -euo pipefail

VPN_SERVER_FILE="$HOME/.work-vpn-server"
if [ ! -r "$VPN_SERVER_FILE" ]; then
	echo "anomaly: $VPN_SERVER_FILE missing" >&2
	exit 1
fi
VPN_SERVER=$(head -n 1 "$VPN_SERVER_FILE")
if [ -z "$VPN_SERVER" ]; then
	echo "anomaly: $VPN_SERVER_FILE is empty" >&2
	exit 1
fi

# Sign in through the shared EPAM Chrome when this machine has it: its
# profile holds the Entra SSO cookie, so the sign-in rarely needs the key.
# gpauth runs as this user (sudo would drop $BROWSER) and hands the cookie
# to gpclient, which needs root for the tunnel.
EPAM_CHROME=~/obsidian/obsidian-work/.ai/epam/epam-chrome.sh
if [ -x "$EPAM_CHROME" ] && command -v gpauth >/dev/null; then
	BROWSER=$EPAM_CHROME gpauth "$VPN_SERVER" --browser default 2>/dev/null |
		sudo gpclient connect "$VPN_SERVER" --cookie-on-stdin
else
	sudo gpclient connect "$VPN_SERVER" --browser
fi
