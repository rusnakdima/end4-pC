#!/usr/bin/env python3
"""Check that All no longer includes command results."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


class AllCapsTests(unittest.TestCase):
    def test_all_has_no_commands(self):
        text = (REPO / "services/LauncherSearch.qml").read_text(encoding="utf-8")
        self.assertIn("commands: 0", text)


if __name__ == "__main__":
    unittest.main()
