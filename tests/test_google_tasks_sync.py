import contextlib
import io
import json
import pathlib
import tempfile
import unittest
from unittest import mock

from scripts.tasks import google_tasks_cli as cli


class RecordingClient:
    def __init__(self):
        self.calls = []

    def insert_task(self, list_id, title):
        self.calls.append(("insert_task", list_id, title))
        return {"id": "new-" + title}

    def patch_task(self, list_id, task_id, fields):
        self.calls.append(("patch_task", list_id, task_id, fields))
        return {"id": task_id}

    def delete_task(self, list_id, task_id):
        self.calls.append(("delete_task", list_id, task_id))
        return {}


class FakeTransport:
    def __init__(self, responses):
        self.responses = responses
        self.requests = []

    def __call__(self, url, method="GET", body=None, token=None):
        self.requests.append((url, method, body, token))
        for key, payload in self.responses.items():
            if key in url:
                return json.loads(json.dumps(payload))
        raise AssertionError(f"unexpected request: {method} {url}")


class GoogleTasksSyncTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = pathlib.Path(self.tmp.name)
        self.client_file = self.root / "client.json"
        self.client_file.write_text(
            json.dumps({"client_id": "desktop.apps.googleusercontent.com"}),
            encoding="utf-8",
        )
        self.token_file = self.root / "token.json"
        self.mirror_file = self.root / "mirror.json"
        self.args = cli.build_parser().parse_args(
            [
                "--client-file", str(self.client_file),
                "--token-file", str(self.token_file),
                "--mirror-file", str(self.mirror_file),
                "status",
            ]
        )

    def write_token(self):
        cli.TokenStore(self.token_file).save(
            {"access_token": "access-1", "refresh_token": "refresh-1", "expires_at": 9e18}
        )

    def run_cli(self, argv, transport=None):
        stdout = io.StringIO()
        with mock.patch.object(cli, "api_transport", transport or FakeTransport({})):
            with contextlib.redirect_stdout(stdout):
                code = cli.main(argv)
        return code, json.loads(stdout.getvalue())

    def cli_argv(self, command, *extra):
        return [
            "--client-file", str(self.client_file),
            "--token-file", str(self.token_file),
            "--mirror-file", str(self.mirror_file),
            command,
            *extra,
        ]

    def test_sync_fetches_all_lists_and_preserves_server_fields(self):
        self.write_token()
        transport = FakeTransport(
            {
                "/users/@me/lists": {
                    "items": [
                        {"id": "l1", "title": "Personal"},
                        {"id": "l2", "title": "Work"},
                    ]
                },
                "/lists/l1/tasks": {
                    "items": [
                        {
                            "id": "t1", "etag": "e1", "title": "Milk",
                            "status": "needsAction", "due": "2026-12-01T00:00:00Z",
                            "notes": "from store",
                        }
                    ]
                },
                "/lists/l2/tasks": {
                    "items": [
                        {
                            "id": "t2", "etag": "e2", "title": "Report",
                            "status": "completed", "due": "2026-11-29T00:00:00Z",
                            "notes": "q4",
                        }
                    ]
                },
            }
        )
        code, payload = self.run_cli(self.cli_argv("sync"), transport)
        mirror = json.loads(self.mirror_file.read_text(encoding="utf-8"))

        self.assertEqual(code, 0)
        self.assertEqual([item["id"] for item in mirror["lists"]], ["l1", "l2"])
        by_id = {task["googleId"]: task for task in mirror["tasks"]}
        self.assertEqual(by_id["t1"]["content"], "Milk")
        self.assertEqual(by_id["t1"]["due"], "2026-12-01T00:00:00Z")
        self.assertEqual(by_id["t1"]["notes"], "from store")
        self.assertEqual(by_id["t1"]["etag"], "e1")
        self.assertTrue(by_id["t2"]["done"])
        self.assertEqual(by_id["t2"]["notes"], "q4")
        self.assertEqual(payload["currentListId"], "l1")

    def test_add_is_queued_then_flushed_once(self):
        mirror = cli.Mirror(self.mirror_file)
        mirror.queue({"type": "add", "listId": "l1", "title": "Milk"})
        client = RecordingClient()

        mirror.flush(client)
        self.assertEqual(client.calls, [("insert_task", "l1", "Milk")])
        self.assertEqual(mirror.data["pending"], [])
        mirror.flush(client)
        self.assertEqual(len(client.calls), 1)

    def test_flush_stops_at_first_failure_and_keeps_queue_order(self):
        class FailingClient(RecordingClient):
            def insert_task(self, list_id, title):
                raise RuntimeError("offline")

        mirror = cli.Mirror(self.mirror_file)
        mirror.queue({"type": "add", "listId": "l1", "title": "Milk"})
        mirror.queue({"type": "patch", "listId": "l1", "googleId": "t1", "status": "completed"})
        client = FailingClient()

        mirror.flush(client)

        self.assertEqual(client.calls, [])
        self.assertEqual(
            [op["type"] for op in mirror.data["pending"]], ["add", "patch"]
        )

    def test_complete_uses_patch_with_status_and_etag(self):
        mirror = cli.Mirror(self.mirror_file)
        mirror.queue(
            {
                "type": "patch", "listId": "l1", "googleId": "t1",
                "etag": "e1", "status": "completed",
            }
        )
        client = RecordingClient()

        mirror.flush(client)

        self.assertEqual(
            client.calls,
            [("patch_task", "l1", "t1", {"status": "completed", "etag": "e1"})],
        )

    def test_local_todo_imports_once_into_selected_list(self):
        self.write_token()
        local_todo = self.root / "todo.json"
        local_todo.write_text(
            json.dumps([{"content": "One", "done": False}, {"content": "Two", "done": True}]),
            encoding="utf-8",
        )
        transport = FakeTransport(
            {
                "/users/@me/lists": {"items": [{"id": "l1", "title": "Personal"}]},
                "/lists/l1/tasks": {"items": []},
            }
        )
        argv = self.cli_argv("sync", "--local-todo", str(local_todo))

        code, payload = self.run_cli(argv, transport)
        self.assertEqual(code, 0)
        inserts = [call for call in transport.requests if call[1] == "POST"]
        self.assertEqual(len(inserts), 2)
        self.assertTrue(payload["localImportDone"])
        mirror = json.loads(self.mirror_file.read_text(encoding="utf-8"))
        self.assertTrue(mirror["localImportDone"])

        transport.requests.clear()
        code, payload = self.run_cli(argv, transport)
        self.assertEqual(code, 0)
        self.assertEqual(
            [call for call in transport.requests if call[1] == "POST"], []
        )

    def test_snapshot_json_has_expected_keys_and_no_token(self):
        self.write_token()
        code, payload = self.run_cli(self.cli_argv("status"))

        self.assertEqual(code, 0)
        for key in (
            "ok", "command", "args", "connected", "error",
            "lists", "currentListId", "tasks", "pending",
        ):
            self.assertIn(key, payload)
        text = json.dumps(payload)
        self.assertNotIn("access_token", text)
        self.assertNotIn("refresh_token", text)


if __name__ == "__main__":
    unittest.main()
