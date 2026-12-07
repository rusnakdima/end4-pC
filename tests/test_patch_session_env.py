import importlib.util
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "hyprland" / "patch-session-env.py"
spec = importlib.util.spec_from_file_location("patch_session_env", SCRIPT)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
patch = module.patch

OLD = (
    'hl.exec_cmd("sleep 1 && dbus-update-activation-environment --systemd '
    'WAYLAND_DISPLAY XDG_CURRENT_DESKTOP") -- Some fix idk\n'
)
NEW = (
    'hl.exec_cmd("sleep 1 && $HOME/.config/quickshell/end4-pC/scripts/'
    'hyprland/sync-session-env.sh") -- Some fix idk\n'
)
START = "-- >>> end4-pC session environment (managed)"
END = "-- <<< end4-pC session environment"
SYNC = "$HOME/.config/quickshell/end4-pC/scripts/hyprland/sync-session-env.sh"


class PatchSessionEnvTests(unittest.TestCase):
    def test_partial_systemd_export_is_replaced(self):
        self.assertEqual(patch(OLD), (NEW, 1))

    def test_argument_order_does_not_matter(self):
        old = (
            '    hl.exec_cmd("sleep 1 && dbus-update-activation-environment '
            '--systemd XDG_CURRENT_DESKTOP WAYLAND_DISPLAY")\n'
        )
        patched, count = patch(old)
        self.assertEqual(count, 1)
        self.assertIn(SYNC, patched)
        self.assertNotIn("dbus-update-activation-environment", patched)

    def test_all_environment_line_is_not_rewritten(self):
        all_line = '    hl.exec_cmd("dbus-update-activation-environment --all")\n'
        patched, count = patch(all_line + OLD)
        self.assertEqual(count, 1)
        self.assertIn(all_line, patched)
        self.assertEqual(patched.count(SYNC), 1)

    def test_already_patched_is_unchanged(self):
        self.assertEqual(patch(NEW), (NEW, 0))

    def test_missing_line_appends_managed_block(self):
        patched, count = patch('hl.env("X", "1")\n')
        self.assertEqual(count, 1)
        self.assertIn(START, patched)
        self.assertIn(END, patched)
        self.assertIn('hl.on("hyprland.start"', patched)
        self.assertIn(SYNC, patched)
        self.assertTrue(patched.startswith('hl.env("X", "1")\n'))

    def test_appended_block_is_idempotent(self):
        patched, count = patch('hl.env("X", "1")\n')
        self.assertEqual(count, 1)
        self.assertEqual(patch(patched), (patched, 0))

    def test_crlf_endings_are_preserved(self):
        patched, count = patch(OLD.replace("\n", "\r\n"))
        self.assertEqual(count, 1)
        self.assertNotIn("\n", patched.replace("\r\n", ""))

    def test_non_exec_dbus_line_is_not_rewritten_but_block_is_added(self):
        text = '-- dbus-update-activation-environment --systemd WAYLAND_DISPLAY\n'
        patched, count = patch(text)
        self.assertEqual(count, 1)
        self.assertIn("dbus-update-activation-environment", patched)
        self.assertIn(SYNC, patched)

    def test_shell_launch_gets_gui_env_wrapper(self):
        launch = 'hl.exec_cmd("qs -c $qsConfig")\n'
        patched, count = patch(NEW + launch)
        self.assertEqual(count, 1)
        self.assertIn("bash " + module.LAUNCH_SCRIPT + " -c $qsConfig", patched)
        self.assertNotIn('hl.exec_cmd("qs -c $qsConfig")', patched)

    def test_shell_launch_wrap_is_idempotent(self):
        launch = 'hl.exec_cmd("qs -c $qsConfig")\n'
        once, count = patch(NEW + launch)
        self.assertEqual(count, 1)
        self.assertEqual(patch(once), (once, 0))

    def test_shell_launch_wrap_preserves_crlf(self):
        patched, count = patch((NEW + 'hl.exec_cmd("qs -c $qsConfig")\n').replace("\n", "\r\n"))
        self.assertEqual(count, 1)
        self.assertTrue(patched.endswith(")\r\n"))


if __name__ == "__main__":
    unittest.main()
