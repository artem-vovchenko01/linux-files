#!/usr/bin/env python3
"""YubiKey USB passthrough control and diagnostics for the EPAM Ubuntu VM.

Subcommands:
  on         Attach host YubiKey to the VM, verify guest FIDO, auto-reattach if stale
  off        Detach YubiKey from the VM and return it to the host
  reattach   Force detach + re-attach + verify guest FIDO (with LED wink)
  test       Read-only end-to-end diagnostic (host USB, pcscd, QMP, guest FIDO/CTAP2, logs)
  short      Fast one-token status for `vm.sh status ubuntu` (no SSH)
"""

import glob
import json
import os
import socket
import subprocess
import sys
import time

YUBICO_VID = 0x1050
DEFAULT_PID = 0x0407
VM_DIR = os.path.expanduser(os.environ.get("EPAM_VM_DIR", "~/vms/epam-vm"))
QMP_SOCK = os.path.join(VM_DIR, "qmp.sock")
SSH_KEY = os.path.join(VM_DIR, "ssh_key")
KNOWN_HOSTS = os.path.join(VM_DIR, "known_hosts")

# Runs inside the guest over SSH to inspect USB, FIDO hidraw permissions,
# live CTAP2 communication (+ optional LED wink), and recent kernel USB events.
GUEST_PROBE_SCRIPT = r"""
import glob, json, os, select, subprocess, sys

do_wink = "--wink" in sys.argv
out = {
    "usb": [],
    "hidraw": [],
    "fido_rw": None,
    "ctap": None,
    "kernel_errors": [],
    "kernel_disconnects": [],
    "pcscd": "unknown",
    "chrome": None,
}

for d in sorted(glob.glob("/sys/bus/usb/devices/*")):
    vf = os.path.join(d, "idVendor")
    if not os.path.exists(vf):
        continue
    try:
        vid = open(vf).read().strip().lower()
    except OSError:
        continue
    if vid != "1050":
        continue
    def rd(name):
        p = os.path.join(d, name)
        try:
            return open(p).read().strip()
        except OSError:
            return ""
    out["usb"].append({
        "port": os.path.basename(d),
        "vid": vid,
        "pid": rd("idProduct").lower(),
        "bus": int(rd("busnum") or 0),
        "dev": int(rd("devnum") or 0),
        "product": rd("product"),
    })

for p in sorted(glob.glob("/dev/hidraw*")):
    base = os.path.basename(p)
    uevent_path = f"/sys/class/hidraw/{base}/device/uevent"
    try:
        uevent = open(uevent_path).read()
    except OSError:
        uevent = ""
    if "1050" not in uevent.lower():
        continue
    rw = os.access(p, os.R_OK | os.W_OK)
    is_fido = False
    try:
        u = subprocess.run(
            ["udevadm", "info", "-q", "property", "-n", p],
            capture_output=True, text=True, timeout=3,
        )
        is_fido = "ID_FIDO_TOKEN=1" in u.stdout
    except Exception:
        pass
    name = ""
    for line in uevent.splitlines():
        if line.startswith("HID_NAME="):
            name = line.split("=", 1)[1]
    entry = {"path": p, "rw": rw, "fido": is_fido, "name": name}
    out["hidraw"].append(entry)
    if (is_fido or len(out["hidraw"]) > 1) and rw and out["fido_rw"] is None:
        out["fido_rw"] = p

if out["fido_rw"] is None:
    for e in out["hidraw"]:
        if e["rw"]:
            out["fido_rw"] = e["path"]
            break

if out["fido_rw"]:
    try:
        fd = os.open(out["fido_rw"], os.O_RDWR | os.O_NONBLOCK)
        try:
            nonce = os.urandom(8)
            pkt = (b"\x00\xff\xff\xff\xff\x86\x00\x08" + nonce).ljust(65, b"\x00")
            os.write(fd, pkt)
            resp = None
            deadline = __import__("time").monotonic() + 2.0
            while __import__("time").monotonic() < deadline:
                rem = max(0.05, deadline - __import__("time").monotonic())
                r, _, _ = select.select([fd], [], [], rem)
                if not r:
                    break
                chunk = os.read(fd, 64)
                if len(chunk) >= 24 and chunk[0:4] == b"\xff\xff\xff\xff" and chunk[4] == 0x86 and chunk[7:15] == nonce:
                    resp = chunk
                    break
            if resp:
                cid = resp[15:19]
                caps = resp[23]
                cap_names = []
                if caps & 0x01:
                    cap_names.append("WINK")
                if caps & 0x04:
                    cap_names.append("CBOR")
                if not (caps & 0x08):
                    cap_names.append("U2F")
                winked = False
                if do_wink and (caps & 0x01):
                    wpkt = (b"\x00" + cid + b"\x88\x00\x00").ljust(65, b"\x00")
                    os.write(fd, wpkt)
                    r, _, _ = select.select([fd], [], [], 1.0)
                    if r:
                        _ = os.read(fd, 64)
                        winked = True
                out["ctap"] = {
                    "ok": True,
                    "proto": resp[19],
                    "fw": f"{resp[20]}.{resp[21]}.{resp[22]}",
                    "caps": cap_names,
                    "winked": winked,
                }
            else:
                out["ctap"] = {"ok": False, "error": "timeout waiting for CTAPHID_INIT reply"}
        finally:
            os.close(fd)
    except Exception as exc:
        out["ctap"] = {"ok": False, "error": str(exc)}

try:
    jk = subprocess.run(
        ["journalctl", "-k", "--since", "5 minutes ago", "--no-pager", "-o", "short"],
        capture_output=True, text=True, timeout=3,
    )
    for line in jk.stdout.splitlines():
        low = line.lower()
        if "error -32" in low or "can't set config" in low or "device not accepting address" in low:
            out["kernel_errors"].append(line.strip())
        elif "usb disconnect" in low and "usb 5-" in low:
            out["kernel_disconnects"].append(line.strip())
except Exception:
    pass

try:
    p = subprocess.run(
        ["systemctl", "is-active", "pcscd.service"],
        capture_output=True, text=True, timeout=2,
    )
    out["pcscd"] = p.stdout.strip() or "inactive"
except Exception:
    pass

# Check VM Chrome (if CDP :9222 is up) for extensions intercepting WebAuthn
# (e.g. Bitwarden passkey prompt swallowing navigator.credentials.get).
try:
    import urllib.request
    with urllib.request.urlopen("http://127.0.0.1:9222/json/list", timeout=1.5) as r:
        targets = json.loads(r.read())
    bw_id = "nngceckbapebfimnlniiiahkandclblb"
    bw_active = any(bw_id in (t.get("url") or "") for t in targets)
    bw_locked = any(bw_id in (t.get("url") or "") and "#/lock" in (t.get("url") or "") for t in targets)
    fido_tabs = [
        t for t in targets
        if t.get("type") == "page" and any(
            k in (t.get("url") or "").lower()
            for k in ("/bridge/fido", "login.microsoft", "webauthn", "passkey")
        )
    ]
    intercepted_urls = []
    if fido_tabs:
        js = (
            "const tids = " + json.dumps([t["id"] for t in fido_tabs[:4]]) + ";"
            "(async () => {"
            " const ver = await (await fetch('http://127.0.0.1:9222/json/version')).json();"
            " const ws = new WebSocket(ver.webSocketDebuggerUrl);"
            " await new Promise((r, j) => { ws.onopen = r; ws.onerror = j; });"
            " let id = 0; const pend = new Map();"
            " ws.onmessage = (e) => { const m = JSON.parse(e.data); if (m.id && pend.has(m.id)) { const p = pend.get(m.id); pend.delete(m.id); m.error ? p.rej(m.error) : p.res(m.result); } };"
            " const send = (method, params={}, sid) => new Promise((res, rej) => { const mid = ++id; pend.set(mid, {res, rej}); const msg = {id: mid, method, params}; if (sid) msg.sessionId = sid; ws.send(JSON.stringify(msg)); });"
            " const hits = [];"
            " for (const tid of tids) {"
            "  try {"
            "   const {sessionId} = await send('Target.attachToTarget', {targetId: tid, flatten: true});"
            "   const ev = await send('Runtime.evaluate', {expression: 'JSON.stringify({host: location.host, native: !!(navigator.credentials && navigator.credentials.get && /\\\\[native code\\\\]/.test(navigator.credentials.get.toString()))})', returnByValue: true}, sessionId);"
            "   const v = JSON.parse(ev.result.value || '{}');"
            "   if (v.host && v.native === false) hits.push(v.host);"
            "  } catch (_) {}"
            " }"
            " console.log(JSON.stringify(hits)); ws.close();"
            "})().catch(() => { console.log('[]'); });"
        )
        nr = subprocess.run(["node", "-e", js], capture_output=True, text=True, timeout=3)
        if nr.returncode == 0 and nr.stdout.strip():
            intercepted_urls = sorted(set(json.loads(nr.stdout.strip())))
    out["chrome"] = {
        "cdp": True,
        "bw_active": bw_active,
        "bw_locked": bw_locked,
        "intercepted_hosts": intercepted_urls,
    }
except Exception:
    pass

print(json.dumps(out))
"""


