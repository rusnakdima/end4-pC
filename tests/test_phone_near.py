"""Synthetic BlueZ events only: never acquire a system bus or touch a radio."""
import io
import runpy
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

helper = runpy.run_path(str(Path(__file__).resolve().parents[1] / "scripts/lock/phone-near.py"))
Watcher = helper["Watcher"]
address = ":".join(f"{i:02X}" for i in range(10, 16))
adapter = "/org/bluez/hci1"
device = adapter + "/dev_" + address.replace(":", "_")
DEVICE, ADAPTER = "org.bluez.Device1", "org.bluez.Adapter1"
advert = {"ManufacturerData": {65535: [0] * 24}}


class PhoneNear(unittest.TestCase):
    def setUp(self):
        self.objects = {
            adapter: {ADAPTER: {"Powered": True}},
            device: {DEVICE: {"Address": address, "Paired": True, "Connected": True, "RSSI": -25}},
        }
        self.bus = Mock()
        def call_sync(service, path, interface, method, args, *rest):
            result = Mock()
            if method == "GetManagedObjects":
                result.unpack.return_value = (self.objects,)
            elif interface == "org.freedesktop.DBus.Properties" and method == "Get":
                key = args.unpack()[1]
                result.unpack.return_value = (self.objects.get(path, {}).get(DEVICE, {}).get(key),)
            else:
                result.unpack.return_value = None
            return result
        self.bus.call_sync.side_effect = call_sync
        self.subscriptions = {}
        self.bus.signal_subscribe.side_effect = self.subscribe
        self.bus.signal_unsubscribe.side_effect = self.subscriptions.pop
        self.watch = Watcher(self.bus, address)

    def subscribe(self, sender, interface, name, path, arg, flags, callback):
        token = len(self.subscriptions)
        self.subscriptions[token] = (path, callback)
        return token

    def report(self, path, props):
        args = Mock()
        args.unpack.return_value = (DEVICE, props, [])
        for target, callback in self.subscriptions.values():
            if path == target:
                callback(None, None, path, None, None, args)

    def test_address(self):
        parse = helper["parse_address"]
        self.assertEqual(parse(address.lower() + "\n"), address)
        for bad in ("", "phone", address * 2, address + "\n" + address):
            with self.assertRaises(ValueError):
                parse(bad)

    def test_identity_and_power_required(self):
        for obj, key, value in ((adapter, "Powered", False), (device, "Paired", False),
                                (device, "Address", "different")):
            props = next(iter(self.objects[obj].values()))
            with patch.dict(props, {key: value}):
                self.assertFalse(self.watch.run())
        self.assertNotIn("StartDiscovery", self.methods())

    def methods(self):
        return [c.args[3] for c in self.bus.call_sync.call_args_list]

    def simulate(self, windows):
        def wait(ms):
            if ms == 350:
                return
            if not windows:
                self.watch.cancel()
                return
            for event in windows.pop(0):
                path, props = event if isinstance(event, tuple) else (device, {"RSSI": event})
                self.report(path, props)
        self.watch.wait = wait
        return self.watch.run()

    def test_two_of_three_latest_near(self):
        self.assertTrue(self.simulate([[-69, -68], [-72], [-69]]))
        scans = [m for m in self.methods() if m in ("StartDiscovery", "StopDiscovery")]
        self.assertEqual(scans, ["StartDiscovery", "StopDiscovery"] * 3)

    def beacon(self, windows):
        self.subscriptions.clear()
        self.watch = Watcher(self.bus, address, beacon=True)
        return self.simulate(windows)

    def test_beacon_needs_fresh_advert_and_current_strong_rssi(self):
        self.objects[device][DEVICE].update(advert)
        self.assertFalse(self.beacon([[], [-25], [-25]]))
        self.assertTrue(self.beacon([[], [(device, advert)]]))
        self.objects[device][DEVICE]["RSSI"] = -71
        self.assertFalse(self.beacon([[(device, advert)]]))
        self.assertTrue(self.beacon([[(device, advert), -50]]))
        self.assertEqual(self.methods().count("Get"), 3)
        self.assertTrue(self.beacon([[(device, advert), -70]]))

    def test_beacon_rejects_mismatch_weak_and_disconnect(self):
        for bad in ({42: bytes(24)}, {65535: bytes(23)}, {65535: bytes(25)}, {65535: "x" * 24}):
            self.assertFalse(self.beacon([[-50, (device, {"ManufacturerData": bad})]]))
        self.assertFalse(self.beacon([[-50, (device + "0", advert)]]))
        self.assertFalse(self.beacon([[-50, (device, advert), -71]]))
        self.assertFalse(self.beacon([[-50, (device, {"Connected": False})]]))
        self.assertFalse(self.beacon([[-50, (device, advert), (device, {"Paired": False})]]))

    def test_beacon_suspend_and_cancel(self):
        for action in ("suspend", "cancel"):
            self.subscriptions.clear()
            self.watch = Watcher(self.bus, address, beacon=True)
            with patch.object(self.watch, "now", return_value=0) as clock:
                def wait(ms):
                    if ms == 350 or clock.return_value:
                        self.watch.cancel()
                        return
                    self.assertEqual(ms, 1000)
                    self.report(device, {**advert, "RSSI": -60})
                    if action == "suspend":
                        clock.return_value += 60
                    else:
                        self.watch.cancel()
                self.watch.wait = wait
                self.assertFalse(self.watch.run())

    def test_beacon_early_exit(self):
        self.watch = Watcher(self.bus, address, beacon=True)
        helper["GLib"].idle_add(self.report, device, {**advert, "RSSI": -55})
        with patch.object(self.watch, "wait", wraps=self.watch.wait) as wait:
            self.assertTrue(self.watch.run())
            wait.assert_called_once_with(1000)
        self.assertEqual(self.methods().count("StopDiscovery"), 1)

    def test_beacon_cli(self):
        main = helper["main"]
        with patch.object(Path, "read_text", return_value=address), \
                patch.dict(main.__globals__, Gio=Mock(), GLib=Mock(), Watcher=Mock()) as env, \
                patch("sys.stdout", new_callable=io.StringIO) as output:
            self.assertNotEqual(main(["--beacon", "extra"]), 0)
            env["Watcher"].return_value.run.side_effect = [False, True]
            self.assertNotEqual(main(["--beacon"]), 0)
            self.assertEqual(main(["--beacon"]), 0)
            self.assertEqual(output.getvalue(), "beacon\n")

    def test_gap_and_late_weak_sample(self):
        def wait(ms):
            if self.methods().count("StartDiscovery") == 3:
                self.watch.cancel()
                return
            for value in ([-50] if ms == 350 or self.methods().count("StartDiscovery") == 2
                          else [-50, -73]):
                self.report(device, {"RSSI": value})
        self.watch.wait = wait
        self.assertFalse(self.watch.run())

    def test_output(self):
        main = helper["main"]
        with patch.object(Path, "read_text", return_value=address), \
                patch.dict(main.__globals__, Gio=Mock(), GLib=Mock(), Watcher=Mock()) as env:
            for success in (False, True):
                env["Watcher"].return_value.run.return_value = success
                with patch("sys.stdout", new_callable=io.StringIO) as output:
                    self.assertEqual(main(), 0 if success else 1)
                    self.assertEqual(output.getvalue(), "near\n" if success else "")

    def test_cache_duplicates_and_other_devices_do_not_count(self):
        self.assertFalse(self.simulate([[], [-55, -55], [(device + "0", {"RSSI": -55})], [], [-55]]))
        self.assertEqual(self.methods().count("StopDiscovery"), 6)

    def test_cancel_during_real_loop_stops_only_own_scan(self):
        helper["GLib"].idle_add(self.watch.cancel)
        self.assertFalse(self.watch.run())
        self.assertEqual(self.methods().count("StartDiscovery"), 1)
        self.assertEqual(self.methods().count("StopDiscovery"), 1)
        self.bus.signal_unsubscribe.assert_called_once()

    def test_history_resets(self):
        for event in (-73, (device, {"Connected": False})):
            self.setUp()
            self.assertFalse(self.simulate([[-60], [event], [-60]]))

    def test_suspend_between_scan_iterations(self):
        # Suspend after the gap check, before the next StartDiscovery.
        times = [0, 2, 2, 2.35, 62.35, 64.35, 64.35, 64.70, 64.70]
        with patch.object(self.watch, "now", side_effect=times):
            self.assertFalse(self.simulate([[-60], [-60]]))

    def test_suspend_discards_old_reports(self):
        with patch.object(self.watch, "now", return_value=0) as clock:
            def wait(ms):
                if ms == 350:
                    clock.return_value += 60
                elif clock.return_value > 60:
                    self.watch.cancel()
                else:
                    self.report(device, {"RSSI": -50})
            self.watch.wait = wait
            self.assertFalse(self.watch.run())

    def away(self, windows, delays=(10, 20), connected=True, quiet=True):
        self.subscriptions.clear()
        props = self.objects[device][DEVICE]
        props["Connected"] = connected
        props.pop("RSSI", None)
        self.watch = Watcher(self.bus, address, delays)
        self.presence = []
        if quiet:
            def record_presence(present):
                label = "present" if present else "absent"
                if label != self.watch.shown_presence:
                    self.watch.shown_presence = label
                    self.presence.append(present)
            self.watch.show_presence = record_presence
        clock = 0

        def wait(ms):
            nonlocal clock
            clock += ms / 1000
            if ms == 350:
                return
            if not windows:
                self.watch.cancel()
                return
            props.pop("RSSI", None)
            for event in windows.pop(0):
                if event == "suspend":
                    clock += 60
                elif event == "poweroff":
                    self.objects[adapter][ADAPTER]["Powered"] = False
                elif event == "cancel":
                    self.watch.cancel()
                elif event == "scanner-error":
                    self.bus.call_sync.side_effect = helper["GLib"].Error("scan stopped")
                elif event == "disconnect":
                    props["Connected"] = False
                elif event == "connect":
                    props["Connected"] = True
                elif event == "unpair":
                    props["Paired"] = False
                elif event == "remove":
                    self.objects.pop(device, None)
                else:
                    props["RSSI"] = event

        self.watch.now = lambda: clock
        self.watch.wait = wait
        return self.watch.run()

    def test_away_missing_scans_while_connected_never_lock(self):
        # A stopped beacon service produces no readings; silence alone must
        # never lock a phone that is still connected/nearby.
        self.assertFalse(self.away([[]] * 12, (5, 5)))
        self.assertEqual(self.presence, [True])

    def test_away_locks_only_after_connection_drop_and_loss(self):
        self.assertFalse(self.away([[-60], [-60]], (5, 5)))  # still strong
        self.assertFalse(self.away([[-60], [-60], ["disconnect"], [], []], (5, 5)))
        self.assertTrue(self.away([[-60], [-60], ["disconnect"]] + [[]] * 3, (5, 5)))
        self.assertFalse(self.away([[-60], [-60], ["disconnect"]], (5, 5)))

    def test_away_reconnect_or_fresh_strong_rssi_cancels_loss(self):
        self.assertFalse(self.away([[-60], [-60], ["disconnect"], [], ["connect", -60]], (5, 5)))
        self.assertFalse(self.away([[-60], [-60], ["disconnect"], [], [-60], [], [], [-60], [], []], (5, 5)))

    def test_away_weak_or_balanced_while_connected_locks_after_weak_delay(self):
        self.assertFalse(self.away([[-60], [-60]], (5, 5)))
        self.assertFalse(self.away([[-60], [-60], []], (5, 5)))
        self.assertFalse(self.away([[-60], [-60]] + [[]] * 4, (5, 5)))
        self.assertTrue(self.away([[-60], [-60], [-80], [], [], []], (5, 5)))
        self.assertTrue(self.away([[-60], [-60], [-70], [], [], []], (5, 5)))
        self.assertFalse(self.away([[-60], [-60], [-80], [-80], [-60], [-80], [-80]], (5, 5)))

    def test_away_needs_arming_and_fresh_weak_confirmation(self):
        self.assertFalse(self.away([[-60]] + [[-80]] * 10, (5, 5), connected=False))
        self.assertFalse(self.away([[-60], [-60], [-80], [-60]] + [[]] * 8, (5, 5), connected=False))
        self.assertTrue(self.away([[-60], [-60], [-80], [], [], []], (5, 5), connected=False))

    def test_away_stronger_resets_weak(self):
        self.assertFalse(self.away([[-60], [-60], [-80], [-80], [-60], [-80], [-80]], (5, 5), connected=False))

    def test_away_missing_after_disconnect_needs_loss_delay(self):
        # No lock while missing without arming.
        self.assertFalse(self.away([[], []] + [[]] * 10, (5, 5), connected=False))
        # A dropped connection starts the loss timer; missing scans then count.
        self.assertFalse(self.away([[-60], [-60], ["disconnect"], [], []], (5, 5)))
        self.assertTrue(self.away([[-60], [-60], ["disconnect"]] + [[]] * 3, (5, 5)))

    def test_away_unavailable_and_suspended_never_lock(self):
        self.assertFalse(self.away([[], [], ["disconnect"]] + [[]] * 10, (5, 5), connected=False))
        self.assertFalse(self.away([[], [], ["disconnect"], [], ["suspend"]] + [[]] * 10, (5, 5)))
        self.assertFalse(self.away([[], [], ["disconnect"], [], ["cancel"]], (5, 5)))
        self.assertFalse(self.away([[], [], ["disconnect"], [], ["poweroff"]], (5, 5)))
        self.assertFalse(self.away([[], [], ["disconnect"], [], ["unpair"]], (5, 5)))
        self.assertFalse(self.away([[], [], ["disconnect"], [], ["remove"]], (5, 5)))
        self.assertEqual(self.methods().count("StartDiscovery"), self.methods().count("StopDiscovery"))

    def test_away_scanner_failure_at_loss_deadline(self):
        with self.assertRaises(helper["GLib"].Error):
            self.away([[], [], ["disconnect"], ["scanner-error"]], (5, 5))
        self.assertEqual(self.methods()[-1], "StopDiscovery")

    def test_away_presence_output(self):
        import contextlib
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertFalse(self.away([[-60], ["disconnect"], ["connect"], ["cancel"]],
                                       (5, 5), quiet=False))
        self.assertEqual(out.getvalue().splitlines(), ["present", "absent", "present"])

    def test_away_cli(self):
        main = helper["main"]
        with patch.object(Path, "read_text", return_value=address), \
                patch.dict(main.__globals__, Gio=Mock(), GLib=Mock(), Watcher=Mock()) as env, \
                patch("sys.stdout", new_callable=io.StringIO) as output:
            for args in (["--away"], ["--away", "10", "121"], ["--away", "4", "20"],
                         ["--away", "5.5", "10"], ["other", "10", "20"]):
                self.assertNotEqual(main(args), 0)
            env["Watcher"].assert_not_called()
            self.assertEqual(main(["--away", "10", "20"]), 0)
            self.assertEqual(output.getvalue(), "away\n")


if __name__ == "__main__":
    unittest.main()
