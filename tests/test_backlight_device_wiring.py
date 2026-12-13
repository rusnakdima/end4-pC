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
            len(re.findall(r"root\.backlightDevices\[(monitor\.)?screen\.name\]", self.text)), 2)
        # The per-screen write uses the mapped device and a per-monitor
        # Process; the old global `--class backlight` fallback wrote the
        # internal panel when an external screen was focused. Writes are
        # raw values through the packaged binary (the /usr/local/bin
        # wrapper would force -d amdgpu_bl1 onto every call).
        self.assertIn('["/usr/bin/brightnessctl", "-d", monitor.backlightDevice, "s", String(rawValue), "--quiet"]',
                      self.text)
        self.assertIn("readonly property Process writeProc", self.text)
        self.assertIn("property bool isSoftware", self.text)
        self.assertNotIn("brightnessctl --class backlight", self.text)


if __name__ == "__main__":
    unittest.main()
