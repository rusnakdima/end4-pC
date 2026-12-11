import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts/profile/apply-avatar-bg.sh"
HANDLERS = (ROOT / "shell.qml",)
SETTINGS_PAGES = (
    ROOT / "modules/ii/settings/pages/Profile.qml",
    ROOT / "modules/ii/settings/DashboardHomePage.qml",
)
DIRECTORIES = ROOT / "modules/common/Directories.qml"


class AvatarBackgroundApplyTest(unittest.TestCase):
    def test_bg_script_runs_apply_steps_detached_and_niced(self):
        text = SCRIPT.read_text()
        self.assertIn("setsid", text)
        self.assertIn("nice", text)
        self.assertIn("apply-avatar-user.sh", text)
        self.assertIn("end4pc-apply-avatar", text)
        self.assertIn(">>", text)

    def test_avatar_handlers_use_the_detached_background_script(self):
        for path in HANDLERS:
            with self.subTest(handler=str(path)):
                text = path.read_text()
                self.assertIn("apply-avatar-bg.sh", text)
                self.assertIn("Quickshell.execDetached", text)

    def test_settings_pages_do_not_apply_avatar(self):
        for path in SETTINGS_PAGES:
            with self.subTest(handler=str(path)):
                text = path.read_text()
                self.assertNotIn("apply-avatar-bg.sh", text)

    def test_directories_face_paths_have_slash(self):
        text = DIRECTORIES.read_text()
        self.assertIn("${Directories.home}/.face", text)
        self.assertNotIn("${Directories.home}.face", text)
        self.assertIn("${Directories.home}/.face.icon", text)
        self.assertNotIn("${Directories.home}.face.icon", text)


if __name__ == "__main__":
    unittest.main()
