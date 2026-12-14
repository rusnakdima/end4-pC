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


if __name__ == "__main__":
    unittest.main()
