import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APPEARANCE = ROOT / "services/SystemAppearance.qml"


class IconPathLoopTest(unittest.TestCase):
    def test_queue_rejects_already_resolved_paths(self):
        text = APPEARANCE.read_text()
        self.assertIn(
            'if (!name || name.startsWith("/") || name.startsWith("file:")) return',
            text,
        )

    def test_resolved_fallbacks_are_returned_not_queued(self):
        text = APPEARANCE.read_text()
        # defaultIconPath and the missing-icon branch of iconPath both have
        # to return a path instead of feeding it back into the resolver.
        self.assertGreaterEqual(text.count('fallback.startsWith("file:")'), 2)
        self.assertIn("return fallback;", text)


if __name__ == "__main__":
    unittest.main()
