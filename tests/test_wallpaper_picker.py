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


class WallpaperPickerMoeWallsTest(unittest.TestCase):
    def test_moewalls_source_and_search_are_wired(self):
        text = CONTENT.read_text()
        self.assertIn('{ value: "moewalls"', text)
        self.assertIn('source: "moewalls"', text)
        self.assertIn("MoeWallsGrid {", text)
        self.assertIn("MoeWalls.query = text", text)
        self.assertIn("MoeWalls.fetch()", text)

    def test_arrows_keep_navigating_grid_while_search_field_is_focused(self):
        text = CONTENT.read_text()
        self.assertIn("id: moeSearchField", text)
        moe_field = text.split("id: moeSearchField")[1].split("ToolbarTextField")[0]
        self.assertNotIn("Qt.Key_Down", moe_field)
        self.assertIn("event.accepted = false", moe_field)


if __name__ == "__main__":
    unittest.main()
