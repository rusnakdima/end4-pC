import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MEDIA = ROOT / "modules/common/widgets/WallpaperMedia.qml"
BANNER = ROOT / "modules/ii/sidebarRight/SidebarRightContent.qml"
BACKGROUND = ROOT / "modules/ii/settings/pages/BackgroundConfig.qml"
QUICK = ROOT / "modules/ii/settings/pages/QuickConfig.qml"
CARD = ROOT / "modules/ii/settings/DashboardWallpaperPreviewCard.qml"
SCRIPT = ROOT / "scripts/wallpapers/__video_wallpaper.sh"
SWITCHWALL = ROOT / "scripts/colors/switchwall.sh"


class LiveWallpaperPreviewTest(unittest.TestCase):
    def test_media_has_a_preview_proxy_mode(self):
        text = MEDIA.read_text()
        self.assertIn("property bool usePreviewProxy", text)
        self.assertIn('"--preview"', text)

    def test_media_finishes_and_retries_preview_builds(self):
        text = MEDIA.read_text()
        self.assertIn("property int proxyRetryCount", text)
        self.assertIn("proxyRetryTimer.restart()", text)
        self.assertIn("if (!media.usePreviewProxy) proxyProc.running = false", text)

    def test_script_builds_a_small_proxy(self):
        text = SCRIPT.read_text()
        self.assertIn("PREVIEW_W=960", text)
        self.assertIn("--preview)", text)



    def test_previews_do_not_spawn_extra_video_decoders(self):
        # One mpvpaper instance owns the video. Separate QML Video decoders in
        # the banner/Settings desynchronise and add heavy decode load.
        for path in (BANNER, BACKGROUND, QUICK, CARD):
            self.assertIn("allowLive: false", path.read_text())
        self.assertNotIn("usePreviewProxy: true", BANNER.read_text())

    def test_panel_previews_are_static_only(self):
        # Banner and Settings show the still generated from the video. They
        # must not keep a playback clock binding that can start a second
        # decoder when the wallpaper changes.
        for path in (BANNER, BACKGROUND, QUICK, CARD):
            text = path.read_text()
            self.assertIn("allowLive: false", text)
            self.assertNotIn("syncGroup: WallpaperVideo", text)
            self.assertNotIn("syncGroup: card.syncGroup", text)
            self.assertNotIn("playing: !LiveWallpaper.paused", text)

    def test_apply_does_not_encode_a_preview_proxy(self):
        self.assertNotIn('--preview "$imgpath"', SWITCHWALL.read_text())


if __name__ == "__main__":
    unittest.main()
