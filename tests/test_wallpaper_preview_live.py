import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MEDIA = ROOT / "modules/common/widgets/WallpaperMedia.qml"
BANNER = ROOT / "modules/ii/sidebarRight/SidebarRightContent.qml"
BACKGROUND = ROOT / "modules/ii/settings/pages/BackgroundConfig.qml"
QUICK = ROOT / "modules/ii/settings/pages/QuickConfig.qml"
CARD = ROOT / "modules/ii/settings/DashboardWallpaperPreviewCard.qml"
SCRIPT = ROOT / "scripts/wallpapers/__video_wallpaper.sh"


class LiveWallpaperPreviewTest(unittest.TestCase):
    def test_media_has_a_preview_proxy_mode(self):
        text = MEDIA.read_text()
        self.assertIn("property bool usePreviewProxy", text)
        self.assertIn('"--preview"', text)

    def test_script_builds_a_small_proxy(self):
        text = SCRIPT.read_text()
        self.assertIn("PREVIEW_W=960", text)
        self.assertIn("--preview)", text)

    def test_banner_and_settings_use_the_live_preview(self):
        for path in (BANNER, BACKGROUND, QUICK):
            text = path.read_text()
            self.assertIn("allowLive: true", text)
            self.assertIn("usePreviewProxy: true", text)
        self.assertIn("WallpaperMedia", CARD.read_text())


if __name__ == "__main__":
    unittest.main()
