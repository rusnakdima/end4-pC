import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GRID = ROOT / "modules/ii/wallpaperSelector/MoeWallsGrid.qml"
SERVICE = ROOT / "services/MoeWalls.qml"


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
        grid = GRID.read_text()
        service = SERVICE.read_text()
        self.assertNotIn("--prefetch", grid)
        self.assertNotIn("--prefetch", service)
        # The download lives in the service, not the grid: closing the picker
        # unloads the grid and would kill its Process mid-encode.
        self.assertNotIn("downloadProc", grid)
        self.assertIn("MoeWalls.startDownload(item, root.liveWallsDir)", grid)
        self.assertIn("MoeWalls.downloading", grid)
        # The original is H.264; remux it instead of re-encoding.
        self.assertIn("ffprobe", service)
        self.assertIn("-c:v copy", service)
        self.assertIn("-crf 18", service)
        self.assertIn("libx264", service)
        # The service applies the finished download itself, picker or not.
        self.assertIn("Wallpapers.select", service)
        self.assertIn("downloadFinished(path)", service)
        self.assertIn("notify-send", service)
        # A failed curl/ffmpeg must never emit a path to apply.
        self.assertIn("&&", service)
        self.assertIn("rm -f", service)
        self.assertIn("exitCode === 0", service)


if __name__ == "__main__":
    unittest.main()
