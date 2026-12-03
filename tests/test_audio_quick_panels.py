"""Audio quick panels follow the WiFi/Bluetooth settings deep-link pattern.

The right-sidebar audio dialogs must send Details to the theme's Sound page,
and every volume slider must expose the same 150% range as the device panel.
"""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VOLUME_DIALOG = (ROOT / "modules/ii/sidebarRight/volumeMixer/VolumeDialog.qml").read_text()
QUICK_SLIDERS = (ROOT / "modules/ii/sidebarRight/QuickSliders.qml").read_text()
WAFFLE_SLIDERS = (ROOT / "modules/waffle/actionCenter/mainPage/MainPageBodySliders.qml").read_text()
VOLUME_INDICATOR = (ROOT / "modules/ii/onScreenDisplay/indicators/VolumeIndicator.qml").read_text()


class AudioQuickPanelDetailsTest(unittest.TestCase):
    def test_details_opens_sound_settings_and_closes_sidebar(self):
        self.assertIn('GlobalStates.openSettingsAt("sound"', VOLUME_DIALOG)
        self.assertIn("GlobalStates.sidebarRightOpen = false", VOLUME_DIALOG)
        # The old built-in device panel toggle is gone; Details is now a deep
        # link, matching the WiFi and Bluetooth dialogs.
        self.assertNotIn("showingDevices", VOLUME_DIALOG)

    def test_sidebar_volume_sliders_use_the_150_percent_range(self):
        self.assertGreaterEqual(QUICK_SLIDERS.count("to: Audio.maxVolume"), 2)
        self.assertIn("value: Audio.value", QUICK_SLIDERS)
        self.assertIn("value: Audio.inputValue", QUICK_SLIDERS)

    def test_waffle_and_osd_volume_sliders_use_the_same_range(self):
        self.assertIn("to: Audio.maxVolume", WAFFLE_SLIDERS)
        self.assertIn("to: Audio.maxVolume", VOLUME_INDICATOR)


if __name__ == "__main__":
    unittest.main()
