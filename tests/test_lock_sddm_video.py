#!/usr/bin/env python3
"""Static contract for playable video backgrounds on lock screen and SDDM."""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BACKGROUND = ROOT / "modules/ii/background/Background.qml"
LIVE_WALLPAPER = ROOT / "services/LiveWallpaper.qml"
WAFFLE_LOCK = ROOT / "modules/waffle/lock/WaffleLock.qml"
SDDM_MAIN = ROOT / "sddm/ii-sddm-theme/Main.qml"
SDDM_CONFS = [
    ROOT / "sddm/ii-sddm-theme/Themes/ii-sddm.conf",
    ROOT / "sddm/ii-sddm-theme/Matugen/ii-sddm.conf",
    ROOT / "sddm/ii-sddm-theme/iiMatugen/ii-sddm.conf",
    ROOT / "sddm/ii-sddm-theme/noMatugen/ii-sddm.conf",
]
SDDM_APPLIES = [
    ROOT / "sddm/ii-sddm-theme/iiMatugen/sddm-theme-apply.sh",
    ROOT / "sddm/ii-sddm-theme/Matugen/sddm-theme-apply.sh",
    ROOT / "sddm/ii-sddm-theme/noMatugen/sddm-theme-apply.sh",
]
SDDM_SETTINGS = [
    ROOT / "sddm/ii-sddm-theme/Components/Settings.qml",
    ROOT / "sddm/ii-sddm-theme/iiMatugen/Settings.qml",
    ROOT / "sddm/ii-sddm-theme/Matugen/Settings.qml",
    ROOT / "sddm/ii-sddm-theme/noMatugen/Settings.qml",
]
INSTALL = ROOT / "install.sh"


class LockScreenVideoTests(unittest.TestCase):
    def test_background_plays_the_lock_video_in_shell(self):
        text = BACKGROUND.read_text()
        self.assertIn("videoSurfaceVisible", text)
        self.assertIn("(Config.options.background.inShellVideo && bgRoot.videoRevealed)", text)
        self.assertIn("|| GlobalStates.screenLocked)", text)
        self.assertIn("source: bgRoot.videoSurfaceVisible ? bgRoot.effectiveWallpaperPath : \"\"", text)
        self.assertIn("playing: GlobalStates.screenLocked ? bgRoot.lockVideoPlaying : !LiveWallpaper.paused", text)
        # Lock blur must not paint a still over the playing video.
        self.assertIn("&& !bgRoot.wallpaperIsVideo", text)

    def test_external_player_pauses_while_lock_plays_in_shell(self):
        text = LIVE_WALLPAPER.read_text()
        self.assertIn("property bool lockPaused: false", text)
        self.assertIn("|| root.lockPaused", text)
        self.assertIn("function syncLockPaused()", text)
        self.assertIn("GlobalStates.screenLocked && !root.inShell", text)
        self.assertIn("onScreenLockedChanged() { root.syncLockPaused() }", text)
        # A poll while the lock policy paused mpvpaper must not turn that into
        # a sticky manual pause.
        self.assertIn("root.lockPaused)", text)

    def test_wallpaper_media_starts_proxy_when_wants_video_flips(self):
        text = (ROOT / "modules/common/widgets/WallpaperMedia.qml").read_text()
        self.assertIn("onWantsVideoChanged: media.updateProxy()", text)

    def test_waffle_lock_uses_video_media_and_lock_wallpaper(self):
        text = WAFFLE_LOCK.read_text()
        self.assertIn("lockWallpaperPath", text)
        self.assertIn("Config.options.background.lockWall", text)
        self.assertIn("WallpaperMedia", text)
        self.assertIn("Images.isVideoPath", text)
        self.assertIn("syncGroup:", text)


class SddmVideoTests(unittest.TestCase):
    def test_greeter_keeps_video_backgrounds_opt_in(self):
        text = SDDM_MAIN.read_text()
        self.assertIn('config.PlayVideoBackground?.toString() || "false"', text)
        self.assertIn("player.source = Qt.resolvedUrl(background)", text)
        self.assertIn("player.play()", text)

    def test_every_theme_config_keeps_video_playback_off_by_default(self):
        for path in SDDM_CONFS:
            text = path.read_text()
            self.assertIn('PlayVideoBackground="false"', text, path)

    def test_wallpaper_sync_builds_a_lightweight_playable_clip(self):
        text = INSTALL.read_text()
        self.assertIn("scale=1280:720", text)
        self.assertIn("-c:v libx264", text)
        self.assertNotIn('PlayVideoBackground=\\"true\\"', text)
        self.assertNotIn("generating an animated WebP for SDDM", text)
        # Both image and video selections update the placeholder and background.
        self.assertIn('BackgroundPlaceholder=\\"$placeholder_conf\\"', text)

    def test_theme_apply_scripts_build_a_lightweight_playable_clip(self):
        for path in SDDM_APPLIES:
            text = path.read_text()
            self.assertIn("scale=1280:720", text, path)
            self.assertIn("-c:v libx264", text, path)
            self.assertNotIn('PlayVideoBackground=\\"true\\"', text, path)
            self.assertIn("BackgroundPlaceholder", text, path)
            self.assertNotIn("/tmp/sddm_placeholder_$$.png", text, path)

    def test_theme_settings_templates_match_live_theme_parameters(self):
        for path in SDDM_SETTINGS:
            text = path.read_text()
            self.assertIn('property string time_format: "hh:mm:ss"', text, path)
            self.assertIn('property string background_widgets_clock_styleLocked: "cookie"', text, path)
            self.assertIn('property string background_widgets_clock_cookie_secondHandStyle: "dot"', text, path)
            self.assertIn("background_widgets_clock_digital_adaptiveAlignment: true", text, path)
            self.assertIn('background_widgets_clock_digital_font_family: "Google Sans Flex"', text, path)
            self.assertIn("background_widgets_clock_quote_enable: false", text, path)
            self.assertIn("background_widgets_clock_digital_font_roundness: 0", text, path)

    def test_merger_quiets_multimedia_logging_in_the_greeter(self):
        merger = (ROOT / "scripts/sddm/merge-sddm-conf.py").read_text()
        self.assertIn("QT_LOGGING_RULES=qt.multimedia*=false", merger)


if __name__ == "__main__":
    unittest.main()
