#!/usr/bin/env python3
"""OSD and brightness/gamma controls must show and move the real values.

Volume was read from the PipeWire PwNode (which lags pactl writes by seconds)
while the sliders read the pactl-backed Audio.value, so the OSD showed stale
numbers. Brightness had a coupled dim/gamma mapping that made the brightness
OSD disagree with the slider and blacked the screen below the split point.
"""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

VOLUME_INDICATOR = (ROOT / "modules/ii/onScreenDisplay/indicators/VolumeIndicator.qml").read_text()
BRIGHTNESS_INDICATOR = (ROOT / "modules/ii/onScreenDisplay/indicators/BrightnessIndicator.qml").read_text()
OSD = (ROOT / "modules/ii/onScreenDisplay/OnScreenDisplay.qml").read_text()
WAFFLE_VOLUME_OSD = (ROOT / "modules/waffle/onScreenDisplay/VolumeOSD.qml").read_text()
WAFFLE_OSD = (ROOT / "modules/waffle/onScreenDisplay/WaffleOSD.qml").read_text()
BRIGHTNESS = (ROOT / "services/Brightness.qml").read_text()


class OsdValuesTest(unittest.TestCase):
    def test_volume_osd_reads_the_same_pactl_level_as_the_sliders(self):
        self.assertIn("Audio.value", VOLUME_INDICATOR)
        self.assertIn("Audio.outputMuted", VOLUME_INDICATOR)
        self.assertNotIn("Audio.sink?.audio.volume", VOLUME_INDICATOR)
        self.assertNotIn("Audio.sink?.audio.muted", VOLUME_INDICATOR)

    def test_volume_osd_triggers_on_the_pactl_state(self):
        self.assertIn("onValueChanged", OSD)
        self.assertIn("onOutputMutedChanged", OSD)
        self.assertNotIn("Audio.sink?.audio ?? null", OSD)

    def test_waffle_volume_osd_reads_the_same_pactl_level(self):
        self.assertIn("Audio.value", WAFFLE_VOLUME_OSD)
        self.assertNotIn("Audio.sink?.audio.volume", WAFFLE_VOLUME_OSD)
        self.assertIn("onValueChanged", WAFFLE_OSD)
        self.assertIn("onOutputMutedChanged", WAFFLE_OSD)
        self.assertNotIn("Audio.sink?.audio ?? null", WAFFLE_OSD)

    def test_brightness_indicator_shows_the_slider_level(self):
        # The slider's displayBrightness is monitor.brightness for every
        # backend, so the OSD value must be the same field.
        self.assertIn("brightnessMonitor?.brightness", BRIGHTNESS_INDICATOR)

    def test_brightness_steps_never_touch_gamma(self):
        # Gamma is an independent control. Lowering brightness into the gamma
        # floor turned the screen fully black below ~50%.
        start = BRIGHTNESS.index("function increaseBrightness")
        end = BRIGHTNESS.index("function increaseKeyboardBrightness", start)
        block = BRIGHTNESS[start:end]
        self.assertNotIn("Hyprsunset", block)
        self.assertIn("monitor.brightness + root.valueScrollStepFraction", block)
        self.assertIn("monitor.brightness - root.valueScrollStepFraction", block)


if __name__ == "__main__":
    unittest.main()
