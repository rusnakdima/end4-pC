import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CONTENT = ROOT / "modules/ii/wallpaperSelector/WallpaperSelectorContent.qml"


class WallpaperPickerStartFolderTest(unittest.TestCase):
    def test_picker_selects_folder_by_current_wallpaper_type(self):
        text = CONTENT.read_text()
        self.assertIn("function openForCurrentWallpaper()", text)
        self.assertIn("Images.isVideoPath(current)", text)
        self.assertIn("Wallpapers.setDirectory(liveDir)", text)
        self.assertIn("FileUtils.parentDirectory(current)", text)
        self.assertIn("root.openForCurrentWallpaper()", text)


if __name__ == "__main__":
    unittest.main()
