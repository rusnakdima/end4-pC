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
        # The sized copy is good enough for a picker cell; do not upgrade to
        # the 1920w original, which is what made poster loading heavy.
        self.assertEqual(cards[0]["thumb"],
                         "https://moewalls.com/wp-content/uploads/2026/10/sized-thumb-364x205.jpg")
        self.assertEqual(cards[0]["video"],
                         "https://moewalls.com/wp-content/uploads/preview/2026/sized-preview.webm")

    def test_srcset_prefers_728w_over_1920w(self):
        parser = load_parser()
        html = ('<a href="https://moewalls.com/anime/preferred-live-wallpaper/">'
                '<img src="https://moewalls.com/wp-content/uploads/2026/10/preferred-thumb-364x205.jpg" '
                'srcset="https://moewalls.com/wp-content/uploads/2026/10/preferred-thumb-364x205.jpg 364w, '
                'https://moewalls.com/wp-content/uploads/2026/10/preferred-thumb-728x410.jpg 728w, '
                'https://moewalls.com/wp-content/uploads/2026/10/preferred-thumb.jpg 1920w">'
                '</a>')
        cards = parser.parse_cards(html)
        self.assertEqual(len(cards), 1)
        self.assertEqual(cards[0]["thumb"],
                         "https://moewalls.com/wp-content/uploads/2026/10/preferred-thumb-728x410.jpg")
        self.assertEqual(cards[0]["video"],
                         "https://moewalls.com/wp-content/uploads/preview/2026/preferred-preview.webm")

    def test_listing_does_not_probe_every_preview_url(self):
        text = SCRIPT.read_text()
        self.assertNotIn("def preview_available(", text)
        main = text.split("def main(")[1]
        self.assertNotIn("preview_available", main)
        self.assertIn('argv[1] == "--detail"', main)
        self.assertIn("for card in parse_cards(html)", main)

    def test_page_change_resets_at_start(self):
        text = GRID.read_text()
        # Pagination replaces the list, so every page starts at row 0.
        start = text.split("function onLoadingChanged()")[1].split("function onFetchError")[0]
        self.assertIn("if (!MoeWalls.loading) return;", start)
        self.assertIn("root.currentIndex = 0", start)
        self.assertIn("positionViewAtBeginning", start)
        # Infinite scroll is gone; the toolbar owns page changes now.
        self.assertNotIn("maybeLoadMore", text)
        self.assertNotIn("hasMore", text)

    def test_download_bounds_curl_and_removes_partial_files(self):
        text = GRID.read_text()
        self.assertIn("--max-time", text)
        self.assertIn("rm -f", text)
        self.assertIn("exit $status", text)
        self.assertIn("exitCode === 0", text)

    def test_last_page_comes_from_the_parser_meta(self):
        text = SERVICE.read_text()
        self.assertIn("property int lastPage: 1", text)
        self.assertIn("item.meta", text)
        self.assertIn("root.lastPage = Math.max(1, Number(item.meta.lastPage) || 1)", text)
        self.assertIn("function goToPage(value)", text)
        self.assertIn("root.page >= root.lastPage", text)
        # The old infinite-scroll accumulator is gone.
        self.assertNotIn("_startCount", text)
        self.assertNotIn("hasMore", text)

    def test_enter_does_not_issue_two_searches(self):
        text = CONTENT.read_text()
        field = text.split("id: moeSearchField")[1].split("IconToolbarButton")[0]
        keys = field.split("Keys.onPressed")[1]
        self.assertNotIn("MoeWalls.fetch()", keys)
        self.assertIn("onAccepted: {", field)


if __name__ == "__main__":
    unittest.main()
