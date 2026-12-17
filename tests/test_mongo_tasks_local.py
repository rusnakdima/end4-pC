"""Local MongoDB mode of the task CLI (config detection, parser, real-mongod round trip)."""

import contextlib
import io
import json
import pathlib
import socket
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from scripts.tasks import mongo_tasks_cli as cli  # noqa: E402


def _mongod_reachable():
    try:
        with socket.create_connection(("127.0.0.1", 27017), timeout=0.5):
            return True
    except OSError:
        return False


def _pymongo_available():
    try:
        import pymongo  # noqa: F401
    except ImportError:
        return False
    return True


class LocalConfigTest(unittest.TestCase):
    def test_local_config_is_detected_by_mode_or_host(self):
        self.assertTrue(cli.is_local_config({"mode": "local"}))
        self.assertTrue(cli.is_local_config({"host": "127.0.0.1"}))
        self.assertFalse(cli.is_local_config({"app_id": "a", "data_source": "d", "database": "db"}))

    def test_login_rejects_invalid_port_and_does_not_save(self):
        with tempfile.TemporaryDirectory() as tmp:
            config = pathlib.Path(tmp) / "config.json"
            args = cli.build_parser().parse_args(
                ["--config-file", str(config), "--mirror-file", str(pathlib.Path(tmp) / "m.json"),
                 "login", "--host", "127.0.0.1", "--port", "not-a-port"])
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                self.assertEqual(cli.command_login(args), 1)
            self.assertFalse(config.exists())
            self.assertEqual(json.loads(out.getvalue())["error"], "invalid port")

    def test_login_parser_accepts_host_and_port(self):
        args = cli.build_parser().parse_args(
            ["login", "--host", "127.0.0.1", "--port", "27017",
             "--database", "end4pc", "--collection", "tasks"])
        self.assertEqual(args.host, "127.0.0.1")
        self.assertEqual(args.port, "27017")

    def test_status_reports_connected_for_local_config(self):
        with tempfile.TemporaryDirectory() as tmp:
            config = pathlib.Path(tmp) / "config.json"
            config.write_text(json.dumps(
                {"mode": "local", "host": "127.0.0.1", "port": 27017,
                 "database": "end4pc", "collection": "tasks"}))
            args = cli.build_parser().parse_args(
                ["--config-file", str(config), "--mirror-file", str(pathlib.Path(tmp) / "m.json"), "status"])
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                self.assertEqual(cli.command_status(args), 0)
            self.assertTrue(json.loads(out.getvalue())["connected"])


@unittest.skipUnless(_pymongo_available() and _mongod_reachable(),
                     "needs pymongo and a local mongod on 127.0.0.1:27017")
class LocalMongodRoundtripTest(unittest.TestCase):
    def setUp(self):
        self.client = cli.LocalMongoTasksClient(
            {"mode": "local", "host": "127.0.0.1", "port": 27017,
             "database": "end4pc_test", "collection": "tasks"})
        self.client.collection.delete_many({})

    def tearDown(self):
        self.client.collection.delete_many({})
        self.client.collection.database.client.close()

    def test_roundtrip(self):
        self.client.ping()
        task = self.client.insert_task("mongo", "local task")
        listed = self.client.list_tasks("mongo")
        self.assertEqual([t["title"] for t in listed], ["local task"])
        self.client.patch_task("mongo", task["id"], {"status": "completed"})
        self.assertEqual(self.client.list_tasks("mongo")[0]["status"], "completed")
        self.client.delete_task("mongo", task["id"])
        self.assertEqual(self.client.list_tasks("mongo"), [])


if __name__ == "__main__":
    unittest.main()