class QMPClient:
    def __init__(self, path=QMP_SOCK, timeout=5.0):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.settimeout(timeout)
        self.sock.connect(path)
        self.f = self.sock.makefile("rwb")
        self.f.readline()
        self.call("qmp_capabilities")

    def call(self, name, **args):
        msg = {"execute": name}
        if args:
            msg["arguments"] = args
        self.f.write(json.dumps(msg).encode() + b"\n")
        self.f.flush()
        while True:
            raw = self.f.readline()
            if not raw:
                raise RuntimeError("QMP socket closed")
            reply = json.loads(raw)
            if "event" in reply:
                continue
            if "error" in reply:
                raise RuntimeError(f"{name}: {reply['error'].get('desc', reply['error'])}")
            return reply.get("return")

    def close(self):
        try:
            self.f.close()
        finally:
            self.sock.close()


def vm_running():
    if not os.path.exists(QMP_SOCK):
        return False
    try:
        q = QMPClient(timeout=2.0)
        q.close()
        return True
    except Exception:
        return False


def find_host_yubikeys():
    """Return all Yubico (vendor 1050) USB devices visible on the host."""
    found = []
    for d in sorted(glob.glob("/sys/bus/usb/devices/*")):
        vf = os.path.join(d, "idVendor")
        if not os.path.exists(vf):
            continue
        try:
            vid = open(vf).read().strip().lower()
        except OSError:
            continue
        if vid != f"{YUBICO_VID:04x}":
            continue

        def rd(name):
            p = os.path.join(d, name)
            try:
                return open(p).read().strip()
            except OSError:
                return ""

        pid_hex = rd("idProduct").lower()
        bus = int(rd("busnum") or 0)
        dev = int(rd("devnum") or 0)
        port = os.path.basename(d)
        devnode = f"/dev/bus/usb/{bus:03d}/{dev:03d}" if bus and dev else ""
        rw = os.access(devnode, os.R_OK | os.W_OK) if devnode else False
        ifaces = {}
        for ifd in sorted(glob.glob(f"{d}/{port}:*")):
            drv = os.path.join(ifd, "driver")
            ifaces[os.path.basename(ifd)] = (
                os.path.basename(os.readlink(drv)) if os.path.islink(drv) else "unbound"
            )
        found.append({
            "port": port,
            "vid": YUBICO_VID,
            "pid": int(pid_hex, 16) if pid_hex else DEFAULT_PID,
            "pid_hex": pid_hex or f"{DEFAULT_PID:04x}",
            "bus": bus,
            "dev": dev,
            "devnode": devnode,
            "rw": rw,
            "product": rd("product") or "YubiKey",
            "ifaces": ifaces,
        })
    return found


