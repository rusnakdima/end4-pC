import re
import unittest
from pathlib import Path

SERVICE = Path(__file__).resolve().parents[1] / "services/Brightness.qml"


class BacklightDeviceWiringTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.text = SERVICE.read_text()

    def test_discovers_sysfs_backlight_devices(self):
        self.assertIn("backlight_devices.py", self.text)
        self.assertRegex(self.text, r"property var backlightDevices")

    def test_initialization_waits_for_discovery_and_ddc_detect(self):
        self.assertIn("maybeInitialize", self.text)
        self.assertIn("backlightDevicesReady", self.text)
        self.assertIn("ddcDetectDone", self.text)

    def test_init_and_write_select_device_per_screen(self):
        self.assertGreaterEqual(
            len(re.findall(r"root\.backlightDevices\[screen\.name\]", self.text)), 2)
        self.assertIn('["brightnessctl", "-d", device, "s", valuePercent, "--quiet"]',
                      self.text)
        self.assertIn("--class backlight", self.text)  # fallback when unmapped


if __name__ == "__main__":
    unittest.main()
