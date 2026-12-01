"""Focused tests for the Google Tasks explicit local-import path."""

import contextlib
import io
import json
import pathlib
import tempfile
import unittest
from unittest import mock

from scripts.tasks import google_tasks_cli as cli


class FakeTransport:
    """Deterministic Tasks API transport that records every request."""

    def __init__(self, responses):
        self.responses = responses
        self.requests = []

    def __call__(self, url, method="GET", body=None, token=None):
        self.requests.append((url, method, body, token))
        for key, payload in self.responses.items():
            if key in url:
                return json.loads(json.dumps(payload))
        if method == "POST":
            return {"id": "new-task"}
        raise AssertionError(f"unexpected request: {method} {url}")


class GoogleTasksImportTest(unittest.TestCase):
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
        self.local_todo = self.root / "todo.json"

    def write_token(self):
        cli.TokenStore(self.token_file).save(
            {
                "access_token": "access-1",
                "refresh_token": "refresh-1",
                "expires_at": 9e18,
            }
        )

    def write_todo(self, contents):
        self.local_todo.write_text(
            json.dumps([{"content": value} for value in contents]),
            encoding="utf-8",
        )

    def connected_transport(self):
        return FakeTransport(
            {
                "/users/@me/lists": {"items": [{"id": "l1", "title": "Personal"}]},
                "/lists/l1/tasks": {"items": []},
            }
        )

    def run_cli(self, *argv, transport=None):
        stdout = io.StringIO()
        with mock.patch.object(cli, "api_transport", transport or FakeTransport({})):
            with contextlib.redirect_stdout(stdout):
                code = cli.main(
                    [
                        "--client-file", str(self.client_file),
                        "--token-file", str(self.token_file),
                        "--mirror-file", str(self.mirror_file),
                        *argv,
                    ]
                )
        return code, json.loads(stdout.getvalue())

    def inserted_titles(self, transport):
        titles = []
        for _, method, body, _ in transport.requests:
            if method != "POST":
                continue
            if isinstance(body, (str, bytes, bytearray)):
                body = json.loads(body)
            titles.append(body["title"])
        return titles

    def test_import_local_adds_only_new_items_after_earlier_sync(self):
        self.write_token()
        self.write_todo(["One"])
        transport = self.connected_transport()

        code, payload = self.run_cli(
            "sync", "--local-todo", str(self.local_todo), transport=transport
        )
        self.assertEqual(code, 0)
        self.assertEqual(self.inserted_titles(transport), ["One"])
        self.assertTrue(payload["localImportDone"])

        # A later local edit adds a new item. The fingerprint of "One" must
        # stop it from being duplicated even though the file changed.
        self.write_todo(["One", "Two"])
        transport.requests.clear()

        code, payload = self.run_cli(
            "import-local", "--local-todo", str(self.local_todo), transport=transport
        )

        self.assertEqual(code, 0)
        self.assertEqual(payload["command"], "import-local")
        self.assertTrue(payload["ok"])
        self.assertTrue(payload["connected"])
        self.assertEqual(payload["error"], "")
        self.assertEqual(self.inserted_titles(transport), ["Two"])
        self.assertTrue(payload["localImportDone"])
        mirror = json.loads(self.mirror_file.read_text(encoding="utf-8"))
        self.assertEqual(mirror["localImportedContents"], ["One", "Two"])

    def test_import_local_requires_a_connected_token(self):
        self.write_todo(["One"])

        code, payload = self.run_cli(
            "import-local", "--local-todo", str(self.local_todo)
        )

        self.assertEqual(code, 1)
        self.assertEqual(payload["command"], "import-local")
        self.assertFalse(payload["ok"])
        self.assertIn("not connected", payload["error"].lower())
        self.assertFalse(self.mirror_file.exists(), "a disconnected import must not queue tasks")


if __name__ == "__main__":
    unittest.main()
