import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PAGE = ROOT / "modules/ii/settings/DashboardWallpapersPage.qml"


class DashboardWallpaperSelectionTest(unittest.TestCase):
    def test_page_selects_the_current_desktop_wallpaper(self):
        text = PAGE.read_text()
        self.assertIn("function syncSelectionToDesktop()", text)
        self.assertIn("root.paths.indexOf(root.desktopPath)", text)
        self.assertIn("Wallpapers.setDirectory(FileUtils.parentDirectory(root.desktopPath))", text)
        self.assertIn("root.syncSelectionToDesktop()", text)


if __name__ == "__main__":
    unittest.main()
