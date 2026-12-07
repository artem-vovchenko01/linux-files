#!/usr/bin/env python3
"""Unlock the GNOME login keyring without a password prompt.

GDM autologin skips the password, so PAM cannot unlock the login keyring.
This script unlocks it with a password stored in PASSWORD_FILE, through
gnome-keyring's own D-Bus method UnlockWithMasterPassword.

The stored password is a random one that only opens the keyring, never the
login (sudo) password: any process of this user could read the file.

  keyring-autounlock.py rekey          give the keyring a new random
                                       password and store it
  keyring-autounlock.py rekey --ask    same, with a password you choose
  keyring-autounlock.py status         show whether the keyring is locked
  keyring-autounlock.py unlock         unlock once
  keyring-autounlock.py run            unlock, then again after resume
                                       or screen unlock (systemd service)
"""
import getpass
import secrets
import os
import socket
import sys

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

PASSWORD_FILE = os.path.expanduser("~/.config/keyring-autounlock/password")
BUS_NAME = "org.freedesktop.secrets"
SERVICE = "/org/freedesktop/secrets"
COLLECTION = "/org/freedesktop/secrets/collection/login"
INTERNAL = "org.gnome.keyring.InternalUnsupportedGuiltRiddenInterface"


def log(msg):
    print(msg, file=sys.stderr, flush=True)


def call(bus, path, iface, method, args, reply="()"):
    return bus.call_sync(
        BUS_NAME, path, iface, method, args, GLib.VariantType(reply),
        Gio.DBusCallFlags.NONE, 10000, None)


def is_locked(bus):
    v = call(bus, COLLECTION, "org.freedesktop.DBus.Properties", "Get",
             GLib.Variant("(ss)", ("org.freedesktop.Secret.Collection",
                                   "Locked")), "(v)")
    return v.unpack()[0]


def unlock(bus, password):
    _, session = call(bus, SERVICE, "org.freedesktop.Secret.Service",
                      "OpenSession",
                      GLib.Variant("(sv)", ("plain", GLib.Variant("s", ""))),
                      "(vo)").unpack()
    secret = (session, b"", password.encode(), "text/plain")
    try:
        call(bus, SERVICE, INTERNAL, "UnlockWithMasterPassword",
             GLib.Variant("(o(oayays))", (COLLECTION, secret)))
    finally:
        call(bus, session, "org.freedesktop.Secret.Session", "Close",
             GLib.Variant("()", ()))


def lock(bus):
    call(bus, SERVICE, "org.freedesktop.Secret.Service", "Lock",
         GLib.Variant("(ao)", ([COLLECTION],)), "(aoo)")


def read_password():
    with open(PASSWORD_FILE, encoding="utf-8") as f:
        return f.read().rstrip("\n")


def ensure_unlocked(bus):
    """Return True when the keyring ends up unlocked."""
    try:
        if not is_locked(bus):
            return True
        unlock(bus, read_password())
        if is_locked(bus):
            log("Unlock call returned, but the keyring is still locked.")
            return False
        log("Login keyring unlocked.")
        return True
    except (GLib.Error, OSError) as e:
        log(f"Could not unlock the login keyring: {e}")
        return False


def sd_notify(state):
    addr = os.environ.get("NOTIFY_SOCKET")
    if not addr:
        return
    if addr.startswith("@"):
        addr = "\0" + addr[1:]
    with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as s:
        s.sendto(state.encode(), addr)


def run():
    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    ensure_unlocked(bus)
    sd_notify("READY=1")

    def on_screensaver(conn, sender, path, iface, signal, params, data):
        if not params.unpack()[0]:
            ensure_unlocked(bus)

    def on_sleep(conn, sender, path, iface, signal, params, data):
        if not params.unpack()[0]:
            ensure_unlocked(bus)

    bus.signal_subscribe(None, "org.gnome.ScreenSaver", "ActiveChanged",
                         "/org/gnome/ScreenSaver", None,
                         Gio.DBusSignalFlags.NONE, on_screensaver, None)
    system = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
    system.signal_subscribe("org.freedesktop.login1",
                            "org.freedesktop.login1.Manager",
                            "PrepareForSleep", "/org/freedesktop/login1",
                            None, Gio.DBusSignalFlags.NONE, on_sleep, None)
    GLib.MainLoop().run()


def change_password(bus, old, new):
    _, session = call(bus, SERVICE, "org.freedesktop.Secret.Service",
                      "OpenSession",
                      GLib.Variant("(sv)", ("plain", GLib.Variant("s", ""))),
                      "(vo)").unpack()
    try:
        call(bus, SERVICE, INTERNAL, "ChangeWithMasterPassword",
             GLib.Variant("(o(oayays)(oayays))", (
                 COLLECTION,
                 (session, b"", old.encode(), "text/plain"),
                 (session, b"", new.encode(), "text/plain"))))
    finally:
        call(bus, session, "org.freedesktop.Secret.Session", "Close",
             GLib.Variant("()", ()))


def write_private(path, text):
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(text)
        f.flush()
        os.fsync(f.fileno())


def rekey(ask):
    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    if os.path.exists(PASSWORD_FILE):
        old = read_password()
    else:
        old = getpass.getpass("Current login keyring password: ")
    if ask:
        new = getpass.getpass("New keyring password (not your login one): ")
        if not new or new != getpass.getpass("Again: "):
            sys.exit("Empty, or the two entries differ. Nothing changed.")
    else:
        new = secrets.token_urlsafe(32)

    # The new password reaches the disk before the keyring uses it, so a
    # crash at any point leaves a file that opens the keyring.
    pending = PASSWORD_FILE + ".new"
    write_private(pending, new)
    try:
        change_password(bus, old, new)
    except GLib.Error as e:
        os.unlink(pending)
        sys.exit(f"Keyring password not changed: {e.message}")
    os.replace(pending, PASSWORD_FILE)

    lock(bus)
    unlock(bus, new)
    if is_locked(bus):
        sys.exit(f"Changed, but the test unlock failed. Password file: "
                 f"{PASSWORD_FILE}")
    print(f"The login keyring has a new password, stored in {PASSWORD_FILE}."
          " The old password no longer opens it.")


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "status"
    if cmd == "run":
        run()
    elif cmd == "rekey":
        rekey("--ask" in sys.argv[2:])
    elif cmd == "unlock":
        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        sys.exit(0 if ensure_unlocked(bus) else 1)
    elif cmd == "status":
        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        print("locked" if is_locked(bus) else "unlocked")
        print("password file:",
              "present" if os.path.exists(PASSWORD_FILE) else "missing")
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
