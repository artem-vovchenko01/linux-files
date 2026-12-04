#!/usr/bin/env bash
# Build the EPAM Ubuntu VM from nothing, with no questions asked.
# It creates the local secrets, installs Ubuntu Server on a LUKS disk from
# the answers in user-data.tmpl, and powers the VM off. Then run:
#   vm.sh up ubuntu && ./provision.sh
# Needs the ISO in ~/vms/epam-vm (the work setup.sh downloads it).
# Refuses to run when a disk already exists.
set -euo pipefail

here=$(dirname "$(readlink -f "$0")")
VMS="$HOME/vms/epam-vm"
ISO="$VMS/ubuntu-26.04.1-live-server-amd64.iso"
DISK="$VMS/disk.raw"
DISK_SIZE=48G
SEED_PORT=8377

[ -f "$ISO" ] || { echo "missing $ISO" >&2; exit 1; }
[ ! -e "$DISK" ] || { echo "$DISK exists: delete it to reinstall" >&2; exit 1; }

# btrfs: no copy-on-write for the disk image, or random writes crawl.
chattr +C "$VMS" 2>/dev/null || true

# --- secrets: local-only, they live and die with the disk -------------------
umask 077
newpass() { [ -s "$1" ] || openssl rand -base64 "$2" | tr -d '/+=\n' > "$1"; }
newpass "$VMS/luks.pass" 24      # disk passphrase, typed by `vm.sh up`
newpass "$VMS/user.pass" 15      # guest login and screen-lock password
newpass "$VMS/vnc.pass" 6        # VNC password (the protocol caps it at 8)
[ -f "$VMS/ssh_key" ] || ssh-keygen -q -t ed25519 -N '' -C epam-vm -f "$VMS/ssh_key"
rm -f "$VMS/known_hosts"

# --- installer kernel and answers -------------------------------------------
seed=$(mktemp -d "$VMS/seed.XXXX")
trap 'kill "${http:-}" 2>/dev/null || true; rm -rf "$seed"' EXIT
bsdtar -xf "$ISO" -C "$seed" casper/vmlinuz casper/initrd
user_hash=$(openssl passwd -6 -stdin < "$VMS/user.pass")
mkdir "$seed/www"
sed -e "s|@USER@|$USER|g" \
    -e "s|@USER_HASH@|$user_hash|" \
    -e "s|@LUKS_PASS@|$(cat "$VMS/luks.pass")|" \
    -e "s|@SSH_PUBKEY@|$(cat "$VMS/ssh_key.pub")|" \
    "$here/user-data.tmpl" > "$seed/www/user-data"
echo "instance-id: epam-vm" > "$seed/www/meta-data"
: > "$seed/www/vendor-data"
# The guest reaches the host loopback as 10.0.2.2.
python3 -m http.server "$SEED_PORT" --bind 127.0.0.1 -d "$seed/www" \
  >/dev/null 2>&1 &
http=$!

truncate -s "$DISK_SIZE" "$DISK"
rm -f "$VMS/ubuntu_OVMF_VARS.fd" "$VMS/state.mig"

echo "Installing (about 10 minutes). Screenshot: vm.sh shot ubuntu"
VM_DISPLAY=${VM_DISPLAY:-none} "$here/run.sh" \
  -cdrom "$ISO" \
  -kernel "$seed/casper/vmlinuz" -initrd "$seed/casper/initrd" \
  -append "autoinstall ds=nocloud;s=http://10.0.2.2:$SEED_PORT/" \
  -no-reboot
echo "Installed. Next: vm.sh up ubuntu, then $here/provision.sh"
