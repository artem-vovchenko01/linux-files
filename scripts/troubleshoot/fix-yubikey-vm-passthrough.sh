#!/usr/bin/env bash
# Free the YubiKey for the EPAM VM: stop the host smart-card daemon (pcscd),
# then re-attach the key to the running VM. Safe to re-run.
#
# While pcscd holds the key's smart-card interface, QEMU cannot configure the
# key. The guest then logs "can't set config #1, error -32" and has no FIDO
# device. pcscd starts again after a reboot, so re-run this before using the key.
#
# Usage:
#   fix-yubikey-vm-passthrough.sh                # stop pcscd, re-attach the key
#   fix-yubikey-vm-passthrough.sh --no-reattach  # only stop pcscd
#   fix-yubikey-vm-passthrough.sh --undo         # start pcscd again
#
# sudo asks for the password in the terminal.
set -euo pipefail

SOCK="$HOME/vms/epam-vm/qmp.sock"
UNDO=0
REATTACH=1

for arg in "$@"; do
  case "$arg" in
    --undo) UNDO=1 ;;
    --no-reattach) REATTACH=0 ;;
    -h|--help) sed -n '2,14p' "$0" | sed 's/^# \?//'; exit 0 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

if [ "$UNDO" = 1 ]; then
  sudo systemctl start pcscd.socket
  echo "pcscd.socket started"
  exit 0
fi

# is-active succeeds when any listed unit is active. Skip sudo when both are down.
if systemctl is-active --quiet pcscd.socket pcscd.service; then
  sudo systemctl stop pcscd.socket pcscd.service
fi
echo "pcscd: $(systemctl is-active pcscd.service || true)"

[ "$REATTACH" = 1 ] || exit 0

if [ ! -S "$SOCK" ]; then
  echo "EPAM VM is not running: attach the key after starting the VM"
  exit 0
fi

exec "$HOME/linux-files/scripts/vm/vm.sh" key ubuntu reattach
