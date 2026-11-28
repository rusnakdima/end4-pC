import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TEXT = (ROOT / "services/Brightness.qml").read_text()


class BrightnessAnimationTest(unittest.TestCase):
    def test_multiplied_brightness_change_uses_declared_animation_property(self):
        # `animationEnabled` is never declared: the declared property is
        # `animateChanges` (line ~146), so the old check was always falsy and
        # the animation never reached the hardware.
        self.assertNotIn("animationEnabled", TEXT)
        self.assertRegex(
            TEXT,
            r"onMultipliedBrightnessChanged:\s*\{\s*if \(monitor\.animateChanges\) syncBrightness\(\);\s*else setTimer\.restart\(\);\s*\}",
        )


if __name__ == "__main__":
    unittest.main()
