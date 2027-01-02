import contextlib
import importlib.util
import io
import json
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts/wallpapers/motionbgs-search.py"


def load_parser():
    spec = importlib.util.spec_from_file_location("motionbgs_search", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class MotionBGsSearchTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.parser = load_parser()

    def test_build_url_handles_home_tag_and_search(self):
        build_url = self.parser.build_url
        self.assertEqual(build_url("", 1), "https://motionbgs.com/")
        self.assertEqual(build_url("", 2), "https://motionbgs.com/2/")
        self.assertEqual(build_url("", 1, "4k"), "https://motionbgs.com/4k/")
        self.assertEqual(build_url("", 2, "4k"), "https://motionbgs.com/4k/2/")
        self.assertEqual(build_url("", 1, "tag:games"), "https://motionbgs.com/tag:games/")
        self.assertEqual(build_url("", 3, "tag:games"), "https://motionbgs.com/tag:games/3/")
        self.assertEqual(build_url("#anime", 1), "https://motionbgs.com/tag:anime/")
        self.assertEqual(build_url("#Anime", 3), "https://motionbgs.com/tag:anime/3/")
        self.assertEqual(build_url("cyberpunk city", 1), "https://motionbgs.com/search?q=cyberpunk+city")
        self.assertEqual(build_url("cyberpunk city", 2), "https://motionbgs.com/search?q=cyberpunk+city&page=2")

    def test_parse_cards_extracts_title_thumb_quality_and_preview(self):
        html = (
            '<div class=tmb>'
            '<a title="Choso Blood Awakening live wallpaper" href=/choso-blood-awakening>'
            '<figure><picture>'
            '<source media="(-webkit-min-device-pixel-ratio: 1.5)" '
            'srcset=/i/c/546x308/media/10585/choso-blood-awakening.3840x2160.jpg.webp type=image/webp>'
            '<source media="(-webkit-min-device-pixel-ratio: 1.5)" '
            'srcset=/i/c/546x308/media/10585/choso-blood-awakening.3840x2160.jpg type=image/jpeg>'
            '<source srcset=/i/c/364x205/media/10585/choso-blood-awakening.3840x2160.jpg type=image/jpeg>'
            '<img src=/i/c/364x205/media/10585/choso-blood-awakening.3840x2160.jpg>'
            '</picture></figure>'
            '<span class=ttl>Choso Blood Awakening</span>'
            '<span class=frm> 4K </span>'
            '</a></div>'
        )
        cards = self.parser.parse_cards(html)
        self.assertEqual(len(cards), 1)
        self.assertEqual(cards[0], {
            "id": "10585",
            "thumb": "https://motionbgs.com/i/c/546x308/media/10585/choso-blood-awakening.3840x2160.jpg",
            "video": "https://motionbgs.com/media/10585/choso-blood-awakening.960x540.mp4",
            "title": "Choso Blood Awakening",
            "quality": "4K",
            "url": "https://motionbgs.com/choso-blood-awakening",
            "source": "",
        })

    def test_parse_has_more_detects_next_and_view_more_links(self):
        self.assertTrue(self.parser.parse_has_more('<a class=link--arrowed href=/2/>View More</a>', 1))
        self.assertTrue(self.parser.parse_has_more('<section class=pag><a href=/2/>Next</a></section>', 1))
        self.assertFalse(self.parser.parse_has_more('<section class=pag><a href=/1/>Previous</a></section>', 2))
        self.assertFalse(self.parser.parse_has_more('<html><body>No pager</body></html>', 1))

    def test_parse_detail_sorts_downloads_max_to_min(self):
        detail = (
            '<video><source src=/media/10585/choso.960x540.mp4 type=video/mp4></video>'
            '<div class=download>'
            '<div><a href=/dl/hd/10585><div><span class=font-bold>HD</span> Wallpaper (42.8Mb)</div>'
            '<div class=text-xs>1920x1080 mp4 file</div></a></div>'
            '<div><a href=/dl/2k/10585><div><span class=font-bold>2K</span> Wallpaper (60Mb)</div>'
            '<div class=text-xs>2560x1440 mp4 file</div></a></div>'
            '<div><a href=/dl/4k/10585><div><span class=font-bold>4K</span> Wallpaper (85.7Mb)</div>'
            '<div class=text-xs>3840x2160 mp4 file</div></a></div>'
            '</div></div><h3'
        )
        parsed = self.parser.parse_detail(detail)
        self.assertEqual(parsed["video"], "https://motionbgs.com/media/10585/choso.960x540.mp4")
        self.assertEqual(
            [item["url"] for item in parsed["downloads"]],
            [
                "https://motionbgs.com/dl/4k/10585",
                "https://motionbgs.com/dl/2k/10585",
                "https://motionbgs.com/dl/hd/10585",
            ],
        )

    def test_main_emits_meta_before_cards(self):
        html = (
            '<div class=tmb><a href=/sample-clip>'
            '<img src=/i/c/364x205/media/42/sample-clip.jpg>'
            '<span class=ttl>Sample Clip</span><span class=frm>HD</span></a></div>'
            '<section class=pag><a href=/2/>Next</a></section>'
        )
        out = io.StringIO()
        with patch.object(self.parser, "fetch_text", return_value=html):
            with contextlib.redirect_stdout(out):
                code = self.parser.main(["motionbgs-search.py", "", "1"])
        self.assertEqual(code, 0)
        lines = [json.loads(line) for line in out.getvalue().splitlines() if line.strip()]
        self.assertEqual(lines[0], {"meta": {"page": 1, "hasMore": True}})
        self.assertEqual(lines[1]["id"], "42")


if __name__ == "__main__":
    unittest.main()
