# Remote access to the local VMs

The QEMU VMs on this host are reachable from other tailnet peers through
`tailscale serve`. Nothing is exposed to the internet: serve is
tailnet-only (Funnel is off).

## Port mappings

| Tailnet port | Local target       | What                                  | On |
| ------------ | ------------------ | ------------------------------------- | --- |
| 5901         | `127.0.0.1:5901`   | Ubuntu `epam-vm` VNC (`ubuntu/run.sh`) | yes |
| 5902         | `127.0.0.1:5902`   | Windows VNC (`windows/run_vm.sh`)     | no  |
| 3389         | `127.0.0.1:3389`   | Windows RDP (QEMU `hostfwd` → guest `:3389`) | no |

Peers reach them at `<host tailnet name>:<port>` or `<host tailnet IP>:<port>`.

Turn a mapping on with `tailscale serve --bg --tcp <port> tcp://127.0.0.1:<port>`
and off with `tailscale serve --tcp=<port> off`. Check them with
`tailscale serve status`. They live in the `tailscaled` state, so they
survive reboots. The host firewall must allow traffic in on `tailscale0`.

## Ubuntu VM screen

```bash
vncviewer <host tailnet name>:5901
```

The screen asks for the VNC password in `~/vms/epam-vm/vnc.pass` on the
host. Every device on the tailnet can reach the port, so the password is
the guard. All viewers share one screen and can all control it; closing a
viewer changes nothing in the VM.

The password is a VNC one: eight characters, weak by design of the
protocol. To limit the port to chosen devices, add a rule in the tailnet
access controls.

## Why tailscale serve

QEMU binds VNC to `127.0.0.1` only (`-vnc 127.0.0.1:N`), and RDP reaches the
host through the user-mode network `hostfwd`, also bound to `127.0.0.1`.
Neither listens on the LAN or on `tailscale0`. `tailscaled` accepts the
tailnet connection and proxies it to the loopback port.

```
peer → tailnet → tailscaled (host :5901/:5902/:3389)
     → 127.0.0.1:<port> → QEMU (VNC server, or hostfwd → guest RDP)
```

## Box side

On `grok-bot-box`, use `~/bin/vm-view` to open the VNC consoles.

## Windows RDP

RDP needs two things:

1. Remote Desktop enabled inside Windows: Settings > System > Remote Desktop.
2. The `hostfwd=tcp:127.0.0.1:3389-:3389` forward in `windows/run_vm.sh`.
   QEMU reads it only at start, so a running VM picks up an edit to it only
   after a restart (`systemctl --user restart localvm@windows`).

Until both hold, the tailnet port 3389 accepts the connection and then drops
it.
