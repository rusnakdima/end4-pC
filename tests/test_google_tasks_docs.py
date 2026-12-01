import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
DOC = ROOT / "docs" / "google-tasks.md"


class GoogleTasksDocsTest(unittest.TestCase):
    def test_setup_doc_exists(self):
        self.assertTrue(DOC.is_file(), "docs/google-tasks.md must exist")

    def test_setup_doc_covers_required_steps(self):
        text = DOC.read_text(encoding="utf-8")
        needles = (
            "Google Tasks API",
            "Desktop app",
            "client.json",
            "0600",
            "Sign in with Google",
            "Sync now",
            "com.google.android.apps.tasks",
            "logout",
            "revoke",
        )
        for needle in needles:
            with self.subTest(needle=needle):
                self.assertIn(needle, text)

    def test_setup_doc_describes_settings_based_setup_and_local_import(self):
        text = DOC.read_text(encoding="utf-8")
        needles = (
            "Settings > Tasks & Sync",
            "Manage sync in Settings",
            "Directories.todoPath",
            "source of truth",
            "sync --local-todo <path>",
            "import-local --local-todo <path>",
            "Import local tasks now",
            "GoogleTasks.importLocal()",
            "localImportedContents",
            "no duplicate tasks",
        )
        for needle in needles:
            with self.subTest(needle=needle):
                self.assertIn(needle, text)


if __name__ == "__main__":
    unittest.main()
