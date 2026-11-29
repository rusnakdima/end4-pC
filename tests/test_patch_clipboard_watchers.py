import importlib.util
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "hyprland" / "patch-clipboard-watchers.py"
spec = importlib.util.spec_from_file_location("patch_clipboard_watchers", SCRIPT)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
patch = module.patch

DISABLED = """\
    -- Clipboard: history (disabled — ii QS not running, Ambxst uses its own clipboard)
    --hl.exec_cmd("wl-paste --watch cliphist store")
    -- hl.exec_cmd("wl-paste --type text --watch bash -c 'cliphist store && qs -c $qsConfig ipc call cliphistService update'")
    -- hl.exec_cmd("wl-paste --type image --watch bash -c 'cliphist store && qs -c $qsConfig ipc call cliphistService update'")
"""
ENABLED = """\
    -- Clipboard: history — store copies in cliphist and refresh the end4-pC UI.
    --hl.exec_cmd("wl-paste --watch cliphist store")
    hl.exec_cmd("wl-paste --type text --watch bash -c 'cliphist store && qs -c $qsConfig ipc call cliphistService update'")
    hl.exec_cmd("wl-paste --type image --watch bash -c 'cliphist store && qs -c $qsConfig ipc call cliphistService update'")
"""


class PatchClipboardWatchersTests(unittest.TestCase):
    def test_disabled_watchers_are_enabled(self):
        patched, count = patch(DISABLED)
        self.assertEqual(count, 3)
        self.assertEqual(patched, ENABLED)

    def test_already_enabled_is_idempotent(self):
        self.assertEqual(patch(ENABLED), (ENABLED, 0))

    def test_plain_watcher_stays_disabled(self):
        patched, _ = patch(DISABLED)
        self.assertIn('--hl.exec_cmd("wl-paste --watch cliphist store")', patched)

    def test_crlf_endings_are_preserved(self):
        patched, count = patch(DISABLED.replace("\n", "\r\n"))
        self.assertEqual(count, 3)
        self.assertNotIn("\n", patched.replace("\r\n", ""))

    def test_unrelated_lua_is_unchanged(self):
        text = 'hl.env("qsConfig", "end4-pC")\n'
        self.assertEqual(patch(text), (text, 0))


if __name__ == "__main__":
    unittest.main()
