import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESOLVER = ROOT / "scripts/videos/recording_path.sh"
RECORD = ROOT / "scripts/videos/record.sh"
RECORDER_QML = ROOT / "modules/ii/overlay/recorder/Recorder.qml"


class RecordingPathTest(unittest.TestCase):
    def resolve(self, value, home):
        env = dict(os.environ, HOME=home, XDG_CONFIG_HOME=f"{home}/.config")
        out = subprocess.check_output(
            ["bash", "-c", 'source "$1"; shift; resolve_recording_dir "$@"', "_",
             str(RESOLVER), value],
            env=env,
            text=True,
        )
        return out.strip()

    def test_runtime_marker_resolves_to_videos(self):
        with tempfile.TemporaryDirectory() as home:
            self.assertEqual(self.resolve("@runtime:Directories.videos", home),
                             f"{home}/Videos")

    def test_empty_and_null_resolve_to_videos(self):
        with tempfile.TemporaryDirectory() as home:
            self.assertEqual(self.resolve("", home), f"{home}/Videos")
            self.assertEqual(self.resolve("null", home), f"{home}/Videos")

    def test_tilde_and_relative_paths_anchor_at_home(self):
        with tempfile.TemporaryDirectory() as home:
            self.assertEqual(self.resolve("~/Recordings", home),
                             f"{home}/Recordings")
            self.assertEqual(self.resolve("Recordings", home),
                             f"{home}/Recordings")

    def test_absolute_path_is_kept(self):
        with tempfile.TemporaryDirectory() as home:
            self.assertEqual(self.resolve("/var/tmp/recs", home), "/var/tmp/recs")

    def print_dir(self, home, save_path):
        config_dir = Path(home) / ".config/illogical-impulse"
        config_dir.mkdir(parents=True)
        (config_dir / "config.json").write_text(
            json.dumps({"screenRecord": {"savePath": save_path}})
        )
        env = dict(os.environ, HOME=home, XDG_CONFIG_HOME=f"{home}/.config")
        return subprocess.check_output(
            ["bash", str(RECORD), "--print-dir"], env=env, text=True
        ).strip()

    def test_record_script_prints_an_absolute_videos_dir(self):
        with tempfile.TemporaryDirectory() as home:
            self.assertEqual(
                self.print_dir(home, "@runtime:Directories.videos"),
                f"{home}/Videos",
            )

    def test_record_script_keeps_a_custom_absolute_dir(self):
        with tempfile.TemporaryDirectory() as home:
            self.assertEqual(
                self.print_dir(home, "/var/tmp/clips"), "/var/tmp/clips"
            )

    def test_open_recordings_folder_ignores_the_marker(self):
        text = RECORDER_QML.read_text()
        self.assertIn('startsWith("@runtime:")', text)
        self.assertIn("Directories.videos", text)


if __name__ == "__main__":
    unittest.main()
