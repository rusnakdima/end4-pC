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


if __name__ == "__main__":
    unittest.main()
