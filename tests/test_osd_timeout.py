import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OSD = ROOT / "modules/ii/onScreenDisplay/OnScreenDisplay.qml"


def qml_function(text: str, name: str) -> str:
    match = re.search(r"function\s+" + re.escape(name) + r"\s*\([^)]*\)\s*\{", text)
    if match is None:
        return ""
    depth = 0
    for index in range(match.end() - 1, len(text)):
        if text[index] == "{":
            depth += 1
        elif text[index] == "}":
            depth -= 1
            if depth == 0:
                return text[match.start():index + 1]
    return ""


class OsdTimeoutTest(unittest.TestCase):
    def test_retrigger_does_not_extend_a_running_expiry(self):
        # Repeated volume events (including held-key repeats) must not push
        # the hide deadline back indefinitely.
        body = qml_function(OSD.read_text(), "triggerOsd")
        self.assertIn("if (!osdTimeout.running)", body)
        self.assertIn("osdTimeout.restart();", body)


if __name__ == "__main__":
    unittest.main()
