import json
import pathlib
import stat
import tempfile
import unittest
from unittest import mock

from scripts.tasks import mongo_tasks_cli as cli


class MongoTasksCliTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = pathlib.Path(self.tmp.name)
        self.config_file = self.root / "config.json"
        self.mirror_file = self.root / "mirror.json"

    def cli_argv(self, command, *extra):
        return [
            "--config-file", str(self.config_file),
            "--mirror-file", str(self.mirror_file),
            command,
            *extra,
        ]

    def test_config_round_trips_and_is_mode_0600(self):
        config = {
            "api_key": "secret-key",
            "app_id": "app-123",
            "data_source": "Cluster0",
            "database": "end4pc",
            "collection": "tasks",
        }
        cli.save_config(self.config_file, config)
        mode = stat.S_IMODE(self.config_file.stat().st_mode)
        self.assertEqual(mode, 0o600)
        self.assertEqual(cli.load_config(self.config_file), config)

    def test_load_config_returns_empty_for_missing_or_invalid_file(self):
        self.assertEqual(cli.load_config(self.config_file), {})
        self.config_file.write_text("{not json}", encoding="utf-8")
        self.assertEqual(cli.load_config(self.config_file), {})

    def test_validate_connection_uses_atlas_data_api(self):
        calls = []

        def transport(url, method="GET", body=None, api_key=None):
            calls.append((url, method, body, api_key))
            return {"documents": []}

        ok, error = cli.validate_connection(
            {
                "api_key": "secret-key",
                "app_id": "app-123",
                "data_source": "Cluster0",
                "database": "end4pc",
                "collection": "tasks",
            },
            transport,
        )
        self.assertTrue(ok)
        self.assertEqual(error, "")
        self.assertEqual(len(calls), 1)
        self.assertIn("app/app-123/endpoint/data/v1/action/find", calls[0][0])
        self.assertEqual(calls[0][1], "POST")
        self.assertEqual(calls[0][3], "secret-key")
        self.assertEqual(calls[0][2]["dataSource"], "Cluster0")

    def test_login_validates_before_saving(self):
        def transport(url, method="GET", body=None, api_key=None):
            raise RuntimeError("connection refused")

        code = cli.main(
            self.cli_argv(
                "login",
                "--api-key", "secret-key",
                "--app-id", "app-123",
                "--data-source", "Cluster0",
                "--database", "end4pc",
                "--collection", "tasks",
            ),
            transport=transport,
        )
        self.assertEqual(code, 1)
        self.assertFalse(self.config_file.exists())

    def test_login_saves_config_and_initializes_mirror(self):
        def transport(url, method="GET", body=None, api_key=None):
            return {"documents": []}

        code = cli.main(
            self.cli_argv(
                "login",
                "--api-key", "secret-key",
                "--app-id", "app-123",
                "--data-source", "Cluster0",
                "--database", "end4pc",
                "--collection", "tasks",
            ),
            transport=transport,
        )
        self.assertEqual(code, 0)
        config = cli.load_config(self.config_file)
        self.assertEqual(config["app_id"], "app-123")
        self.assertTrue(self.mirror_file.exists())
        mirror = json.loads(self.mirror_file.read_text(encoding="utf-8"))
        self.assertEqual(mirror["lists"], [{"id": "mongo", "title": "MongoDB tasks"}])
        self.assertEqual(mirror["currentListId"], "mongo")

    def test_status_reports_disconnected_without_config(self):
        stdout = self._run("status")
        payload = json.loads(stdout)
        self.assertFalse(payload["connected"])
        self.assertEqual(payload["lists"], [])

    def test_logout_clears_config(self):
        self.config_file.write_text(json.dumps({"api_key": "secret-key", "app_id": "app-123"}), encoding="utf-8")
        code = cli.main(self.cli_argv("logout"))
        self.assertEqual(code, 0)
        self.assertFalse(self.config_file.exists())

    def test_login_uses_existing_config_when_flags_are_omitted(self):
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

        def transport(url, method="GET", body=None, api_key=None):
            return {"documents": []}

        code = cli.main(self.cli_argv("login"), transport=transport)
        self.assertEqual(code, 0)
        self.assertTrue(self.config_file.exists())

    def test_login_syncs_mirror_after_success(self):
        def transport(url, method="GET", body=None, api_key=None):
            if "/action/find" in url:
                return {"documents": [{"_id": "t1", "content": "Milk", "done": False}]}
            return {}

        code = cli.main(
            self.cli_argv(
                "login",
                "--api-key", "secret-key",
                "--app-id", "app-123",
                "--data-source", "Cluster0",
                "--database", "end4pc",
                "--collection", "tasks",
            ),
            transport=transport,
        )
        self.assertEqual(code, 0)
        mirror = json.loads(self.mirror_file.read_text(encoding="utf-8"))
        self.assertEqual([task["googleId"] for task in mirror["tasks"]], ["t1"])

    def test_logout_removes_mirror(self):
        self.config_file.write_text(json.dumps({"api_key": "secret-key", "app_id": "app-123"}), encoding="utf-8")
        self.mirror_file.write_text(json.dumps({"tasks": [{"googleId": "t1"}]}), encoding="utf-8")

        code = cli.main(self.cli_argv("logout"))
        self.assertEqual(code, 0)
        self.assertFalse(self.config_file.exists())
        self.assertFalse(self.mirror_file.exists())

    def test_insert_task_uses_string_id(self):
        client = cli.MongoTasksClient(
            {
                "api_key": "secret-key",
                "app_id": "app-123",
                "data_source": "Cluster0",
                "database": "end4pc",
                "collection": "tasks",
            },
            transport=lambda url, method="POST", body=None, api_key=None: {"insertedId": "ignored"},
        )
        requests = []
        original = client._request

        def capture(action, body):
            requests.append((action, body))
            return {"insertedId": "ignored"}

        client._request = capture
        result = client.insert_task("mongo", "Milk")
        self.assertEqual(result["id"], "ignored")
        self.assertEqual(requests[0][0], "insertOne")
        self.assertIsInstance(requests[0][1]["document"]["_id"], str)

    def _run(self, command, *extra, transport=None):
        import io
        import contextlib

        argv = self.cli_argv(command, *extra)
        stdout = io.StringIO()
        with contextlib.redirect_stdout(stdout):
            if transport is None:
                cli.main(argv)
            else:
                cli.main(argv, transport=transport)
        return stdout.getvalue()