def host_pcscd_status():
    """Return ('active'|'inactive', detail_str) for host pcscd."""
    states = {}
    for unit in ("pcscd.service", "pcscd.socket"):
        r = subprocess.run(
            ["systemctl", "is-active", unit],
            capture_output=True, text=True, timeout=2,
        )
        states[unit] = (r.stdout.strip() or "inactive")
    active = any(v == "active" for v in states.values())
    return active, f"service={states['pcscd.service']}, socket={states['pcscd.socket']}"


def host_recent_usb_events(port_prefix=""):
    """Check host kernel log in the last 5 min for YubiKey or parent hub disconnects."""
    events = []
    parent_hub = port_prefix.split(".")[0] if port_prefix else ""
    try:
        r = subprocess.run(
            ["journalctl", "-k", "--since", "5 minutes ago", "--no-pager", "-o", "short"],
            capture_output=True, text=True, timeout=3,
        )
        for line in r.stdout.splitlines():
            if "ELAN" in line or "usb 3-4" in line:
                continue
            low = line.lower()
            if "usb disconnect" not in low and "error -32" not in low:
                continue
            if (port_prefix and f"usb {port_prefix}:" in line) or (
                parent_hub and f"usb {parent_hub}:" in line
            ):
                events.append(line.strip())
    except Exception:
        pass
    return events


