#!/usr/bin/env python3
"""Contract tests for the brightness manager hardening.

Hardware first (sysfs backlight / DDC-CI), simulation only when neither
answers — and every step must fail loudly instead of silently diverging:
per-monitor init with a watchdog, DDC-write-failure downgrade to the
software layer, raw sysfs writes, periodic readback, and a keybind
fallback that works while the shell is down.
"""

import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BRIGHTNESS = ROOT / "services/Brightness.qml"
KEYBINDS = ROOT / "defaults/hyprland/keybinds.json"
FALLBACK = ROOT / "scripts/brightness/brightness-fallback.sh"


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


class BrightnessHardeningTests(unittest.TestCase):
    def setUp(self):
        self.text = BRIGHTNESS.read_text()

    def test_sysfs_writes_use_raw_values_and_the_real_binary(self):
        # The /usr/local/bin wrapper forces -d amdgpu_bl1 onto every call;
        # the manager must address devices itself via the packaged binary,
        # and write raw values instead of integer percents (100 steps
        # thrown away from a 65535-step panel).
        self.assertIn('"/usr/bin/brightnessctl"', self.text)
        sync = block_after(self.text, "function syncBrightness()")
        self.assertNotIn("${valuePercentNumber}%", sync)
        self.assertIn("rawMaxBrightness", sync)

    def test_detection_has_a_watchdog_and_per_monitor_init(self):
        self.assertIn("detectionWatchdog", self.text)
        self.assertIn("maybeInitializeAll", self.text)
        self.assertIn("function maybeInitialize()", self.text)

    def test_failed_ddc_probe_cascades_to_sysfs_then_software(self):
        failed = block_after(self.text, "function probeFailed()")
        self.assertIn("startSysfsProbe", failed)
        self.assertIn("enterSoftware", failed)

    def test_write_failures_downgrade_to_software_with_a_log_line(self):
        write = block_after(self.text, "readonly property Process writeProc")
        self.assertIn("onExited", write)
        self.assertIn("console.warn", write)
        self.assertIn("downgradeToSoftware", write)

    def test_hardware_level_is_read_back_periodically(self):
        self.assertIn("id: readbackTimer", self.text)
        self.assertIn("readProc", self.text)

    def test_software_floor_matches_hardware_minimum_step(self):
        self.assertIn("function softwareDimOpacityFor", self.text)
        self.assertIn("* 0.99", self.text)

    def test_brightness_keys_fall_back_without_the_shell(self):
        binds = {b["id"]: b for b in json.loads(KEYBINDS.read_text())["binds"]}
        for bind_id, direction in (("bind-19", "up"), ("bind-20", "down")):
            command = binds[bind_id]["dispatch"]["command"]
            self.assertIn("brightness-fallback.sh", command)
            self.assertIn(direction, command)
        script = FALLBACK.read_text()
        self.assertIn("ipc call brightness", script)
        self.assertIn("/sys/class/backlight", script)


class QuickSliderGammaTests(unittest.TestCase):
    def test_native_slider_move_does_not_reset_gamma(self):
        text = (ROOT / "modules/ii/sidebarRight/QuickSliders.qml").read_text()
        native = block_after(text, "function setNativeBrightness")
        self.assertNotIn("setGamma(100)", native)


if __name__ == "__main__":
    unittest.main()
