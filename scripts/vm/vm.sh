#!/usr/bin/env bash
# Local VM helper: vm.sh CMD ubuntu|windows
#   up        start headless; ubuntu resumes its saved state or unlocks its disk
#   down      stop; ubuntu saves its state first (next `up` takes seconds)
#   off       full guest shutdown of a running VM (a saved state stays)
#   key on|off  (ubuntu) hand the YubiKey to the VM, or back to the host
#   ssh [cmd] (ubuntu) shell or one command in the guest
#   connect   open a VNC viewer on this desktop
#   status | shot | reset | ctl ...
set -euo pipefail
cmd=${1:-status}; vm=${2:-}
CTL=~/obsidian/obsidian-work/.agents/skills/epam-vm-control/scripts/vmctl.py
savestate=0
case "$vm" in
  ubuntu) dir=~/vms/epam-vm; port=5901; run=$dir/run.sh; savestate=1 ;;
  windows) dir=~/vms/windows; port=5902; run=$dir/run_vm.sh ;;
  "") [ "$cmd" = status ] || { echo "need ubuntu|windows"; exit 2; } ;;
  *) echo "unknown vm: $vm"; exit 2 ;;
esac
qmp() { # qmp COMMAND [JSON-ARGUMENTS]: send one QMP command, print the reply
  python3 - "$dir/qmp.sock" "$@" <<'PY'
import json,socket,sys
s=socket.socket(socket.AF_UNIX);s.connect(sys.argv[1]);f=s.makefile('rwb')
def call(msg):
    f.write(json.dumps(msg).encode()+b'\n');f.flush()
    while True:
        r=json.loads(f.readline())
        if 'event' not in r: return r
f.readline();call({"execute":"qmp_capabilities"})
msg={"execute":sys.argv[2]}
if len(sys.argv)>3: msg["arguments"]=json.loads(sys.argv[3])
r=call(msg);print(json.dumps(r))
sys.exit(1 if 'error' in r else 0)
PY
}
gssh() { # run a command in the ubuntu guest
  ssh -p 2222 -i "$dir/ssh_key" -o UserKnownHostsFile="$dir/known_hosts" \
    -o StrictHostKeyChecking=accept-new -o ConnectTimeout=3 \
    -o LogLevel=ERROR "$USER@127.0.0.1" "$@"
}
wait_ssh() {
  for _ in $(seq 1 "$1"); do gssh true 2>/dev/null && return 0; sleep 1; done
  return 1
}
unlock() { # answer the LUKS prompt on the serial console
  python3 - "$dir" <<'PY'
import select,socket,sys,time
d=sys.argv[1]
s=socket.socket(socket.AF_UNIX);s.connect(d+"/serial.sock")
end=time.time()+120
while time.time()<end:
    # Keep reading: a client that does not drain the socket stalls the guest.
    if select.select([s],[],[],0.5)[0]: s.recv(65536)
    if b"passphrase for disk" in open(d+"/serial.log","rb").read():
        # One byte at a time: a burst overruns the guest's 16-byte UART.
        for b in open(d+"/luks.pass","rb").read().strip()+b"\n":
            s.sendall(bytes([b])); time.sleep(0.03)
        sys.exit(0)
sys.exit("no disk-unlock prompt on the serial console")
PY
}
vncpass() { # QEMU starts with no VNC password; every login fails until set
  qmp set_password "{\"protocol\":\"vnc\",\"password\":\"$(cat "$dir/vnc.pass")\"}" >/dev/null
}
save() { # write the guest RAM to state.mig and quit QEMU
  qmp device_del '{"id":"yubikey"}' >/dev/null 2>&1 && sleep 2
  qmp stop >/dev/null
  qmp migrate-set-parameters '{"max-bandwidth":10737418240}' >/dev/null
  qmp migrate "{\"uri\":\"file:$dir/state.tmp\"}" >/dev/null
  for _ in $(seq 1 240); do
    case "$(qmp query-migrate)" in
      *'"status": "completed"'*)
        mv "$dir/state.tmp" "$dir/state.mig"
        qmp quit >/dev/null; return 0 ;;
      *'"status": "failed"'*) break ;;
    esac
    sleep 0.5
  done
  rm -f "$dir/state.tmp"; qmp cont >/dev/null
  echo "state save failed; the VM keeps running" >&2; return 1
}
st() {
  local a=off
  systemctl --user -q is-active "localvm@$1" && a=running
  printf '%-8s unit=%-8s vnc=' "$1" "$a"
  timeout 1 bash -c "</dev/tcp/127.0.0.1/$2" 2>/dev/null \
    && echo -n "127.0.0.1:$2 up" || echo -n down
  [ "$1" = ubuntu ] && [ -f ~/vms/epam-vm/state.mig ] && echo -n "  (saved state)"
  echo
}
case "$cmd" in
  run) exec "$run" ;;
  up)
    if systemctl --user -q is-active "localvm@$vm"; then
      # Already running: only finish a disk unlock that is still waiting.
      if [ "$savestate" = 1 ] && ! wait_ssh 5 \
         && grep -qa "passphrase for disk" "$dir/serial.log"; then
        unlock; wait_ssh 90 || true
      fi
      # A restart by systemd (Restart=on-failure) skips the fresh-start path.
      [ "$savestate" = 1 ] && vncpass
      st "$vm" "$port"; exit 0
    fi
    resume=0; [ "$savestate" = 1 ] && [ -f "$dir/state.mig" ] && resume=1
    [ "$savestate" = 1 ] && : > "$dir/serial.log"
    systemctl --user start "localvm@$vm"
    for _ in $(seq 1 60); do
      [ -S "$dir/qmp.sock" ] && qmp query-status >/dev/null 2>&1 && break
      sleep 0.5
    done
    if [ "$savestate" = 1 ]; then
      vncpass
      if [ "$resume" = 1 ]; then
        for _ in $(seq 1 120); do
          case "$(qmp query-status)" in *inmigrate*) sleep 0.25 ;; *) break ;; esac
        done
        qmp cont >/dev/null
        # The guest clock stopped at save time.
        wait_ssh 20 && gssh "sudo date -u -s @$(date +%s) >/dev/null"
      else
        unlock
        wait_ssh 90 || echo "guest SSH not up yet" >&2
      fi
    fi
    VMCTL_DIR=$dir python3 "$CTL" status ;;
  down)
    if [ "$savestate" = 1 ] && [ -S "$dir/qmp.sock" ] && save; then
      for _ in $(seq 1 20); do
        systemctl --user -q is-active "localvm@$vm" || break; sleep 0.5
      done
    else
      systemctl --user stop "localvm@$vm"
    fi ;;
  off) systemctl --user stop "localvm@$vm" ;;
  powerdown) [ -S "$dir/qmp.sock" ] || exit 0
    qmp system_powerdown
    for _ in $(seq 1 80); do
      pgrep -f "qemu-system.*-name ${vm/windows/windows11}" >/dev/null || exit 0
      sleep 1
    done ;;
  key)
    attached=0
    qmp qom-list '{"path":"/machine/peripheral"}' | grep -q '"yubikey"' && attached=1
    case "${3:-}" in
      on) if [ "$attached" = 1 ]; then echo "YubiKey: already in the VM"; else
            qmp device_add '{"driver":"usb-host","vendorid":4176,"productid":1031,"bus":"xhci.0","id":"yubikey"}' >/dev/null
            echo "YubiKey: handed to the VM"; fi ;;
      off) if [ "$attached" = 0 ]; then echo "YubiKey: already on the host"; else
             qmp device_del '{"id":"yubikey"}' >/dev/null
             echo "YubiKey: back on the host"; fi ;;
      *) echo "usage: vm.sh key ubuntu on|off"; exit 2 ;;
    esac ;;
  ssh) shift 2; gssh "$@" ;;
  reset) qmp system_reset ;;
  shot) VMCTL_DIR=$dir python3 "$CTL" shot ;;
  ctl) shift 2; VMCTL_DIR=$dir exec python3 "$CTL" "$@" ;;
  connect)
    if command -v vncviewer >/dev/null; then
      if [ -f "$dir/vnc.pass" ]; then
        (umask 077; vncpasswd -f < "$dir/vnc.pass" > "$dir/vnc.passwd")
        exec vncviewer -Shared -passwd "$dir/vnc.passwd" "127.0.0.1:$port"
      fi
      exec vncviewer -Shared "127.0.0.1:$port"
    else exec remote-viewer "vnc://127.0.0.1:$port"; fi ;;
  status)
    if [ -n "$vm" ]; then st "$vm" "$port"
    else st ubuntu 5901; st windows 5902; fi ;;
  *) echo "usage: vm.sh up|down|off|status|connect|shot|reset|key|ssh|ctl VM ..."
     exit 2 ;;
esac