def qmp_list_yubikeys():
    """List QEMU usb-host entries matching vendor 0x1050 (or named yubikey)."""
    items = []
    q = QMPClient()
    try:
        for root in ("/machine/peripheral", "/machine/peripheral-anon"):
            for child in q.call("qom-list", path=root) or []:
                ctype = child.get("type", "")
                name = child.get("name", "")
                if ctype != "child<usb-host>" and name != "yubikey":
                    continue
                path = f"{root}/{name}"
                vid = pid = None
                attached = None
                try:
                    vid = q.call("qom-get", path=path, property="vendorid")
                    pid = q.call("qom-get", path=path, property="productid")
                    attached = q.call("qom-get", path=path, property="attached")
                except Exception:
                    pass
                if vid == YUBICO_VID or name == "yubikey":
                    items.append({
                        "path": path,
                        "name": name,
                        "vendorid": vid,
                        "productid": pid,
                        "attached": attached,
                    })
    finally:
        q.close()
    return items


def qmp_detach_all():
    """Remove all YubiKey usb-host entries from QEMU and wait until gone."""
    items = qmp_list_yubikeys()
    if not items:
        return 0
    q = QMPClient()
    try:
        for item in items:
            q.call("device_del", id=item["path"])
    finally:
        q.close()
    deadline = time.monotonic() + 6.0
    while time.monotonic() < deadline:
        if not qmp_list_yubikeys():
            break
        time.sleep(0.25)
    return len(items)


def qmp_attach(vid, pid):
    q = QMPClient()
    try:
        q.call(
            "device_add",
            driver="usb-host",
            vendorid=vid,
            productid=pid,
            bus="xhci.0",
            id="yubikey",
        )
    finally:
        q.close()


def probe_guest(wink=False, timeout=8):
    """Run GUEST_PROBE_SCRIPT inside the Ubuntu VM over SSH."""
    user = os.environ.get("USER", "artem")
    args = ["--wink"] if wink else []
    cmd = [
        "ssh", "-p", "2222", "-i", SSH_KEY,
        "-o", f"UserKnownHostsFile={KNOWN_HOSTS}",
        "-o", "StrictHostKeyChecking=accept-new",
        "-o", "ConnectTimeout=3",
        "-o", "LogLevel=ERROR",
        f"{user}@127.0.0.1",
        "python3", "-", *args,
    ]
    try:
        r = subprocess.run(
            cmd, input=GUEST_PROBE_SCRIPT, capture_output=True, text=True, timeout=timeout,
        )
    except subprocess.TimeoutExpired:
        return None, "guest SSH timed out"
    if r.returncode != 0:
        err = (r.stderr or r.stdout).strip() or f"ssh exit {r.returncode}"
        return None, err
    try:
        return json.loads(r.stdout), None
    except json.JSONDecodeError as exc:
        return None, f"bad guest probe JSON: {exc}"


def wait_for_guest_ready(max_wait=8.0, wink=True):
    """Poll guest until YubiKey USB + writable FIDO hidraw + CTAP2 respond."""
    deadline = time.monotonic() + max_wait
    last_probe = None
    last_err = None
    while True:
        probe, err = probe_guest(wink=wink)
        last_probe, last_err = probe, err
        if probe and probe.get("ctap") and probe["ctap"].get("ok"):
            return probe, None
        if time.monotonic() >= deadline:
            return last_probe, last_err
        time.sleep(0.6)


def format_ctap(ctap, hidraw_path):
    if not ctap:
        return "not probed"
    if ctap.get("ok"):
        caps = "+".join(ctap.get("caps") or [])
        wink = ", LED wink sent" if ctap.get("winked") else ""
        return f"OK (proto {ctap['proto']}, fw {ctap['fw']}, {caps} on {hidraw_path}{wink})"
    return f"FAILED ({ctap.get('error', 'unknown')})"


