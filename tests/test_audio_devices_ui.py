"""The sound UI must expose every card/profile/port pactl knows about.

AudioDevices already parses cards, profiles and ports from pactl, but the
panel only rendered active sinks/sources. These tests pin the pavucontrol
parity work: a card configuration section, per-device port selection, and a
default-device selector that does not drop pactl devices without a PwNode.
"""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PANEL = (ROOT / "modules/common/widgets/AudioDevicesPanel.qml").read_text()
DEVICE_ROW = (ROOT / "modules/common/widgets/DeviceRow.qml").read_text()
VOLUME_DIALOG = (ROOT / "modules/ii/sidebarRight/volumeMixer/VolumeDialogContent.qml").read_text()
AUDIO_DEVICES = (ROOT / "services/AudioDevices.qml").read_text()


class AudioDevicesUiTest(unittest.TestCase):
    def test_panel_renders_cards_and_profiles(self):
        self.assertIn("AudioDevices.cards", PANEL)
        self.assertIn("AudioDevices.profileOptions", PANEL)
        self.assertIn("AudioDevices.setCardProfile", PANEL)
        self.assertIn("Sound cards", PANEL)

    def test_device_row_exposes_port_selection(self):
        self.assertIn("property bool showPorts", DEVICE_ROW)
        self.assertIn("AudioDevices.portOptions", DEVICE_ROW)
        self.assertIn("AudioDevices.setSinkPort", DEVICE_ROW)
        self.assertIn("AudioDevices.setSourcePort", DEVICE_ROW)

    def test_default_device_selector_uses_pactl_names(self):
        self.assertIn("AudioDevices.outputNames", VOLUME_DIALOG)
        self.assertIn("AudioDevices.inputNames", VOLUME_DIALOG)
        self.assertIn("AudioDevices.setDefaultSink", VOLUME_DIALOG)
        self.assertIn("AudioDevices.setDefaultSource", VOLUME_DIALOG)

    def test_card_change_detection_tracks_port_availability(self):
        self.assertIn("function profileOptions", AUDIO_DEVICES)
        self.assertIn("function portOptions", AUDIO_DEVICES)
        self.assertIn("(c.ports ?? []).map", AUDIO_DEVICES)


if __name__ == "__main__":
    unittest.main()
