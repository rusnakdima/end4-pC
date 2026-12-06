import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GRID = ROOT / "modules/ii/wallpaperSelector/MoeWallsGrid.qml"


class MoeWallsGridTest(unittest.TestCase):
    def test_grid_has_one_player_and_stops_on_leave_and_close(self):
        text = GRID.read_text()
        self.assertIn("WallpaperMedia {", text)
        self.assertIn("useProxy: false", text)
        self.assertIn("allowLive: true", text)
        self.assertIn("playing:", text)
        self.assertIn("onDestruction:", text)
        self.assertEqual(text.count("WallpaperMedia {"), 1)

    def test_download_transcodes_webm_before_apply(self):
        text = GRID.read_text()
        self.assertNotIn("--prefetch", text)
        self.assertIn("libx264", text)
        # The grid only emits the path; WallpaperSelectorContent owns the apply.
        self.assertIn("wallpaperSelected(path)", text)
        self.assertIn("notify-send", text)
        # A failed curl/ffmpeg must never emit a path to apply.
        self.assertIn("&&", text)
        self.assertIn("rm -f", text)
        self.assertIn("exitCode === 0", text)


if __name__ == "__main__":
    unittest.main()
