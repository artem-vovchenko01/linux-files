# Ubuntu work VM

A headless QEMU/KVM guest: Ubuntu Server 26.04 with the Xfce desktop, on a
LUKS-encrypted disk. It starts and stops in seconds because `vm.sh down`
saves the guest RAM and `vm.sh up` loads it back.

## Files

| Here (git) | Does |
|---|---|
| `run.sh` | Launcher. Linked to `~/vms/epam-vm/run.sh`. |
| `install.sh` | Builds the disk: unattended Ubuntu install with LUKS. |
| `user-data.tmpl` | The installer's answers (Ubuntu autoinstall). |
| `provision.sh` | Adds the desktop, Chrome, ClamAV, the firewall. |
| `host-setup.sh` | Root, once: keeps host `pcscd` off the YubiKey. |

| In `~/vms/epam-vm/` (local only) | Is |
|---|---|
| `disk.raw` | The guest disk, 48 GB sparse. |
| `state.mig` | Saved guest RAM, present while the VM is stopped. |
| `luks.pass` | Disk passphrase. `vm.sh up` types it on a cold boot. |
| `user.pass` | Guest user password (login screen, screen lock). |
| `vnc.pass` | Password for the VM screen. |
| `ssh_key` | Key for `vm.sh ssh`. |

The secrets are created by `install.sh` and live only next to the disk. A
new install makes new ones.

## Rebuild from nothing

1. Packages: `qemu-desktop edk2-ovmf tigervnc` (Arch names).
2. Link `run.sh` into `~/vms/epam-vm/` and
   `systemd-units/localvm@.service` into `~/.config/systemd/user/`.
3. Download `ubuntu-26.04.1-live-server-amd64.iso` into `~/vms/epam-vm/`
   and check it against Ubuntu's `SHA256SUMS`.
4. `sudo ./host-setup.sh`
5. `./install.sh` (about 10 minutes, no questions)
6. `vm.sh up ubuntu`, then `./provision.sh`
7. `vm.sh off ubuntu`, then `vm.sh up ubuntu` to enter the desktop.

The work hub's `setup.sh` runs steps 1 to 7 and adds the work-only parts
(the device-posture agent, the tailnet share).

## Daily use

`V=~/linux-files/scripts/vm/vm.sh`

| Command | Does |
|---|---|
| `$V up ubuntu` | Start. Resumes the saved state, or boots and unlocks the disk. |
| `$V down ubuntu` | Save the state and stop. |
| `$V off ubuntu` | Shut the guest down fully. |
| `$V connect ubuntu` | Open the screen in a VNC viewer. |
| `$V key ubuntu on` / `off` | Hand the YubiKey to the VM / back to the host. |
| `$V ssh ubuntu [cmd]` | Shell or one command in the guest. |
| `$V shot ubuntu`, `$V ctl ubuntu ...` | Screenshot and input for agents. |

Every command is safe to repeat.

## Ways in

| What | Where |
|---|---|
| Screen, VNC | `127.0.0.1:5901`, password in `vnc.pass` |
| Screen, browser (noVNC websocket) | `127.0.0.1:5701` |
| SSH | `127.0.0.1:2222`, `ssh_key` |
| QMP control socket | `~/vms/epam-vm/qmp.sock` |
| Guest serial console | `~/vms/epam-vm/serial.sock`, log in `serial.log` |

All of them listen on loopback only. Remote access goes through
`tailscale serve`: see `../README-remote-access.md`.

## Why it is built this way

- **Server ISO plus `xubuntu-core`**, not a desktop ISO: the server
  installer takes all its answers from a file, so the build needs no clicks.
- **Raw disk in a no-copy-on-write folder** (`chattr +C`): on btrfs a
  copy-on-write disk image gets slow.
- **Saved state in a file of its own**, loaded once: `run.sh` renames it
  before QEMU reads it, because loading an old state onto a newer disk
  corrupts the guest.
- **Fixed machine type** (`pc-q35-11.1`): a saved state still loads after a
  QEMU upgrade.
- **Disk passphrase typed over the serial console.** The reader must drain
  the socket: an idle client stalls the guest boot by minutes. The
  passphrase goes one byte at a time, or the guest's 16-byte UART drops
  part of it.
- **The YubiKey is attached on demand**, not at start: the host keeps it
  the rest of the time, and a saved state cannot hold a USB device.
- **After a resume** `vm.sh up` sets the guest clock, which stopped at save
  time.
- **8 GB RAM**: the desktop and ClamAV scanner share the guest memory.
  `clamav-daemon`, `clamav-freshclam`, and `clamav-clamonacc` provide
  scanning, signature updates, and on-access protection. On-access scanning
  watches `/home`, `/tmp`, and `/var/tmp`; ClamAV uses
  `/var/lib/clamav/tmp` for its own temporary files.
- **No keyring** in the guest: with autologin it is never unlocked, and
  Chrome would ask for its password at each start.
- **The guest user has passwordless sudo** and the desktop logs in by
  itself, so the host can manage the guest. The screen password and the
  loopback-only ports are the guard.