def cmd_short():
    """Fast zero-SSH status token for `vm.sh status ubuntu`."""
    host_keys = find_host_yubikeys()
    running = vm_running()
    qmp_keys = qmp_list_yubikeys() if running else []
    pcscd_on, _ = host_pcscd_status()

    if qmp_keys:
        if not host_keys:
            print("yubikey=in-vm(unplugged!)")
            return 0
        if pcscd_on:
            print("yubikey=in-vm(pcscd!)")
            return 0
        claimed = any(
            "usbfs" in k["ifaces"].values() for k in host_keys
        )
        if not claimed:
            print("yubikey=in-vm(not-claimed!)")
            return 0
        print("yubikey=in-vm")
        return 0

    if host_keys:
        print("yubikey=on-host")
    else:
        print("yubikey=unplugged")
    return 0


def cmd_test():
    host_keys = find_host_yubikeys()
    pcscd_on, pcscd_detail = host_pcscd_status()
    running = vm_running()
    qmp_keys = qmp_list_yubikeys() if running else []

    if host_keys:
        for k in host_keys:
            drv_summary = ", ".join(f"{i.split(':')[-1]}={d}" for i, d in k["ifaces"].items())
            perm = "rw ok" if k["rw"] else "NO RW PERMISSION"
            print(
                f"Host USB:     Bus {k['bus']:03d} Dev {k['dev']:03d}  1050:{k['pid_hex']}  "
                f"{k['product']}  (port {k['port']}, {perm}, {drv_summary})"
            )
    else:
        print("Host USB:     NOT FOUND (no Yubico 1050:* device plugged in)")

    print(f"Host pcscd:   {'ACTIVE — blocks VM passthrough! (' + pcscd_detail + ')' if pcscd_on else 'inactive (ok)'}")

    if not running:
        print("QEMU VM:      stopped")
        print("Verdict:      VM is stopped" if host_keys else "Verdict:      YubiKey not plugged in and VM is stopped")
        return 1

    if qmp_keys:
        desc = ", ".join(
            f"{x['path']} ({x['vendorid']:04x}:{x['productid']:04x}, attached={x['attached']})"
            if x["vendorid"] is not None and x["productid"] is not None
            else x["path"]
            for x in qmp_keys
        )
        print(f"QEMU QMP:     {desc}")
    else:
        print("QEMU QMP:     not attached (key stays on host)")

    probe, err = probe_guest(wink=True)
    if err:
        print(f"Guest SSH:    FAILED ({err})")
        print("Verdict:      Cannot reach guest over SSH")
        return 1

    if probe["usb"]:
        for u in probe["usb"]:
            print(
                f"Guest USB:    Bus {u['bus']:03d} Dev {u['dev']:03d}  {u['vid']}:{u['pid']}  "
                f"{u['product'] or 'YubiKey'}  (port {u['port']})"
            )
    else:
        print("Guest USB:    NOT SEEN in guest lsusb")

    if probe["hidraw"]:
        parts = []
        for h in probe["hidraw"]:
            tag = "FIDO" if h["fido"] else "HID"
            perm = "rw ok" if h["rw"] else "no rw"
            parts.append(f"{h['path']} ({tag}, {perm})")
        print(f"Guest hidraw: {', '.join(parts)}")
    else:
        print("Guest hidraw: none")

    if probe["fido_rw"]:
        print(f"Guest CTAP2:  {format_ctap(probe['ctap'], probe['fido_rw'])}")
    else:
        print("Guest CTAP2:  skipped (no writable FIDO hidraw device)")

    chrome = probe.get("chrome")
    chrome_blocker = False
    if chrome and chrome.get("intercepted_hosts"):
        chrome_blocker = True
        hosts = ", ".join(chrome["intercepted_hosts"])
        extra = " (Bitwarden vault is LOCKED!)" if chrome.get("bw_locked") else (" (Bitwarden extension active)" if chrome.get("bw_active") else "")
        print(f"Guest Chrome: WARNING — extension overrides navigator.credentials.get on {hosts}{extra}")
        print("              Chrome never reaches the YubiKey while Bitwarden intercepts passkeys.")
        print("              Fix: Bitwarden → Settings → Notifications → turn off 'Ask to save and use passkeys' (or exclude login.microsoft.com), then reload the tab.")
    elif chrome and chrome.get("bw_active"):
        print("Guest Chrome: CDP ok (Bitwarden extension active; no open FIDO tab intercepted)")

    # Check recent disconnects / errors on both host and guest
    host_ev = host_recent_usb_events(host_keys[0]["port"]) if host_keys else []
    g_errs = probe.get("kernel_errors") or []
    g_disc = probe.get("kernel_disconnects") or []
    if g_errs:
        print(f"Guest errors: {len(g_errs)} USB config error(s) in last 5m — latest: {g_errs[-1]}")
    if g_disc or host_ev:
        print(
            f"USB stability: WARNING — {len(g_disc)} guest disconnect(s), "
            f"{len(host_ev)} host hub/port disconnect(s) in last 5m"
        )
        if host_ev:
            print(f"              latest host:  {host_ev[-1]}")
        if g_disc:
            print(f"              latest guest: {g_disc[-1]}")
    else:
        print("USB stability: clean (no disconnects or USB errors in last 5m)")

    # Bottom-line verdict
    if not host_keys:
        if qmp_keys:
            print("Verdict:      NOT PLUGGED IN (stale QEMU rule exists — insert key, or click YubiKey → host)")
        else:
            print("Verdict:      NOT PLUGGED IN (insert YubiKey on host)")
        return 1

    if probe["ctap"] and probe["ctap"].get("ok"):
        if chrome_blocker:
            print("Verdict:      KEY OK IN VM, BUT BLOCKED IN CHROME by extension (Bitwarden passkey interceptor — disable or exclude login.microsoft.com)")
            return 1
        if g_disc or host_ev:
            print("Verdict:      READY in VM (FIDO works now, but USB bounced recently — if flaky, use a direct USB port)")
        else:
            print("Verdict:      READY in VM (FIDO works — LED winked)")
        return 0

    if not qmp_keys:
        print("Verdict:      ON HOST — click 'YubiKey → VM' to hand it to the VM")
        return 0

    if pcscd_on or g_errs:
        print("Verdict:      BLOCKED — host pcscd / USB config error -32. Click 'YubiKey: Fix pcscd (sudo)'")
        return 1

    if not any(k["rw"] for k in host_keys):
        print("Verdict:      BLOCKED — host user lacks rw access on /dev/bus/usb node")
        return 1

    if probe["usb"] and not probe["fido_rw"]:
        print("Verdict:      PARTIAL — guest sees USB, but user lacks rw on FIDO hidraw. Try 'YubiKey: Force re-detect'")
        return 1

    print("Verdict:      STALE in QEMU — rule exists but guest does not see a working key. Click 'YubiKey: Force re-detect'")
    return 1


