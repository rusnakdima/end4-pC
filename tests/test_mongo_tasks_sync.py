import contextlib
import io
import json
import pathlib
import tempfile
import unittest
from unittest import mock

from scripts.tasks import mongo_tasks_cli as cli


class RecordingClient:
    def __init__(self):
        self.calls = []

    def list_tasklists(self):
        return [{"id": "mongo", "title": "MongoDB tasks"}]

    def list_tasks(self, list_id):
        self.calls.append(("list_tasks", list_id))
        return []

    def insert_task(self, list_id, title):
        self.calls.append(("insert_task", list_id, title))
        return {"id": "new-" + title}

    def patch_task(self, list_id, task_id, fields):
        self.calls.append(("patch_task", list_id, task_id, fields))
        return {"id": task_id}

    def delete_task(self, list_id, task_id):
        self.calls.append(("delete_task", list_id, task_id))
        return {}


class FailingClient(RecordingClient):
    def insert_task(self, list_id, title):
        self.calls.append(("insert_task", list_id, title))
        raise RuntimeError("offline")


class FakeTransport:
    def __init__(self, responses):
        self.responses = responses
        self.requests = []

    def __call__(self, url, method="POST", body=None, api_key=None):
        self.requests.append((url, method, body, api_key))
        for key, payload in self.responses.items():
            if key in url:
                if isinstance(payload, Exception):
                    raise payload
                return json.loads(json.dumps(payload))
        raise AssertionError(f"unexpected request: {method} {url}")


class MongoTasksSyncTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = pathlib.Path(self.tmp.name)
        self.config_file = self.root / "config.json"
        self.mirror_file = self.root / "mirror.json"
        self.config_file.write_text(
            json.dumps(
                {
                    "api_key": "secret-key",
                    "app_id": "app-123",
                    "data_source": "Cluster0",
                    "database": "end4pc",
                    "collection": "tasks",
                }
            ),
            encoding="utf-8",
        )

    def run_cli(self, argv, transport=None):
        stdout = io.StringIO()
        with mock.patch.object(cli, "mongo_api_transport", transport or FakeTransport({})):
            with contextlib.redirect_stdout(stdout):
                code = cli.main(argv)
        return code, json.loads(stdout.getvalue())

    def cli_argv(self, command, *extra):
        return [
            "--config-file", str(self.config_file),
            "--mirror-file", str(self.mirror_file),
            command,
            *extra,
        ]

    def test_sync_fetches_documents_and_maps_fields(self):
        transport = FakeTransport(
            {
                "/action/find": {
                    "documents": [
                        {
                            "_id": "t1",
                            "content": "Milk",
                            "done": False,
                            "due": "2026-12-01T00:00:00Z",
                            "notes": "from store",
                        },
                        {
                            "_id": "t2",
                            "content": "Report",
                            "done": True,
                            "due": "2026-11-29T00:00:00Z",
                            "notes": "q4",
                        },
                    ]
                }
            }
        )
        code, payload = self.run_cli(self.cli_argv("sync"), transport)
        mirror = json.loads(self.mirror_file.read_text(encoding="utf-8"))

        self.assertEqual(code, 0)
        self.assertEqual([task["googleId"] for task in mirror["tasks"]], ["t1", "t2"])
        self.assertEqual(mirror["tasks"][0]["content"], "Milk")
        self.assertFalse(mirror["tasks"][0]["done"])
        self.assertEqual(mirror["tasks"][1]["content"], "Report")
        self.assertTrue(mirror["tasks"][1]["done"])
        self.assertEqual(mirror["currentListId"], "mongo")
        self.assertEqual(len(transport.requests), 1)

    def test_add_is_queued_then_flushed_once(self):
        transport = FakeTransport(
            {
                "/action/find": {"documents": []},
                "/action/insertOne": {"insertedId": "new-1"},
            }
        )
        code, payload = self.run_cli(self.cli_argv("add", "--title", "Milk"), transport)
        mirror = json.loads(self.mirror_file.read_text(encoding="utf-8"))

        self.assertEqual(code, 0)
        self.assertEqual(mirror["pending"], [])
        inserts = [request for request in transport.requests if "insertOne" in request[0]]
        self.assertEqual(len(inserts), 1)

    def test_complete_uses_update_one(self):
        self.mirror_file.write_text(
            json.dumps(
                {
                    "lists": [{"id": "mongo", "title": "MongoDB tasks"}],
                    "currentListId": "mongo",
                    "tasks": [
                        {"googleId": "t1", "listId": "mongo", "content": "Milk", "done": False, "due": "", "notes": "", "etag": "t1"}
                    ],
                    "pending": [],
                    "localImportDone": False,
                }
            ),
            encoding="utf-8",
        )
        transport = FakeTransport(
            {
                "/action/find": {
                    "documents": [
                        {"_id": "t1", "content": "Milk", "done": True}
                    ]
                },
                "/action/updateOne": {"matchedCount": 1, "modifiedCount": 1},
            }
        )
        code, payload = self.run_cli(self.cli_argv("complete", "--task-id", "t1"), transport)

        self.assertEqual(code, 0)
        updates = [request for request in transport.requests if "updateOne" in request[0]]
        self.assertEqual(len(updates), 1)
        self.assertEqual(updates[0][2]["update"]["$set"]["done"], True)

    def test_delete_uses_delete_one(self):
        self.mirror_file.write_text(
            json.dumps(
                {
                    "lists": [{"id": "mongo", "title": "MongoDB tasks"}],
                    "currentListId": "mongo",
                    "tasks": [
                        {"googleId": "t1", "listId": "mongo", "content": "Milk", "done": False, "due": "", "notes": "", "etag": "t1"}
                    ],
                    "pending": [],
                    "localImportDone": False,
                }
            ),
            encoding="utf-8",
        )
        transport = FakeTransport(
            {
                "/action/find": {"documents": []},
                "/action/deleteOne": {"deletedCount": 1},
            }
        )
        code, payload = self.run_cli(self.cli_argv("delete", "--task-id", "t1"), transport)

        self.assertEqual(code, 0)
        deletes = [request for request in transport.requests if "deleteOne" in request[0]]
        self.assertEqual(len(deletes), 1)
        self.assertEqual(deletes[0][2]["filter"]["_id"], "t1")

    def test_offline_mutation_reports_connected_true(self):
        transport = FakeTransport(
            {
                "/action/find": {"documents": []},
                "/action/insertOne": RuntimeError("connection refused"),
            }
        )
        code, payload = self.run_cli(self.cli_argv("add", "--title", "Milk"), transport)
        self.assertEqual(code, 1)
        self.assertTrue(payload["connected"])
        self.assertEqual(payload["error"], "connection refused")

    def test_flush_stops_at_first_failure_and_keeps_order(self):
        mirror = cli.Mirror(self.mirror_file)
        mirror.data["lists"] = [{"id": "mongo", "title": "MongoDB tasks"}]
        mirror.data["currentListId"] = "mongo"
        mirror.queue({"type": "add", "listId": "mongo", "title": "Milk"})
        mirror.queue({"type": "patch", "listId": "mongo", "googleId": "t1", "status": "completed"})
        mirror.save()

        client = FailingClient()
        remaining = mirror.flush(client)

        self.assertEqual(client.calls, [("insert_task", "mongo", "Milk")])
        self.assertEqual([op["type"] for op in remaining], ["add", "patch"])

    def test_sync_with_local_todo_imports_once(self):
        local_todo = self.root / "todo.json"
        local_todo.write_text(
            json.dumps(
                [
                    {"content": "One", "done": False},
                    {"content": "Two", "done": True},
                ]
            ),
            encoding="utf-8",
        )
        transport = FakeTransport(
            {
                "/action/find": {"documents": []},
                "/action/insertOne": {"insertedId": "new"},
            }
        )
        argv = self.cli_argv("sync", "--local-todo", str(local_todo))

        code, payload = self.run_cli(argv, transport)
        mirror = json.loads(self.mirror_file.read_text(encoding="utf-8"))
        inserts = [request for request in transport.requests if "/action/insertOne" in request[0]]

        self.assertEqual(code, 0)
        self.assertEqual([request[2]["document"]["content"] for request in inserts], ["One", "Two"])
        self.assertTrue(payload["localImportDone"])
        self.assertTrue(mirror["localImportDone"])
        self.assertEqual(mirror["localImportedContents"], ["One", "Two"])
        self.assertEqual(mirror["pending"], [])

        transport.requests.clear()
        code, payload = self.run_cli(argv, transport)
        mirror = json.loads(self.mirror_file.read_text(encoding="utf-8"))

        self.assertEqual(code, 0)
        self.assertEqual([request for request in transport.requests if "/action/insertOne" in request[0]], [])
        self.assertEqual(mirror["localImportedContents"], ["One", "Two"])

    def test_import_local_force_adds_only_new_local_items(self):
        local_todo = self.root / "todo.json"
        local_todo.write_text(json.dumps([{"content": "One"}]), encoding="utf-8")
        transport = FakeTransport(
            {
                "/action/find": {"documents": []},
                "/action/insertOne": {"insertedId": "new"},
            }
        )

        code, _ = self.run_cli(self.cli_argv("sync", "--local-todo", str(local_todo)), transport)
        self.assertEqual(code, 0)
        self.assertEqual(
            len([request for request in transport.requests if "/action/insertOne" in request[0]]),
            1,
        )

        local_todo.write_text(
            json.dumps([{"content": "One"}, {"content": "  Two  "}]), encoding="utf-8"
        )
        transport.requests.clear()
        code, payload = self.run_cli(
            self.cli_argv("import-local", "--local-todo", str(local_todo)), transport
        )
        mirror = json.loads(self.mirror_file.read_text(encoding="utf-8"))
        inserts = [request for request in transport.requests if "/action/insertOne" in request[0]]

        self.assertEqual(code, 0)
        self.assertEqual(payload["command"], "import-local")
        self.assertEqual([request[2]["document"]["content"] for request in inserts], ["Two"])
        self.assertEqual(mirror["localImportedContents"], ["One", "Two"])

    def test_import_local_requires_a_connected_config(self):
        self.config_file.unlink()
        local_todo = self.root / "todo.json"
        local_todo.write_text(json.dumps([{"content": "One"}]), encoding="utf-8")

        code, payload = self.run_cli(
            self.cli_argv("import-local", "--local-todo", str(local_todo)),
            FakeTransport({}),
        )

        self.assertEqual(code, 1)
        self.assertFalse(payload["connected"])
        self.assertFalse(self.mirror_file.exists())