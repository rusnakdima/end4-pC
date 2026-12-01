import json
import pathlib
import tempfile
import unittest


class FailingClient:
    def __init__(self):
        self.calls = []

    def insert_task(self, list_id, title):
        self.calls.append(("insert_task", list_id, title))
        raise RuntimeError("offline")

    def patch_task(self, list_id, task_id, fields):
        self.calls.append(("patch_task", list_id, task_id, fields))
        return {"id": task_id}

    def delete_task(self, list_id, task_id):
        self.calls.append(("delete_task", list_id, task_id))
        return {}


class TaskMirrorTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = pathlib.Path(self.tmp.name)
        self.mirror_file = self.root / "mirror.json"

    def test_queue_persists_operations(self):
        from scripts.tasks.task_mirror import Mirror

        mirror = Mirror(self.mirror_file)
        mirror.queue({"type": "add", "listId": "l1", "title": "Milk"})
        mirror.queue({"type": "patch", "listId": "l1", "googleId": "t1", "status": "completed"})

        reloaded = Mirror(self.mirror_file)
        self.assertEqual([op["type"] for op in reloaded.data["pending"]], ["add", "patch"])

    def test_flush_stops_at_first_failure_and_keeps_order(self):
        from scripts.tasks.task_mirror import Mirror

        mirror = Mirror(self.mirror_file)
        mirror.queue({"type": "add", "listId": "l1", "title": "Milk"})
        mirror.queue({"type": "patch", "listId": "l1", "googleId": "t1", "status": "completed"})

        client = FailingClient()
        remaining = mirror.flush(client)

        self.assertEqual(client.calls, [("insert_task", "l1", "Milk")])
        self.assertEqual([op["type"] for op in remaining], ["add", "patch"])
        self.assertEqual([op["type"] for op in Mirror(self.mirror_file).data["pending"]], ["add", "patch"])

    def test_default_shape_has_required_keys(self):
        from scripts.tasks.task_mirror import Mirror

        mirror = Mirror(self.mirror_file)
        self.assertEqual(
            set(mirror.data),
            {"lists", "currentListId", "tasks", "pending", "localImportDone", "localImportedContents"},
        )
        self.assertEqual(mirror.data["lists"], [])
        self.assertEqual(mirror.data["pending"], [])
        self.assertFalse(mirror.data["localImportDone"])
        self.assertEqual(mirror.data["localImportedContents"], [])