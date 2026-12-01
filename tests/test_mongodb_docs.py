import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
DOC = ROOT / "docs" / "mongodb-tasks.md"


class MongoDbTasksDocsTest(unittest.TestCase):
    def test_setup_doc_exists(self):
        self.assertTrue(DOC.is_file(), "docs/mongodb-tasks.md must exist")

    def test_setup_doc_covers_required_steps(self):
        text = DOC.read_text(encoding="utf-8")
        needles = (
            "Atlas",
            "Data API",
            "App Services",
            "api-key",
            "config.json",
            "0600",
            "Connect MongoDB",
            "Sync now",
            "Google Tasks",
            "offline",
            "Android",
            "pymongo",
        )
        for needle in needles:
            with self.subTest(needle=needle):
                self.assertIn(needle, text)