import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WALLPAPERS = ROOT / "services/Wallpapers.qml"


class WallpaperApplyConfigTest(unittest.TestCase):
    def test_apply_publishes_the_choice_through_the_config_adapter(self):
        text = WALLPAPERS.read_text()
        self.assertIn("Config.options.background.wallpaperPath = path", text)
        self.assertIn("Config.options.background.thumbnailPath = out", text)
        self.assertIn("root.confirmedPath === root.videoStillSource", text)


if __name__ == "__main__":
    unittest.main()
