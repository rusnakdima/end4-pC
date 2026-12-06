import importlib.util
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts/wallpapers/moewalls-search.py"


def load_parser():
    if not SCRIPT.exists():
        return None
    spec = importlib.util.spec_from_file_location("moewalls_search", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class MoeWallsSearchTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.parser = load_parser()

    def parser_call(self, name, *args):
        self.assertIsNotNone(self.parser, "scripts/wallpapers/moewalls-search.py is missing")
        return getattr(self.parser, name)(*args)

    def test_build_url_encodes_name_and_tag(self):
        build_url = lambda q, p: self.parser_call("build_url", q, p)
        self.assertEqual(build_url("cyberpunk city", 2), "https://moewalls.com/page/2/?s=cyberpunk%20city")
        self.assertEqual(build_url("#anime", 1), "https://moewalls.com/tag/anime/")

    def test_build_url_defaults_to_anime_category(self):
        self.assertEqual(self.parser_call("build_url", "", 1), "https://moewalls.com/category/anime/")

    def test_parse_cards_extracts_title_thumb_and_preview(self):
        html = ('<a href="https://moewalls.com/anime/sample-live-wallpaper/">'
                '<img src="https://moewalls.com/wp-content/uploads/2026/10/sample-thumb-364x205.jpg" '
                'srcset="https://moewalls.com/wp-content/uploads/2026/10/sample-thumb.jpg 1920w"></a>')
        cards = self.parser_call("parse_cards", html)
        self.assertEqual(len(cards), 1)
        self.assertEqual(cards[0]["title"], "sample")
        self.assertEqual(cards[0]["url"], "https://moewalls.com/anime/sample-live-wallpaper/")
        self.assertEqual(cards[0]["video"], "https://moewalls.com/wp-content/uploads/preview/2026/sample-preview.webm")

    def test_no_cards_produces_empty_results(self):
        self.assertEqual(self.parser_call("parse_cards", "<html><body>No wallpapers found</body></html>"), [])

    def test_preview_url_falls_back_to_detail(self):
        detail = ('<video><source src="/wp-content/uploads/preview/2026/other-preview.webm" '
                  'type="video/mp4" /></video>'
                  '<a href="https://www.pixiv.net/artworks/123">Source</a>')
        self.assertEqual(self.parser_call("parse_detail", detail), {
            "video": "https://moewalls.com/wp-content/uploads/preview/2026/other-preview.webm",
            "source": "https://www.pixiv.net/artworks/123",
        })


if __name__ == "__main__":
    unittest.main()
