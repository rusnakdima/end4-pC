#!/usr/bin/env python3
"""Tests for the touchpad 3/4/5-finger tap ripple observer daemon."""

import importlib.util
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
SCRIPT = REPO / "scripts" / "touchpad-tap-ripple.py"


def load_module():
    spec = importlib.util.spec_from_file_location("touchpad_tap_ripple", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def feed_tap(tracker, fingers=3, stagger_ms=0, up_t=120.0, move=0):
    """Feed one full gesture; return the last feed() result (classification)."""
    result = None
    for slot in range(fingers):
        result = tracker.feed(slot, True, 500 + slot * 100, 400, slot * stagger_ms)
    if move:
        mid_t = up_t / 2
        for slot in range(fingers):
            result = tracker.feed(slot, True, 500 + slot * 100 + move, 400, mid_t)
    for slot in range(fingers):
        result = tracker.feed(slot, False, 500 + slot * 100 + move, 400, up_t)
    return result


class TapTrackerTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mod = load_module()

    def tracker(self):
        return self.mod.TapTracker()

    def test_three_finger_tap_classifies(self):
        self.assertEqual(feed_tap(self.tracker(), fingers=3), 3)

    def test_four_finger_tap_classifies(self):
        self.assertEqual(feed_tap(self.tracker(), fingers=4), 4)

    def test_five_finger_tap_classifies(self):
        self.assertEqual(feed_tap(self.tracker(), fingers=5), 5)

    def test_staggered_three_finger_tap_classifies(self):
        self.assertEqual(feed_tap(self.tracker(), fingers=3, stagger_ms=30, up_t=150), 3)

    def test_swipe_is_not_a_tap(self):
        self.assertIsNone(feed_tap(self.tracker(), fingers=3, move=300))

    def test_hold_is_not_a_tap(self):
        self.assertIsNone(feed_tap(self.tracker(), fingers=3, up_t=600))

    def test_two_finger_tap_is_ignored(self):
        self.assertIsNone(feed_tap(self.tracker(), fingers=2))

    def test_small_creep_still_a_tap(self):
        self.assertEqual(feed_tap(self.tracker(), fingers=3, move=40), 3)

    def test_never_simultaneous_is_not_a_tap(self):
        tracker = self.tracker()
        result = None
        t = 0.0
        for slot in range(3):
            tracker.feed(slot, True, 500 + slot * 100, 400, t)
            result = tracker.feed(slot, False, 500 + slot * 100, 400, t + 50)
            t += 70
        self.assertIsNone(result)

    def test_tracker_resets_between_gestures(self):
        tracker = self.tracker()
        self.assertEqual(feed_tap(tracker, fingers=3, up_t=120), 3)
        # Second gesture on the same tracker, this time a swipe starting at t=500.
        result = None
        for slot in range(3):
            result = tracker.feed(slot, True, 500 + slot * 100, 400, 500 + slot * 10)
        for slot in range(3):
            result = tracker.feed(slot, True, 500 + slot * 100 + 300, 400, 560)
        for slot in range(3):
            result = tracker.feed(slot, False, 500 + slot * 100 + 300, 400, 620)
        self.assertIsNone(result)

    def test_move_units_for_mm(self):
        self.assertEqual(self.mod.move_units_for_mm(6.0, 12), 72.0)
        self.assertEqual(self.mod.move_units_for_mm(6.0, 0), 72.0)


class DeviceSessionTest(unittest.TestCase):
    """Feed synthetic MT frames through _DeviceSession into a tracker."""

    @classmethod
    def setUpClass(cls):
        cls.mod = load_module()

    def _session(self, taps):
        tracker = self.mod.TapTracker()
        return self.mod._DeviceSession(None, tracker, taps.append)

    def _frame(self, session, events, t_ms):
        from evdev import ecodes

        class Ev:
            def __init__(self, type_, code, value):
                self.type, self.code, self.value = type_, code, value

            def timestamp(self):
                return t_ms / 1000.0

        for code, value in events:
            session.handle(Ev(ecodes.EV_ABS, code, value))
        syn = Ev(ecodes.EV_SYN, ecodes.SYN_REPORT, 0)
        session.handle(syn)
        session.flush(syn.timestamp() * 1000.0)

    def test_three_finger_tap_frame_classifies(self):
        from evdev import ecodes

        taps = []
        session = self._session(taps)
        for slot in range(3):
            self._frame(session, [
                (ecodes.ABS_MT_SLOT, slot),
                (ecodes.ABS_MT_TRACKING_ID, 100 + slot),
                (ecodes.ABS_MT_POSITION_X, 500 + slot * 100),
                (ecodes.ABS_MT_POSITION_Y, 400),
            ], slot * 10.0)
        for slot in range(3):
            self._frame(session, [
                (ecodes.ABS_MT_SLOT, slot),
                (ecodes.ABS_MT_TRACKING_ID, -1),
            ], 120.0)
        self.assertEqual(taps, [3])

    def test_swipe_frames_do_not_classify(self):
        from evdev import ecodes

        taps = []
        session = self._session(taps)
        for slot in range(3):
            self._frame(session, [
                (ecodes.ABS_MT_SLOT, slot),
                (ecodes.ABS_MT_TRACKING_ID, 200 + slot),
                (ecodes.ABS_MT_POSITION_X, 500 + slot * 100),
                (ecodes.ABS_MT_POSITION_Y, 400),
            ], slot * 10.0)
        for slot in range(3):
            self._frame(session, [
                (ecodes.ABS_MT_SLOT, slot),
                (ecodes.ABS_MT_POSITION_X, 800 + slot * 100),
                (ecodes.ABS_MT_POSITION_Y, 400),
            ], 60.0)
        for slot in range(3):
            self._frame(session, [
                (ecodes.ABS_MT_SLOT, slot),
                (ecodes.ABS_MT_TRACKING_ID, -1),
            ], 120.0)
        self.assertEqual(taps, [])


class TapRippleDaemonWiringTest(unittest.TestCase):
    def script(self):
        return SCRIPT.read_text(encoding="utf-8")

    def test_dispatch_uses_existing_finger_shortcuts(self):
        text = self.script()
        self.assertIn('"hyprctl"', text)
        self.assertIn('"dispatch"', text)
        self.assertIn("hl.dsp.global(", text)
        self.assertIn("quickshell:mouseClickRipple:finger", text)

    def test_dispatch_ripple_builds_lua_dispatch(self):
        mod = load_module()
        calls = []

        class FakeResult:
            returncode = 0

        def fake_run(argv, **kwargs):
            calls.append(argv)
            return FakeResult()

        original = mod.subprocess.run
        mod.subprocess.run = fake_run
        try:
            self.assertTrue(mod.dispatch_ripple(4))
        finally:
            mod.subprocess.run = original
        self.assertEqual(calls, [[
            "hyprctl", "dispatch",
            'hl.dsp.global("quickshell:mouseClickRipple:finger4")',
        ]])

    def test_daemon_never_grabs_the_device(self):
        self.assertNotIn("grab()", self.script())

    def test_daemon_uses_real_evdev_read_api(self):
        # python-evdev InputDevice has read(), not read_events(); calling the
        # latter crash-loops the service on the first touchpad event.
        text = self.script()
        self.assertNotIn(".read_events(", text)
        self.assertIn(".read()", text)

    def test_device_is_matched_by_capability_not_event_path(self):
        text = self.script()
        self.assertIn("ABS_MT_TRACKING_ID", text)
        self.assertIn('"touchpad"', text)

    def test_user_unit_runs_the_observer_script(self):
        unit = (REPO / "systemd/user/end4pc-touchpad-tap-ripple.service").read_text(
            encoding="utf-8")
        self.assertIn(
            "ExecStart=/usr/bin/python3 "
            "%h/.config/quickshell/end4-pC/scripts/touchpad-tap-ripple.py", unit)
        self.assertIn("Restart=always", unit)

    def test_installer_deploys_and_enables_the_unit(self):
        for name in ("install.sh", "sync.sh"):
            text = (REPO / name).read_text(encoding="utf-8")
            self.assertIn("end4pc-touchpad-tap-ripple.service", text, name)
            self.assertIn("default.target.wants", text, name)

    def test_sync_skips_unit_when_python_evdev_missing(self):
        # sync.sh must not enable a unit whose interpreter dependency is
        # absent; that is an ImportError crash-loop, not a feature.
        text = (REPO / "sync.sh").read_text(encoding="utf-8")
        self.assertIn("import evdev", text)
        self.assertIn("python-evdev missing", text)

    def test_python_evdev_is_a_declared_package(self):
        self.assertIn("python-evdev", (REPO / "install-system.sh").read_text(
            encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
