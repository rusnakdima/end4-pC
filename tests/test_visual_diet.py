import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CONFIG = ROOT / "modules/common/Config.qml"
SYSTEM_CONFIG = ROOT / "defaults/system-config.json"
SWITCHWALL = ROOT / "scripts/colors/switchwall.sh"
OVERVIEW_WINDOW = ROOT / "modules/ii/overview/OverviewWindow.qml"
SCREENCOPY_VIEW = ROOT / "modules/common/widgets/SmoothScreencopyView.qml"
BACKGROUND = ROOT / "modules/ii/background/Background.qml"
LIVE_WALLPAPER = ROOT / "services/LiveWallpaper.qml"

IN_SHELL_VIDEO_EXPR = (
    'if ((.background // {}) | has("inShellVideo")) '
    'then .background.inShellVideo else false end'
)


class VisualDietTest(unittest.TestCase):
    def test_config_default_uses_external_player(self):
        self.assertIn("property bool inShellVideo: false", CONFIG.read_text())

    def test_system_config_default_uses_external_player(self):
        data = json.loads(SYSTEM_CONFIG.read_text())
        self.assertIs(data["background"]["inShellVideo"], False)

    def test_switchwall_reads_an_explicit_false(self):
        # jq's `false // true` yields true. The old expression therefore
        # ignored an explicit false and kept starting only the in-shell path.
        script = SWITCHWALL.read_text()
        self.assertNotIn("inShellVideo // true", script)
        self.assertIn('IN_SHELL_VIDEO="false"', script)
        self.assertEqual(script.count(IN_SHELL_VIDEO_EXPR), 2)

        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as handle:
            json.dump({"background": {"inShellVideo": False}}, handle)
            path = handle.name
        try:
            value = subprocess.check_output(
                ["jq", "-r", IN_SHELL_VIDEO_EXPR, path], text=True
            ).strip()
        finally:
            os.unlink(path)
        self.assertEqual(value, "false")

    def test_switchwall_missing_key_defaults_to_external(self):
        # A fresh overlay has no inShellVideo key; the project default is
        # external, so switchwall must not fall back to the in-shell player.
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as handle:
            json.dump({"background": {}}, handle)
            path = handle.name
        try:
            value = subprocess.check_output(
                ["jq", "-r", IN_SHELL_VIDEO_EXPR, path], text=True
            ).strip()
        finally:
            os.unlink(path)
        self.assertEqual(value, "false")

    def test_live_wallpaper_defaults_to_external(self):
        text = LIVE_WALLPAPER.read_text()
        self.assertIn("inShellVideo ?? false", text)

    def test_overview_previews_capture_once(self):
        # A live ScreencopyView per window kept the main QML thread near 100%
        # for as long as the launcher was open.
        text = OVERVIEW_WINDOW.read_text()
        self.assertIn("live: false", text)
        self.assertNotIn("live: true", text)

    def test_downsample_texture_follows_the_capture(self):
        # A static capture must not keep a live ShaderEffectSource.
        self.assertIn("live: view.live", SCREENCOPY_VIEW.read_text())

    def test_external_video_unmaps_the_shell_background(self):
        # A transparent full-screen Bottom layer above mpvpaper repaints the
        # whole shell at video rate; it must be unmapped while the player runs.
        text = BACKGROUND.read_text()
        self.assertIn("externalVideoActive", text)
        self.assertIn("visible: !bgRoot.externalVideoActive", text)

    def test_launcher_pauses_the_player(self):
        text = LIVE_WALLPAPER.read_text()
        self.assertIn("property bool uiPaused", text)
        self.assertIn("manualPausedBeforeUi", text)
        self.assertIn("root.uiPaused = true", text)


if __name__ == "__main__":
    unittest.main()
