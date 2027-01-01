#!/usr/bin/env python3
"""One-shot proximity hints. Proximity is not authentication."""
import re
import signal
import sys
import time
from pathlib import Path

from gi.repository import Gio, GLib


BLUEZ = "org.bluez"
ADAPTER = "org.bluez.Adapter1"
DEVICE = "org.bluez.Device1"
MANAGER = "org.freedesktop.DBus.ObjectManager"
PROPERTIES = "org.freedesktop.DBus.Properties"
WINDOW_MS, GAP_MS = 2000, 350
NEAR_DB, WEAK_DB = -69, -73
BEACON_DB = -70


def parse_address(text):
    address = text.strip().upper()
    if not re.fullmatch(r"(?:[0-9A-F]{2}:){5}[0-9A-F]{2}", address):
        raise ValueError
    return address


class Watcher:
    def __init__(self, bus, address, away=None, *, beacon=False):
        self.bus = bus
        self.address = address
        self.away = away
        self.beacon = beacon
        self.pending = None
        self.loop = GLib.MainLoop()
        self.cancelled = False
        self.shown_presence = None
        self.reset()

    def reset(self):
        self.previous = []
        self.latest = None
        self.advertised = False
        self.armed = False
        self.last_seen = self.weak_since = None
        self.away_previous = []
        self.connected_seen = False
        self.lost_since = None

    def detected(self, end):
        near = self.latest is not None and self.latest >= NEAR_DB
        if near and any(self.previous):
            if not self.away:
                return True
        self.previous = [*self.previous[-1:], near]
        return False

    def current_connected(self):
        reply = self.bus.call_sync(BLUEZ, self.device, PROPERTIES, "Get",
                                   GLib.Variant("(ss)", (DEVICE, "Connected")), None, 0, 1000, None)
        value = reply.unpack()[0]
        return value if type(value) is bool else None

    def show_presence(self, present):
        label = "present" if present else "absent"
        if label != self.shown_presence:
            self.shown_presence = label
            print(label, flush=True)

    def away_sample(self, connected, rssi, end):
        """Never treat a missing scan as proof of departure.

        Presence requires a live Bluetooth connection or a fresh strong LE
        reading. A fresh non-strong reading (weak or balanced) starts the fast
        departure timer even while the classic link is up; missing scan
        windows keep that timer running but never start it, so a stopped
        beacon service cannot lock a nearby phone. Only a fresh strong reading
        resets the timer. A dropped connection runs the loss timer; a missing
        device at startup, adapter power-off or scanner error returns early
        from run() and never locks.
        """
        strong = rssi is not None and rssi >= NEAR_DB
        weak = rssi is not None and rssi <= WEAK_DB
        present = connected is True or strong
        self.show_presence(present)
        if connected is True:
            self.connected_seen = True
        if not self.armed:
            if present and any(self.away_previous[-1:]):
                self.armed = True
            self.away_previous = [*self.away_previous[-1:], present]
            if not self.armed:
                return False
        weak_delay, lost_delay = self.away
        if strong:
            # A fresh strong reading from the current scan is the only thing
            # that cancels the departure timer.
            self.weak_since = None
            self.lost_since = None
            return False
        # A fresh reading below the strong threshold (weak or balanced) starts
        # the departure timer. Missing scans never start it, so a stopped
        # beacon service cannot lock a nearby phone; once started, missing
        # scans keep the timer running until a fresh strong reading resets it.
        if rssi is not None and self.weak_since is None:
            self.weak_since = end
        if self.weak_since is not None and end - self.weak_since >= weak_delay:
            return True
        if connected is True:
            # Classic Bluetooth persists well beyond the BLE range; the weak
            # timer above already covers a fresh non-strong reading.
            return False
        if connected is False:
            if self.connected_seen:
                if self.lost_since is None:
                    self.lost_since = end
                return end - self.lost_since >= lost_delay
            self.lost_since = None
        return False

    def cancel(self):
        self.cancelled = True
        self.loop.quit()

    @staticmethod
    def now():
        # Unlike CLOCK_MONOTONIC, this includes time spent suspended.
        return time.clock_gettime(time.CLOCK_BOOTTIME)

    def call(self, method, args=None):
        path, interface = ("/", MANAGER) if method == "GetManagedObjects" else (self.adapter, ADAPTER)
        return self.bus.call_sync(BLUEZ, path, interface, method, args, None, 0, 5000, None)

    def target(self):
        # Resolve identity and pairing only. Never use the cached RSSI here.
        objects = self.call("GetManagedObjects").unpack()[0]
        matches = []
        for path, interfaces in objects.items():
            if interfaces.get(ADAPTER, {}).get("Powered") is not True:
                continue
            device = path + "/dev_" + self.address.replace(":", "_")
            props = objects.get(device, {}).get(DEVICE, {})
            if props.get("Paired") is True and props.get("Address", "").upper() == self.address:
                matches.append((path, device))
        return matches[0] if len(matches) == 1 else None

    def current_rssi(self):
        # Only called after a fresh manufacturer-data signal. In that case
        # BlueZ's RSSI belongs to current advertisements, even though it does
        # not always repeat it in the same PropertiesChanged event.
        try:
            reply = self.bus.call_sync(BLUEZ, self.device, PROPERTIES, "Get",
                                       GLib.Variant("(ss)", (DEVICE, "RSSI")), None, 0, 1000, None)
            value = reply.unpack()[0]
        except GLib.Error:
            return None
        return value if type(value) is int and -127 <= value < 0 else None

    def state_changed(self, bus, sender, path, interface, name, args):
        kind, props, invalid = args.unpack()
        if path == self.adapter and kind == ADAPTER:
            if props.get("Powered", True) is not True or "Powered" in invalid:
                self.cancel()
        if path != self.device or kind != DEVICE:
            return
        if (props.get("Paired", True) is not True or props.get("Address", self.address) != self.address
                or "Paired" in invalid or "Address" in invalid):
            self.cancel()
            return
        if not self.away and not self.armed and (props.get("Connected") is False or "Connected" in invalid):
            self.reset()

    def changed(self, bus, sender, path, interface, name, args):
        kind, props, invalid = args.unpack()
        if path != self.device or kind != DEVICE:
            return
        if props.get("Connected") is False or "Connected" in invalid:
            return
        if self.away:
            return
        if self.beacon:
            # Check only the advertisement's shape. Never retain its contents.
            if "ManufacturerData" in props or "ManufacturerData" in invalid:
                data = props.get("ManufacturerData")
                frame = data.get(65535) if isinstance(data, dict) else None
                self.advertised = ("ManufacturerData" not in invalid
                                   and isinstance(frame, (bytes, list)) and len(frame) == 24
                                   and all(type(b) is int and 0 <= b <= 255 for b in frame))
                if self.advertised and "RSSI" not in props and "RSSI" not in invalid:
                    value = self.current_rssi()
                    self.latest = value if value is not None and value >= BEACON_DB else None
            if "RSSI" in props or "RSSI" in invalid:
                value = props.get("RSSI")
                self.latest = value if type(value) is int and BEACON_DB <= value < 0 and "RSSI" not in invalid else None
            # Drain already queued updates (including a weaker reading) first.
            if self.beacon_ready() and self.pending is None and self.loop.is_running():
                self.pending = GLib.idle_add(self.finish_beacon)
            return
        if "RSSI" in props:
            value = props["RSSI"]
            if type(value) is int and -127 <= value < 0:
                if not self.armed and value <= -73:
                    self.reset()
                if self.away:
                    self.last_seen = self.now()
                    if value > -73:
                        self.weak_since = None
                    elif self.armed and self.weak_since is None:
                        self.weak_since = self.last_seen
                self.latest = value

    def beacon_ready(self):
        return self.advertised and self.latest is not None

    def finish_beacon(self):
        self.pending = None
        if self.beacon_ready():
            self.loop.quit()

    def removed(self, bus, sender, path, interface, name, args):
        obj, interfaces = args.unpack()
        if (obj == self.device and DEVICE in interfaces) or (obj == self.adapter and ADAPTER in interfaces):
            self.cancel()

    def wait(self, ms):
        def expired():
            nonlocal timer
            timer = None
            self.loop.quit()

        timer = GLib.timeout_add(ms, expired)
        self.loop.run()
        if timer is not None:
            GLib.source_remove(timer)
        if self.pending is not None:
            GLib.source_remove(self.pending)
            self.pending = None

    def run(self):
        target = self.target()
        if not target:
            return False
        self.adapter, self.device = target
        self.call("SetDiscoveryFilter", GLib.Variant("(a{sv})", ({
            "Transport": GLib.Variant("s", "le"),
            "DuplicateData": GLib.Variant("b", True),
        },)))
        for path in target:
            self.bus.signal_subscribe(BLUEZ, PROPERTIES, "PropertiesChanged", path, None, 0, self.state_changed)
        self.bus.signal_subscribe(BLUEZ, MANAGER, "InterfacesRemoved", None, None, 0, self.removed)
        previous_start = None
        window = 1000 if self.beacon else WINDOW_MS
        while not self.cancelled:
            start = self.now()
            if previous_start is not None and start - previous_start > (window + GAP_MS) / 1000 + 0.5:
                self.reset()
            previous_start = start
            self.latest = None
            self.advertised = False
            connected = rssi = None
            self.call("StartDiscovery")
            try:
                # A new subscription per scan excludes queued reports from the gap.
                token = self.bus.signal_subscribe(
                    BLUEZ, PROPERTIES, "PropertiesChanged", self.device, DEVICE, 0, self.changed)
                try:
                    self.wait(window)
                    if self.away and not self.cancelled:
                        # Poll while discovery is still active: BlueZ clears the
                        # cached RSSI when discovery stops, so this is a fresh
                        # reading for the current window even when the value did
                        # not change and no PropertiesChanged was emitted.
                        connected = self.current_connected()
                        rssi = self.current_rssi()
                finally:
                    self.bus.signal_unsubscribe(token)
            finally:
                self.call("StopDiscovery")
            if self.cancelled or self.target() != target:
                return False
            stale = False
            if self.now() - start > window / 1000 + 0.5:
                self.reset()
                stale = True
            if self.beacon:
                if self.beacon_ready():
                    return True
                self.wait(GAP_MS)
                continue
            gap = self.now()
            self.wait(GAP_MS)
            end = self.now()
            if end - gap > GAP_MS / 1000 + 0.5 or end - start > (WINDOW_MS + GAP_MS) / 1000 + 0.5:
                self.reset()
                stale = True
            if self.away:
                if not self.cancelled and not stale and self.away_sample(connected, rssi, end):
                    return True
                continue
            if not self.cancelled and self.detected(end):
                return True
        return False


def main(args=()):
    try:
        away = None
        beacon = tuple(args) == ("--beacon",)
        if args and not beacon:
            if len(args) != 3 or args[0] != "--away" or not all(re.fullmatch("[0-9]+", s) for s in args[1:]):
                return 2
            away = tuple(map(int, args[1:]))
            if not all(5 <= delay <= 120 for delay in away):
                return 2
        address = parse_address((Path.home() / ".config/end4-phone/address").read_text("ascii"))
        watch = Watcher(Gio.bus_get_sync(Gio.BusType.SYSTEM, None), address, away, beacon=beacon)
        for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            GLib.unix_signal_add(GLib.PRIORITY_HIGH, sig, watch.cancel)
        if watch.run():
            print("beacon" if beacon else "away" if away else "near", flush=True)
            return 0
    except (OSError, ValueError, GLib.Error):
        pass  # Do not log addresses or BlueZ error details.
    return 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
