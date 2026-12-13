#!/usr/bin/env python3
"""Contract tests for services/Battery.qml glitch guards.

At 100% on AC, UPower refreshes the device and can expose a transient
reading of 0% with state Unknown (visible in `upower -d` history), while
the settled state is FullyCharged — which the old `isCharging` check
(Charging only) treated as "not charging". The old handlers then fired
"Critically low battery" and `systemctl suspend` instantly, and looped
after every resume while the reading settled.
"""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BATTERY = ROOT / "services/Battery.qml"


def block_after(text, marker):
    start = text.index(marker)
    brace = text.index("{", start)
    depth = 0
    for i in range(brace, len(text)):
        if text[i] == "{":
            depth += 1
        elif text[i] == "}":
            depth -= 1
            if depth == 0:
                return text[brace:i]
    raise AssertionError("unbalanced braces after %r" % marker)


class BatteryGlitchGuardTests(unittest.TestCase):
    def setUp(self):
        self.text = BATTERY.read_text()

    def test_full_charge_on_ac_counts_as_plugged_in(self):
        self.assertIn("UPowerDeviceState.FullyCharged", self.text)
        plugged = block_after(self.text, "function stateIsPluggedIn")
        self.assertIn("FullyCharged", plugged)
        self.assertIn("PendingCharge", plugged)

    def test_guards_require_explicit_discharging(self):
        self.assertIn("function stateIsDischarging", self.text)
        self.assertIn("UPowerDeviceState.Discharging", self.text)
        suspending = next(
            l for l in self.text.splitlines()
            if "property bool isSuspendingAndNotCharging" in l)
        self.assertIn("isDischarging", suspending)

    def test_untrusted_readings_are_ignored(self):
        self.assertIn("function readingIsValid", self.text)
        valid = block_after(self.text, "function readingIsValid")
        self.assertIn("UPowerDeviceState.Unknown", valid)
        # The low/critical/suspend flags are gated on a trustworthy reading.
        for name in ("isLow:", "isCritical:", "isSuspending:"):
            line = next(l for l in self.text.splitlines() if name in l)
            self.assertIn("readingValid", line, name)

    def test_suspend_is_debounced_and_logged(self):
        handler = block_after(
            self.text, "onIsSuspendingAndNotChargingChanged:")
        self.assertNotIn("execDetached", handler,
                         "suspend must not fire on the first low reading")
        self.assertIn("suspendDebounceTimer", handler)
        timer = block_after(self.text, "id: suspendDebounceTimer")
        self.assertIn("console.warn", timer)
        self.assertIn("systemctl suspend", timer)


if __name__ == "__main__":
    unittest.main()