def _do_attach(host_key, force=False, reason=""):
    pcscd_on, _ = host_pcscd_status()
    if pcscd_on:
        print("Warning: host pcscd is active and may block passthrough (use 'YubiKey: Fix pcscd (sudo)' if it fails).")
    if not host_key["rw"]:
        print(f"Warning: {host_key['devnode']} is not writable by this user.")

    if force:
        removed = qmp_detach_all()
        if removed:
            # Give host usbhid and guest xHCI time to settle before re-claiming.
            time.sleep(2.0)

    qmp_attach(host_key["vid"], host_key["pid"])
    probe, err = wait_for_guest_ready(max_wait=8.0, wink=True)

    prefix = f"{reason} — " if reason else ""
    if err:
        print(f"YubiKey: {prefix}attached in QEMU (1050:{host_key['pid_hex']}), but guest SSH failed ({err})")
        return 1

    if probe and probe.get("ctap") and probe["ctap"].get("ok"):
        print(
            f"YubiKey: {prefix}handed to VM and verified — "
            f"{format_ctap(probe['ctap'], probe['fido_rw'])}"
        )
        chrome = probe.get("chrome") or {}
        if chrome.get("intercepted_hosts"):
            hosts = ", ".join(chrome["intercepted_hosts"])
            print(f"Warning: Bitwarden/extension is overriding WebAuthn on {hosts} — Chrome won't reach the YubiKey until you turn off Bitwarden passkeys (or exclude that site) and reload.")
        host_ev = host_recent_usb_events(host_key["port"])
        if host_ev:
            print(f"Note: host USB hub/port disconnected recently ({len(host_ev)}x in 5m). If touch drops, try a direct USB port.")
        return 0

    # Diagnose why it failed after attaching
    print(f"YubiKey: {prefix}attached in QEMU (1050:{host_key['pid_hex']}), but guest FIDO is NOT ready!")
    if probe:
        if probe.get("kernel_errors"):
            print(f"  Guest kernel error: {probe['kernel_errors'][-1]}")
            print("  Hint: this is usually host pcscd holding CCID — run 'YubiKey: Fix pcscd (sudo)'.")
        elif not probe.get("usb"):
            print("  Guest does not see the USB device yet. Try unplugging/replugging or 'YubiKey: Force re-detect'.")
        elif not probe.get("fido_rw"):
            print("  Guest sees USB, but FIDO /dev/hidraw* is missing or not writable by artem.")
        elif probe.get("ctap"):
            print(f"  Guest CTAP2 probe failed: {probe['ctap'].get('error')}")
    return 1


