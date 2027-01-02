import re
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
        # The source dropdown is the single entry point; the duplicate
        # MoeWalls pill/tab in quickDirs is gone.
        self.assertIn('{ value: "moewalls"', text)
        self.assertNotIn('name: "MoeWalls', text)
        self.assertIn("MoeWallsGrid {", text)
        self.assertIn("configuredLiveWallsDir: root.liveWallsPath", text)
        self.assertIn("MoeWalls.query = text", text)
        self.assertIn("MoeWalls.fetch()", text)
        # Wallhaven-style pagination in the MoeWalls toolbar.
        self.assertIn("id: moePageField", text)
        self.assertIn("id: moeCategoryCombo", text)
        self.assertIn("MoeWalls.lastPage", text)
        self.assertIn("MoeWalls.goToPage(p)", text)

    def test_arrows_keep_navigating_grid_while_search_field_is_focused(self):
        text = CONTENT.read_text()
        self.assertIn("id: moeSearchField", text)
        moe_field = text.split("id: moeSearchField")[1].split("ToolbarTextField")[0]
        self.assertNotIn("Qt.Key_Down", moe_field)
        self.assertIn("event.accepted = false", moe_field)

    def test_motionbgs_source_and_search_are_wired(self):
        text = CONTENT.read_text()
        self.assertIn('{ value: "motionbgs"', text)
        self.assertIn("MotionBGsGrid {", text)
        self.assertIn("MotionBGs.query = text", text)
        self.assertIn("MotionBGs.fetch()", text)
        self.assertIn("MotionBGs.hasMore", text)
        self.assertIn("MotionBGs.nextPage()", text)


class WallpaperPickerLocalVideoPlaybackTest(unittest.TestCase):
    """The local Live walls grid plays clips on hover and arrow navigation."""

    def test_grid_has_hover_and_keyboard_playback_state(self):
        text = (ROOT / "modules/ii/wallpaperSelector/LocalWallpaperGrid.qml").read_text()
        self.assertIn("property bool hoverPlaying", text)
        self.assertIn("property bool keyboardPlaying", text)
        self.assertIn("function stopCellPlayback()", text)
        self.assertIn("root.keyboardPlaying = true", text)
        self.assertIn("root.hoverPlaying = true", text)
        self.assertIn("root.forceActiveFocus()", text)
        self.assertIn("playSelected: delegateCell.index === grid.currentIndex", text)
        self.assertIn("GlobalStates.wallpaperSelectorOpen", text)

    def test_only_one_cell_owns_a_player_and_it_does_not_touch_the_desktop(self):
        text = (ROOT / "modules/ii/wallpaperSelector/WallpaperDirectoryItem.qml").read_text()
        self.assertEqual(text.count("WallpaperMedia {"), 1)
        self.assertIn("property bool playSelected", text)
        self.assertIn("property bool playSettled", text)
        self.assertIn("active: root.playSettled && root.isVideoSource", text)
        # 4K60 originals freeze the compositor; play the cached proxy instead.
        self.assertIn("useProxy: true", text)
        self.assertIn("showStill: false", text)
        self.assertIn("allowLive: true", text)

    def test_picker_playback_does_not_set_preview_path(self):
        # Hovering or arrow-navigating a clip must not set previewPath: the
        # desktop keeps whatever player it already owns. The only desktop
        # previews remain the image arrow-preview timer and the click path.
        text = (ROOT / "modules/ii/wallpaperSelector/LocalWallpaperGrid.qml").read_text()
        # No assignment to previewPath (the click handler only compares it).
        self.assertIsNone(re.search(r"previewPath\s*=(?!=)", text))
        self.assertIn("Wallpapers.startPreview(root.pendingDesktopPreview)", text)


if __name__ == "__main__":
    unittest.main()
