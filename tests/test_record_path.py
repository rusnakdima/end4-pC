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
        # Legacy marker from before the Screencasts default: keep resolving
        # it to the plain Videos folder for configs still carrying it.
        with tempfile.TemporaryDirectory() as home:
            self.assertEqual(self.resolve("@runtime:Directories.videos", home),
                             f"{home}/Videos")

    def test_screencasts_marker_resolves_to_videos_screencasts(self):
        with tempfile.TemporaryDirectory() as home:
            self.assertEqual(
                self.resolve("@runtime:Directories.videos/Screencasts", home),
                f"{home}/Videos/Screencasts")

    def test_empty_and_null_resolve_to_videos_screencasts(self):
        with tempfile.TemporaryDirectory() as home:
            self.assertEqual(self.resolve("", home), f"{home}/Videos/Screencasts")
            self.assertEqual(self.resolve("null", home), f"{home}/Videos/Screencasts")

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
                self.print_dir(home, "@runtime:Directories.videos/Screencasts"),
                f"{home}/Videos/Screencasts",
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
        self.assertIn("Screencasts", text)

    def copy_recording(self, home, path, stub, max_bytes=None):
        env = dict(os.environ, HOME=home, XDG_CONFIG_HOME=f"{home}/.config",
                   PATH=f"{stub}:{os.environ['PATH']}",
                   WL_COPY_ARGS_FILE=f"{stub}/args.txt",
                   WL_COPY_STDIN_FILE=f"{stub}/stdin.txt",
                   CLIPHIST_STDIN_FILE=f"{stub}/cliphist-stdin.txt")
        if max_bytes is not None:
            env["RECORDING_CLIPBOARD_MAX_BYTES"] = str(max_bytes)
        return subprocess.run(
            ["bash", str(RECORD), "--copy-recording", str(path)],
            env=env, capture_output=True, text=True)

    def make_wl_copy_stub(self, root):
        stub = Path(root) / "bin"
        stub.mkdir(parents=True)
        script = stub / "wl-copy"
        script.write_text(
            "#!/usr/bin/env bash\n"
            "printf '%s\\n' \"$@\" > \"$WL_COPY_ARGS_FILE\"\n"
            "cat > \"$WL_COPY_STDIN_FILE\"\n")
        script.chmod(0o755)
        # record.sh also stores the file URI in clipboard history and
        # pokes the shell over IPC; stub both so tests stay hermetic.
        cliphist = stub / "cliphist"
        cliphist.write_text(
            "#!/usr/bin/env bash\n"
            "cat > \"$CLIPHIST_STDIN_FILE\"\n")
        cliphist.chmod(0o755)
        qs = stub / "qs"
        qs.write_text("#!/usr/bin/env bash\nexit 0\n")
        qs.chmod(0o755)
        return stub

    def test_copy_recording_puts_video_bytes_on_clipboard(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp) / "home"
            stub = self.make_wl_copy_stub(Path(tmp) / "stub")
            clip = Path(tmp) / "my recordings" / "recording #1.mp4"
            clip.parent.mkdir(parents=True)
            clip.write_bytes(b"fake-mp4-bytes")
            result = self.copy_recording(home, clip, stub)
            self.assertEqual(result.returncode, 0, result.stderr)
            # Like a screenshot's image/png: the content itself is copied.
            self.assertEqual((stub / "args.txt").read_text().splitlines(),
                             ["--type", "video/mp4"])
            self.assertEqual((stub / "stdin.txt").read_bytes(), b"fake-mp4-bytes")
            # History gets the clean file URI text entry for the preview.
            self.assertEqual(
                (stub / "cliphist-stdin.txt").read_text(),
                f"file://{tmp}/my%20recordings/recording%20%231.mp4")

    def test_copy_recording_oversized_falls_back_to_file_uri(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp) / "home"
            stub = self.make_wl_copy_stub(Path(tmp) / "stub")
            clip = Path(tmp) / "recording.mp4"
            clip.write_bytes(b"0123456789abcdef")
            result = self.copy_recording(home, clip, stub, max_bytes=4)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual((stub / "args.txt").read_text().splitlines(),
                             ["--type", "text/uri-list"])
            self.assertEqual((stub / "stdin.txt").read_text(),
                             f"file://{tmp}/recording.mp4")

    def test_copy_recording_rejects_missing_and_empty_files(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp) / "home"
            stub = self.make_wl_copy_stub(Path(tmp) / "stub")
            empty = Path(tmp) / "empty.mp4"
            empty.write_bytes(b"")
            for path in (Path(tmp) / "missing.mp4", empty):
                result = self.copy_recording(home, path, stub)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse((stub / "args.txt").exists())
                self.assertFalse((stub / "cliphist-stdin.txt").exists())

    def test_record_script_copies_after_recorder_exits(self):
        text = RECORD.read_text()
        self.assertIn('copy_recording_to_clipboard "$OUTPUT_FILE"', text)
        self.assertLess(text.index('wf-recorder "${RECORDER_ARGS[@]}"'),
                        text.index('copy_recording_to_clipboard "$OUTPUT_FILE"'))


if __name__ == "__main__":
    unittest.main()
