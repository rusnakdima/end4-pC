"""Docs must describe the current MongoDB sync setup and local import workflow."""

import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
DOC = ROOT / "docs" / "mongodb-tasks.md"


class MongoDbTasksSyncDocsTest(unittest.TestCase):
    def test_setup_doc_exists(self):
        self.assertTrue(DOC.is_file(), "docs/mongodb-tasks.md must exist")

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
            "MongoTasks.importLocal()",
            "localImportedContents",
            "no duplicate tasks",
            "unless local MongoDB mode is used",
            "Local MongoDB",
            "login --host",
            "sudo pacman -S python-pymongo",
        )
        for needle in needles:
            with self.subTest(needle=needle):
                self.assertIn(needle, text)


if __name__ == "__main__":
    unittest.main()
