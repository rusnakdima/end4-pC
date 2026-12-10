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
        # Multi-line list literals are part of the system layer too. When
        # they were skipped the typed QML default was diffed as if the user
        # had chosen it, so every first settings write stored it in the user
        # file and shadowed future system changes.
        self.assertGreater(len(data["ai"]["extraModels"]), 0)
        self.assertEqual(data["ai"]["extraModels"][0]["model"],
                         "deepseek/deepseek-r1-distill-llama-70b:free")
        self.assertEqual(data["dock"]["pinnedApps"], ["org.kde.dolphin", "kitty"])
        self.assertEqual(len(data["sidebar"]["quickToggles"]["android"]["toggles"]), 8)
        self.assertIn("adds", data["keybinds"])
        self.assertIn("seriesOverrides", data["keybinds"])
        self.assertIn("tool", data["ai"])
        # Machine-derived defaults are stored as stable runtime markers, never
        # as a machine-specific absolute path.
        self.assertEqual(data["screenRecord"]["savePath"], "@runtime:Directories.videos/Screencasts")
        self.assertEqual(data["screenSnip"]["savePath"], "@runtime:Directories.pictures/Screenshots")
        self.assertNotIn("adds", data)
        self.assertNotIn("tool", data)

    def test_clipboard_preview_is_on_by_default(self):
        data = json.loads(SNAPSHOT.read_text(encoding="utf-8"))
        self.assertIs(data["search"]["clipboardPreviewPopup"], True)
        self.assertIn(
            "property bool clipboardPreviewPopup: true",
            (REPO / "modules/common/Config.qml").read_text(encoding="utf-8"),
        )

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
