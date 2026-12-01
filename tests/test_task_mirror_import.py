"""Focused tests for local-todo import fingerprints in the shared mirror."""

import json
import pathlib
import tempfile
import unittest

from scripts.tasks.task_mirror import Mirror


class LocalTodoImportTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = pathlib.Path(self.tmp.name)
        self.mirror_file = self.root / "mirror.json"

    def write_todo(self, contents):
        path = self.root / "todo.json"
        path.write_text(json.dumps([{"content": value} for value in contents]), encoding="utf-8")
        return path

    def test_default_has_an_empty_fingerprint_list(self):
        mirror = Mirror(self.mirror_file)

        self.assertEqual(mirror.data["localImportedContents"], [])

        self.mirror_file.write_text(
            json.dumps({"localImportDone": True, "localImportedContents": "not-a-list"}),
            encoding="utf-8",
        )
        reloaded = Mirror(self.mirror_file)
        self.assertEqual(reloaded.data["localImportedContents"], [])

    def test_import_once_records_fingerprints_and_skips_them_later(self):
        mirror = Mirror(self.mirror_file)
        path = self.write_todo(["One", "Two"])

        self.assertEqual(mirror.import_local_todo(path, "mongo"), 2)
        self.assertEqual([op["title"] for op in mirror.data["pending"]], ["One", "Two"])
        self.assertEqual(mirror.data["localImportedContents"], ["One", "Two"])

        reloaded = Mirror(self.mirror_file)
        self.assertEqual(reloaded.data["localImportedContents"], ["One", "Two"])
        self.assertEqual(reloaded.import_local_todo(path, "mongo"), 0)
        self.assertEqual(len(reloaded.data["pending"]), 2)

    def test_force_import_adds_only_new_items(self):
        mirror = Mirror(self.mirror_file)
        first = self.write_todo(["One"])

        self.assertEqual(mirror.import_local_todo(first, "mongo"), 1)

        second = self.write_todo(["One", "Two"])
        self.assertEqual(mirror.import_local_todo(second, "mongo", force=True), 1)
        self.assertEqual([op["title"] for op in mirror.data["pending"]], ["One", "Two"])
        self.assertEqual(mirror.data["localImportedContents"], ["One", "Two"])

    def test_identical_items_are_not_deduplicated_within_one_import(self):
        mirror = Mirror(self.mirror_file)
        path = self.write_todo(["Same", "Same"])

        self.assertEqual(mirror.import_local_todo(path, "mongo"), 2)
        self.assertEqual([op["title"] for op in mirror.data["pending"]], ["Same", "Same"])
        self.assertEqual(mirror.data["localImportedContents"], ["Same", "Same"])

        reloaded = Mirror(self.mirror_file)
        self.assertEqual(reloaded.import_local_todo(path, "mongo", force=True), 0)

    def test_legacy_mirror_backfills_from_cloud_tasks_for_forced_import(self):
        self.mirror_file.write_text(
            json.dumps(
                {
                    "lists": [{"id": "mongo", "title": "MongoDB tasks"}],
                    "currentListId": "mongo",
                    "tasks": [
                        {"content": "  Existing  ", "googleId": "t1", "listId": "mongo"},
                        {"googleId": "t2", "listId": "mongo"},
                        "not-a-task",
                        {"content": "   ", "googleId": "t3", "listId": "mongo"},
                    ],
                    "pending": [],
                    "localImportDone": True,
                }
            ),
            encoding="utf-8",
        )
        mirror = Mirror(self.mirror_file)

        self.assertEqual(mirror.data["localImportedContents"], ["Existing"])

        path = self.write_todo(["Existing", "New"])
        self.assertEqual(mirror.import_local_todo(path, "mongo", force=True), 1)
        self.assertEqual([op["title"] for op in mirror.data["pending"]], ["New"])
        self.assertEqual(mirror.data["localImportedContents"], ["Existing", "New"])
        self.assertEqual(
            json.loads(self.mirror_file.read_text(encoding="utf-8"))["localImportedContents"],
            ["Existing", "New"],
        )

    def test_legacy_mirror_without_cloud_tasks_keeps_empty_fingerprints(self):
        self.mirror_file.write_text(
            json.dumps({"localImportDone": True, "tasks": []}), encoding="utf-8"
        )

        mirror = Mirror(self.mirror_file)

        self.assertEqual(mirror.data["localImportedContents"], [])
