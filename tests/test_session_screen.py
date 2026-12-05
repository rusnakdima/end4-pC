import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SESSION = ROOT / "modules/ii/sessionScreen/SessionScreen.qml"


class SessionScreenTest(unittest.TestCase):
    def test_session_screen_latches_the_opening_monitor(self):
        text = SESSION.read_text()
        self.assertIn("property var targetScreen: null", text)
        self.assertIn("root.targetScreen = root.currentScreen()", text)
        self.assertIn("screen: root.targetScreen", text)
        # Binding to the focused monitor moved the full-screen menu when the
        # pointer crossed monitors.
        self.assertNotIn("screen: root.focusedScreen", text)

    def test_session_content_is_above_the_click_catcher(self):
        text = SESSION.read_text()
        # The full-screen click-away MouseArea used to consume the lower
        # buttons and the restore pill on this translucent layer.
        self.assertNotIn("sessionMouseArea", text)
        self.assertIn("z: 1", text)
        self.assertIn("colBackground: Appearance.colors.colLayer2", text)
        self.assertIn("Esc to cancel", text)


if __name__ == "__main__":
    unittest.main()
