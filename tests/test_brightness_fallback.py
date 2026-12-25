"""Brightness must work on every screen, not just DDC/backlight panels.

The external ARZOPA has no DDC/CI and no sysfs backlight. The old fallback
called `brightnessctl --class backlight`, which on a laptop writes the internal
panel while the external monitor stays unchanged. These tests pin the generic
fallback and the per-monitor write path that make any screen controllable.
"""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BRIGHTNESS = (ROOT / "services/Brightness.qml").read_text()
PERSISTENT = (ROOT / "modules/common/Persistent.qml").read_text()


class BrightnessFallbackTest(unittest.TestCase):
    def test_non_ddc_screens_get_a_software_backend(self):
        self.assertIn("property bool isSoftware", BRIGHTNESS)
        self.assertIn("isSoftware = true", BRIGHTNESS)
        # A screen with neither DDC nor a sysfs backlight must not fall
        # through to the global brightnessctl write; it enters software.
        self.assertIn("function enterSoftware(keepBrightness: bool)", BRIGHTNESS)
        self.assertIn("monitor.enterSoftware(false)", BRIGHTNESS)
        self.assertNotIn("brightnessctl --class backlight", BRIGHTNESS)

    def test_software_dim_is_a_click_through_layer_surface(self):
        for needle in (
            "WlrLayershell.layer",
            "WlrLayershell.keyboardFocus",
            "mask: Region",
            "end4:brightness-dim",
            "exclusionMode: ExclusionMode.Ignore",
        ):
            with self.subTest(needle=needle):
                self.assertIn(needle, BRIGHTNESS)

    def test_dim_layer_stays_out_of_the_quickshell_blur_namespace(self):
        # dots-hyprland enables blur + xray + ignore_alpha 0.79 on
        # "quickshell:.*". The full-screen dim layer's alpha passes 0.79 below
        # ~20% brightness, at which point blur+xray replaces every window
        # behind it with the blurred wallpaper (the screen content vanishes).
        self.assertNotIn('WlrLayershell.namespace: "quickshell:brightness-dim"', BRIGHTNESS)
        self.assertNotIn('namespace: "quickshell:brightness', BRIGHTNESS)

    def test_dim_layer_waits_for_the_backend_before_painting(self):
        # During a theme reload the monitor object exists before its DDC/sysfs
        # probe and saved software level are loaded. Painting then uses the
        # default brightness 0, which covers the whole screen in black.
        self.assertIn("dimWindow.monitor?.ready === true", BRIGHTNESS)
        self.assertIn("enabled: monitor.ready && monitor.animateChanges", BRIGHTNESS)

    def test_dim_layer_never_uses_a_non_finite_opacity(self):
        # A NaN alpha can be interpreted as fully opaque by Qt Quick, which
        # paints an almost-black fullscreen layer on the external monitor
        # after a config reload. The dim window must fall back to transparent.
        self.assertIn("Number.isFinite(monitor?.softwareDimOpacity", BRIGHTNESS)

    def test_each_monitor_owns_its_write_process(self):
        self.assertNotRegex(BRIGHTNESS, re.compile(r"^\s*Process\s*\{\s*id: setProc", re.M))
        self.assertIn("writeProc", BRIGHTNESS)
        self.assertIn("readonly property Process writeProc", BRIGHTNESS)

    def test_brightness_step_takes_an_explicit_screen(self):
        # A wheel zone knows its own screen; the step must not fan out to all
        # monitors or silently use the focused one for every zone.
        self.assertRegex(BRIGHTNESS, r"function increaseBrightness\(screen")
        self.assertRegex(BRIGHTNESS, r"function decreaseBrightness\(screen")
        self.assertIn("getMonitorForScreen(screen ?? WM.focusedScreen)", BRIGHTNESS)
        self.assertNotIn("brightnessAllMonitors", BRIGHTNESS)
        self.assertNotRegex(BRIGHTNESS, r"for \(const monitor of root\.monitors\)")

    def test_brightness_signal_carries_the_screen_name(self):
        self.assertIn("signal brightnessChanged(string screenName)", BRIGHTNESS)
        self.assertIn("brightnessChanged(screen.name)", BRIGHTNESS)

    def test_software_brightness_survives_a_shell_reload(self):
        self.assertIn("property JsonObject brightness", PERSISTENT)
        self.assertIn("property list<var> software", PERSISTENT)
        self.assertIn("Persistent.states.brightness.software", BRIGHTNESS)


if __name__ == "__main__":
    unittest.main()
