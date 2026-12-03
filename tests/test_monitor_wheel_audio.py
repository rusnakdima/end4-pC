"""Per-monitor mouse-wheel audio control.

Each monitor can be assigned one output device. The wheel zone then changes
that device's volume only; it does not move the system default. When only one
output exists, every monitor falls back to that output.
"""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
AUDIO = (ROOT / "services/Audio.qml").read_text()
PERSISTENT = (ROOT / "modules/common/Persistent.qml").read_text()
CORNERS = (ROOT / "modules/ii/screenCorners/ScreenCorners.qml").read_text()
SOUND = (ROOT / "modules/ii/settings/pages/SoundConfig.qml").read_text()
OSD = (ROOT / "modules/ii/onScreenDisplay/OnScreenDisplay.qml").read_text()
VOLUME_INDICATOR = (ROOT / "modules/ii/onScreenDisplay/indicators/VolumeIndicator.qml").read_text()
GLOBAL_STATES = (ROOT / "GlobalStates.qml").read_text()


class MonitorWheelAudioTest(unittest.TestCase):
    def test_audio_has_per_screen_wheel_helpers(self):
        for needle in (
            "function wheelDeviceNameForScreen",
            "function wheelDeviceAssignment",
            "function setWheelDevice",
            "function incrementVolumeForScreen",
            "function decrementVolumeForScreen",
            "signal wheelVolumeChanged",
        ):
            with self.subTest(needle=needle):
                self.assertIn(needle, AUDIO)

    def test_single_output_falls_back_to_every_monitor(self):
        # The fallback is explicit: with zero/one sink there is nothing to
        # assign, so any wheel zone uses the only available output.
        self.assertIn("AudioDevices.sinks.length <= 1", AUDIO)

    def test_assignment_is_persisted_per_screen(self):
        self.assertIn("property JsonObject audio", PERSISTENT)
        self.assertIn("property list<var> wheelDeviceByScreen", PERSISTENT)

    def test_corner_wheel_passes_its_own_screen_to_audio(self):
        self.assertIn("Audio.incrementVolumeForScreen(cornerPanelWindow.screen.name)", CORNERS)
        self.assertIn("Audio.decrementVolumeForScreen(cornerPanelWindow.screen.name)", CORNERS)

    def test_sound_page_assigns_a_device_per_monitor(self):
        self.assertIn("wheelDeviceOptions", SOUND)
        self.assertIn("Audio.setWheelDevice", SOUND)
        self.assertIn("Quickshell.screens", SOUND)

    def test_osd_shows_the_scrolled_monitor_and_device(self):
        self.assertIn("osdScreenName", GLOBAL_STATES)
        self.assertIn("osdVolumeOverride", GLOBAL_STATES)
        self.assertIn("GlobalStates.osdScreen", OSD)
        self.assertIn("onWheelVolumeChanged", OSD)
        self.assertIn("GlobalStates.osdVolumeOverride", VOLUME_INDICATOR)


if __name__ == "__main__":
    unittest.main()
