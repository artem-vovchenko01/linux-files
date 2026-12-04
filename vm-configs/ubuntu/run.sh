#!/usr/bin/env bash
# Canonical launcher for the EPAM Ubuntu VM.
# Lives in ~/linux-files/vm-configs/ubuntu; setup.sh symlinks it to
# ~/vms/epam-vm/run.sh, next to the local-only disk/iso/nvram payloads.
# install.sh builds the disk. Day to day, drive the VM with
# ~/linux-files/scripts/vm/vm.sh (up, down, off, key, ssh, connect).
# Extra arguments go to QEMU as they are (install.sh uses this).
set -euo pipefail

# --- payload location (local-only, wiped by reinstall) ---------------------
VMS="$HOME/vms/epam-vm"
DISK="$VMS/disk.raw"
NVRAM="$VMS/ubuntu_OVMF_VARS.fd"
STATE="$VMS/state.mig"            # saved RAM, written by `vm.sh down`

# --- remote control (agents) -----------------------------------------------
# QMP: screenshots and input for the epam-vm-control skill (vmctl.py).
# VNC: live view + control, loopback only, shared by all viewers at once.
#      It refuses clients until vm.sh sets the password from vnc.pass.
#      The same screen for browsers (noVNC): websocket on port 5701.
# Serial: the guest console. vm.sh answers the disk-unlock prompt on it.
# SSH: guest port 22 on 127.0.0.1:2222 (key in $VMS/ssh_key).
# QEMU refuses VNC next to a GL display, so the VM uses 2D virtio-vga.
QMP_SOCK="$VMS/qmp.sock"
SERIAL_SOCK="$VMS/serial.sock"
VNC_DISPLAY="127.0.0.1:1"         # port 5901
SSH_PORT=2222

# --- resources -------------------------------------------------------------
RAM=${VM_RAM:-8G}
CPUS=$(( $(nproc) / 2 ))          # half of host threads
# A fixed machine version keeps a saved state loadable after a QEMU upgrade.
MACHINE=pc-q35-11.1

# --- UEFI firmware (edk2: Fedora path, else Arch) ---------------------------
OVMF_CODE=/usr/share/edk2/ovmf/OVMF_CODE.fd
OVMF_VARS=/usr/share/edk2/ovmf/OVMF_VARS.fd
if [ ! -f "$OVMF_CODE" ]; then
  OVMF_CODE=/usr/share/edk2/x64/OVMF_CODE.4m.fd
  OVMF_VARS=/usr/share/edk2/x64/OVMF_VARS.4m.fd
fi

[ -f "$DISK" ] || { echo "no $DISK: run install.sh first" >&2; exit 1; }
[ -f "$NVRAM" ] || cp "$OVMF_VARS" "$NVRAM"

# A saved state is loaded once. The disk moves on after that, so loading the
# same state a second time would corrupt the guest file system.
incoming=()
rm -f "$STATE.loading"
if [ -f "$STATE" ]; then
  mv "$STATE" "$STATE.loading"
  incoming=(-incoming "file:$STATE.loading")
fi

# The YubiKey is not attached here: `vm.sh key on ubuntu` hands it over on
# demand, so the host keeps it the rest of the time.
exec qemu-system-x86_64 \
  -name ubuntu \
  -enable-kvm -machine "$MACHINE",accel=kvm -cpu host \
  -smp "$CPUS" -m "$RAM" \
  -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
  -drive if=pflash,format=raw,file="$NVRAM" \
  -drive file="$DISK",if=virtio,format=raw,cache=none,aio=io_uring,discard=unmap,detect-zeroes=unmap \
  -device virtio-vga -display "${VM_DISPLAY:-gtk}" \
  -vnc "$VNC_DISPLAY",share=ignore,password=on,websocket=on \
  -qmp unix:"$QMP_SOCK",server=on,wait=off \
  -chardev socket,id=ser0,path="$SERIAL_SOCK",server=on,wait=off,logfile="$VMS/serial.log" \
  -serial chardev:ser0 \
  -device qemu-xhci,id=xhci \
  -device virtio-net,netdev=n0 \
  -netdev user,id=n0,hostfwd=tcp:127.0.0.1:"$SSH_PORT"-:22 \
  -device virtio-balloon,free-page-reporting=on \
  -device virtio-rng-pci \
  -audiodev pa,id=snd0 -device ich9-intel-hda \
  -device hda-output,audiodev=snd0 \
  -usb -device usb-tablet \
  "${incoming[@]}" \
  "$@"
