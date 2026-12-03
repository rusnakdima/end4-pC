"""Brightness must work on every screen, not just DDC/backlight panels.

The external ARZOPA has no DDC/CI and no sysfs backlight. The old fallback
called `brightnessctl --class backlight`, which on a laptop writes the internal
panel while the external monitor stays unchanged. These tests pin the generic
fallback and the per-monitor write path that make any screen controllable.
"""

import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BRIGHTNESS = (ROOT / "services/Brightness.qml").read_text()
CONFIG = (ROOT / "modules/common/Config.qml").read_text()
DEFAULTS = json.loads((ROOT / "defaults/system-config.json").read_text())
PERSISTENT = (ROOT / "modules/common/Persistent.qml").read_text()


class BrightnessFallbackTest(unittest.TestCase):
    def test_non_ddc_screens_get_a_software_backend(self):
        self.assertIn("property bool isSoftware", BRIGHTNESS)
        self.assertIn("isSoftware = true", BRIGHTNESS)
        # A screen with neither DDC nor a sysfs backlight must not fall through
        # to the global brightnessctl write.
        self.assertRegex(
            BRIGHTNESS,
            r"isSoftware\s*=\s*!monitor\.isDdc\s*&&\s*!root\.backlightDevices\[screen\.name\]",
        )

    def test_software_dim_is_a_click_through_layer_surface(self):
        for needle in (
            "WlrLayershell.layer",
            "WlrLayershell.keyboardFocus",
            "mask: Region",
            "quickshell:brightness-dim",
            "exclusionMode: ExclusionMode.Ignore",
        ):
            with self.subTest(needle=needle):
                self.assertIn(needle, BRIGHTNESS)

    def test_each_monitor_owns_its_write_process(self):
        self.assertNotRegex(BRIGHTNESS, re.compile(r"^\s*Process\s*\{\s*id: setProc", re.M))
        self.assertIn("writeProc", BRIGHTNESS)
        self.assertIn("readonly property Process writeProc", BRIGHTNESS)

    def test_keyboard_step_can_target_all_monitors(self):
        self.assertIn("brightnessAllMonitors", BRIGHTNESS)
        self.assertIn("Config.options.interactions.brightnessAllMonitors", BRIGHTNESS)
        # The step must iterate every screen, not only the focused one.
        self.assertRegex(BRIGHTNESS, r"for \(const monitor of root\.monitors\)")

    def test_config_declares_the_all_monitor_option(self):
        self.assertIn("brightnessAllMonitors", CONFIG)
        self.assertIs(DEFAULTS["interactions"]["brightnessAllMonitors"], True)

    def test_software_brightness_survives_a_shell_reload(self):
        self.assertIn("property JsonObject brightness", PERSISTENT)
        self.assertIn("property list<var> software", PERSISTENT)
        self.assertIn("Persistent.states.brightness.software", BRIGHTNESS)


if __name__ == "__main__":
    unittest.main()
