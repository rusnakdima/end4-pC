"""No sound device may be driven above 150%.

The per-device sliders already used 150, but the service layer accepted any
percentage (and per-app sliders/PipeWire nodes could go higher). These tests
pin the same ceiling at every write path.
"""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
AUDIO = (ROOT / "services/Audio.qml").read_text()
AUDIO_DEVICES = (ROOT / "services/AudioDevices.qml").read_text()
DEVICE_ROW = (ROOT / "modules/common/widgets/DeviceRow.qml").read_text()
MIXER_ENTRY = (ROOT / "modules/ii/sidebarRight/volumeMixer/VolumeMixerEntry.qml").read_text()
SOUND_CONFIG = (ROOT / "modules/ii/settings/pages/SoundConfig.qml").read_text()


class VolumeCapTest(unittest.TestCase):
    def test_audio_exposes_one_cap(self):
        self.assertIn("readonly property real maxVolume: 1.5", AUDIO)
        self.assertIn("readonly property int maxVolumePercent: 150", AUDIO)
        self.assertIn("Math.min(root.maxVolume", AUDIO)

    def test_pactl_setters_clamp_to_150(self):
        self.assertIn("root.maxVolumePercent", AUDIO_DEVICES)
        self.assertIn("Math.min(root.maxVolumePercent", AUDIO_DEVICES)

    def test_device_slider_uses_the_shared_cap(self):
        self.assertIn("to: Audio.maxVolumePercent", DEVICE_ROW)

    def test_per_app_slider_uses_the_shared_cap(self):
        self.assertIn("to: Audio.maxVolume", MIXER_ENTRY)
        self.assertIn("Math.min(Audio.maxVolume", MIXER_ENTRY)

    def test_sound_safety_maximum_is_150(self):
        self.assertIn("to: 150", SOUND_CONFIG)


if __name__ == "__main__":
    unittest.main()
