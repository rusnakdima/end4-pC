#!/usr/bin/env python3
"""The committed system defaults snapshot must be complete and reproducible."""

import json
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
GENERATOR = REPO / "scripts/generate-system-config.py"
SNAPSHOT = REPO / "defaults/system-config.json"


class SystemConfigSnapshotTests(unittest.TestCase):
    def test_snapshot_contains_known_defaults(self):
        data = json.loads(SNAPSHOT.read_text(encoding="utf-8"))
        self.assertEqual(data["search"]["prefix"]["clipboard"], ";")
        self.assertEqual(data["voiceAssistant"]["enabled"], True)
        self.assertEqual(data["stt"]["streaming"], True)
        self.assertIsInstance(data["launcher"]["pinnedApps"], list)
        self.assertIn("adds", data["keybinds"])
        self.assertIn("seriesOverrides", data["keybinds"])
        self.assertIn("tool", data["ai"])
        # Machine-derived defaults are stored as stable runtime markers, never
        # as a machine-specific absolute path.
        self.assertEqual(data["screenRecord"]["savePath"], "@runtime:Directories.videos")
        self.assertNotIn("adds", data)
        self.assertNotIn("tool", data)

    def test_regeneration_is_byte_stable(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "system-config.json"
            subprocess.run(
                ["python3", str(GENERATOR), "--out", str(out)],
                check=True,
                capture_output=True,
                text=True,
            )
            self.assertEqual(out.read_bytes(), SNAPSHOT.read_bytes())


if __name__ == "__main__":
    unittest.main()
