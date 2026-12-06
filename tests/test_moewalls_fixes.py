import importlib.util
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts/wallpapers/moewalls-search.py"
GRID = ROOT / "modules/ii/wallpaperSelector/MoeWallsGrid.qml"
SERVICE = ROOT / "services/MoeWalls.qml"
CONTENT = ROOT / "modules/ii/wallpaperSelector/WallpaperSelectorContent.qml"


def load_parser():
    spec = importlib.util.spec_from_file_location("moewalls_search_fix", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class MoeWallsFixTest(unittest.TestCase):
    def test_sized_thumb_without_srcset_still_yields_poster_and_preview(self):
        parser = load_parser()
        html = ('<a href="https://moewalls.com/anime/sized-live-wallpaper/">'
                '<img src="https://moewalls.com/wp-content/uploads/2026/10/sized-thumb-364x205.jpg">'
                '</a>')
        cards = parser.parse_cards(html)
        self.assertEqual(len(cards), 1)
        self.assertEqual(cards[0]["thumb"],
                         "https://moewalls.com/wp-content/uploads/2026/10/sized-thumb.jpg")
        self.assertEqual(cards[0]["video"],
                         "https://moewalls.com/wp-content/uploads/preview/2026/sized-preview.webm")

    def test_preview_probes_respect_the_request_throttle(self):
        text = SCRIPT.read_text()
        body = text.split("def preview_available(")[1].split("def main(")[0]
        self.assertIn("_last_fetch[0]", body)
        self.assertIn("time.sleep(delay)", body)
        self.assertIn("_last_fetch[0] = time.monotonic()", body)

    def test_appending_page_keeps_selection(self):
        text = GRID.read_text()
        handler = text.split("function onFetched()")[1].split("}")[0]
        self.assertIn("MoeWalls.page", handler)
        self.assertIn("return", handler)

    def test_download_bounds_curl_and_removes_partial_files(self):
        text = GRID.read_text()
        self.assertIn("--max-time", text)
        self.assertIn("rm -f", text)
        self.assertIn("exit $status", text)
        self.assertIn("exitCode === 0", text)

    def test_has_more_uses_new_results_not_accumulated_total(self):
        text = SERVICE.read_text()
        self.assertIn("_startCount", text)
        handler = text.split("onExited: exitCode")[1]
        self.assertIn("added", handler)

    def test_enter_does_not_issue_two_searches(self):
        text = CONTENT.read_text()
        field = text.split("id: moeSearchField")[1].split("IconToolbarButton")[0]
        keys = field.split("Keys.onPressed")[1]
        self.assertNotIn("MoeWalls.fetch()", keys)
        self.assertIn("onAccepted: {", field)


if __name__ == "__main__":
    unittest.main()
