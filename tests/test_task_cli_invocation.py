"""Both task CLIs must run from any working directory: the shell launches them by absolute path."""

import json
import os
import pathlib
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
MONGO = ROOT / "scripts" / "tasks" / "mongo_tasks_cli.py"
GOOGLE = ROOT / "scripts" / "tasks" / "google_tasks_cli.py"


class TaskCliInvocationTest(unittest.TestCase):
    def run_cli(self, script, args):
        env = dict(os.environ)
        env.pop("PYTHONPATH", None)
        with tempfile.TemporaryDirectory() as tmp:
            command = [sys.executable, str(script)]
            for arg in args:
                command.append(str(pathlib.Path(tmp) / arg[1:]) if arg.startswith("@") else arg)
            return subprocess.run(command, cwd=tmp, env=env, capture_output=True, text=True)

    def test_mongo_cli_runs_from_any_directory(self):
        result = self.run_cli(
            MONGO, ["--config-file", "@c.json", "--mirror-file", "@m.json", "status"])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)["command"], "status")

    def test_google_cli_runs_from_any_directory(self):
        result = self.run_cli(
            GOOGLE,
            ["--client-file", "@gc.json", "--token-file", "@gt.json",
             "--mirror-file", "@gm.json", "status"])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)["command"], "status")


if __name__ == "__main__":
    unittest.main()
