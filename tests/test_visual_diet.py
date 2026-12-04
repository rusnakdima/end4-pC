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

IN_SHELL_VIDEO_EXPR = (
    'if ((.background // {}) | has("inShellVideo")) '
    'then .background.inShellVideo else true end'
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

    def test_overview_previews_capture_once(self):
        # A live ScreencopyView per window kept the main QML thread near 100%
        # for as long as the launcher was open.
        text = OVERVIEW_WINDOW.read_text()
        self.assertIn("live: false", text)
        self.assertNotIn("live: true", text)

    def test_downsample_texture_follows_the_capture(self):
        # A static capture must not keep a live ShaderEffectSource.
        self.assertIn("live: view.live", SCREENCOPY_VIEW.read_text())


if __name__ == "__main__":
    unittest.main()
