import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APPSEARCH = ROOT / "services/AppSearch.qml"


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


class AppIconGuessCacheTest(unittest.TestCase):
    def test_guess_icon_caches_results_in_a_plain_object(self):
        # guessIcon() is called from overview/dock bindings on every window
        # event. Its fuzzy fallback scores every desktop app; a cache keeps
        # repeated guesses instant without invalidating those bindings.
        text = APPSEARCH.read_text()
        self.assertIn("iconGuessCache", text)
        body = qml_function(text, "guessIcon")
        self.assertIn("iconGuessCache", body)
        self.assertIn("guessIconUncached", body)
        self.assertNotIn("Fuzzy.go", body)
        self.assertNotIn("fuzzyQuery", body)


if __name__ == "__main__":
    unittest.main()