def cmd_on():
    if not vm_running():
        print("EPAM VM is not running — start the VM first.")
        return 1

    host_keys = find_host_yubikeys()
    qmp_keys = qmp_list_yubikeys()

    if not host_keys:
        print("YubiKey: NOT detected on host USB — insert it (or check the USB hub/cable).")
        if qmp_keys:
            print("  (A stale QEMU passthrough rule is still attached; click 'YubiKey → host' to clear it, or insert the key and retry.)")
        return 1

    hk = host_keys[0]
    if qmp_keys:
        # Verify the guest ACTUALLY has a working key instead of trusting QMP blindly.
        pid_matches = any(x.get("productid") == hk["pid"] for x in qmp_keys)
        probe, err = probe_guest(wink=True)
        if not err and pid_matches and probe and probe.get("ctap") and probe["ctap"].get("ok"):
            print(
                f"YubiKey: already in the VM and working — "
                f"{format_ctap(probe['ctap'], probe['fido_rw'])}"
            )
            chrome = probe.get("chrome") or {}
            if chrome.get("intercepted_hosts"):
                hosts = ", ".join(chrome["intercepted_hosts"])
                print(f"Warning: Bitwarden/extension is overriding WebAuthn on {hosts} — Chrome won't reach the YubiKey until you turn off Bitwarden passkeys (or exclude that site) and reload.")
            host_ev = host_recent_usb_events(hk["port"])
            if host_ev:
                print(f"Note: host USB hub/port disconnected recently ({len(host_ev)}x in 5m). If touch fails, click 'YubiKey: Force re-detect' or use a direct USB port.")
            return 0
        # Stale or mismatched passthrough: auto-recover!
        return _do_attach(hk, force=True, reason="passthrough was stale, re-attached")

    return _do_attach(hk, force=False)


def cmd_reattach():
    if not vm_running():
        print("EPAM VM is not running — start the VM first.")
        return 1

    host_keys = find_host_yubikeys()
    if not host_keys:
        removed = qmp_detach_all()
        msg = " (cleared stale QEMU rule)" if removed else ""
        print(f"YubiKey: NOT detected on host USB{msg} — insert the key and try again.")
        return 1

    return _do_attach(host_keys[0], force=True, reason="force re-detected")


def cmd_off():
    if not vm_running():
        print("EPAM VM is not running — YubiKey is on the host.")
        return 0

    removed = qmp_detach_all()
    if not removed:
        host_keys = find_host_yubikeys()
        if host_keys:
            hk = host_keys[0]
            print(f"YubiKey: already on the host (1050:{hk['pid_hex']} on port {hk['port']})")
        else:
            print("YubiKey: not attached to the VM (and not plugged into the host)")
        return 0

    time.sleep(1.0)
    host_keys = find_host_yubikeys()
    if host_keys:
        hk = host_keys[0]
        print(f"YubiKey: back on the host (1050:{hk['pid_hex']} on port {hk['port']})")
    else:
        print("YubiKey: detached from the VM (not currently plugged into the host)")
    return 0


def main():
    action = sys.argv[1] if len(sys.argv) > 1 else "test"
    if action == "on":
        return cmd_on()
    if action == "off":
        return cmd_off()
    if action in ("reattach", "reset", "force"):
        return cmd_reattach()
    if action in ("test", "status", "check"):
        return cmd_test()
    if action == "short":
        return cmd_short()
    print("usage: yubikey.py on|off|reattach|test|short", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
