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

    def test_grid_appends_into_a_list_model_and_lazy_loads_posters(self):
        text = GRID.read_text()
        # The service owns the ListModel so later pages are rowsInserted, not
        # a model reset that rebuilds every cell and jumps the view to top.
        self.assertIn("model: MoeWalls.results", text)
        self.assertIn("MoeWalls.results.count", text)
        self.assertIn("MoeWalls.results.get(", text)
        # Posters decode at cell size and are only created for visible cells.
        self.assertIn("sourceSize.width", text)
        self.assertIn("cacheBuffer: 0", text)
        # The per-cell layer/mask was one FBO per visible poster. Only the
        # single viewport mask remains.
        self.assertEqual(text.count("layer.enabled: true"), 1)
        self.assertIn("ClippingRectangle {", text)

    def test_download_keeps_the_original_quality(self):
        text = GRID.read_text()
        self.assertNotIn("--prefetch", text)
        # The original is H.264; remux it instead of re-encoding.
        self.assertIn("ffprobe", text)
        self.assertIn("-c:v copy", text)
        self.assertIn("-crf 18", text)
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
