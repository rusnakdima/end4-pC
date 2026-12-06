import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APPEARANCE = ROOT / "services/SystemAppearance.qml"


def qml_function(text: str, name: str) -> str:
    """Return one QML function declaration including its balanced body."""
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


class IconPathLoopTest(unittest.TestCase):
    def test_queue_rejects_already_resolved_paths(self):
        body = qml_function(APPEARANCE.read_text(), "queueIcon")
        for path_form in ('"/"', '"file:"', '"qrc:"'):
            self.assertIn(f"name.startsWith({path_form})", body)

    def test_resolved_fallbacks_are_returned_not_queued(self):
        text = APPEARANCE.read_text()
        # defaultIconPath and the missing-icon branch of iconPath both have
        # to return a path instead of feeding it back into the resolver.
        self.assertGreaterEqual(text.count('fallback.startsWith("file:")'), 2)
        self.assertIn("return fallback;", text)

    def test_absolute_paths_are_returned_as_file_urls(self):
        # A bare "/home/..." source is resolved against the widget's qrc:
        # base, producing "qrc:/home/..." failures on every refresh.
        body = qml_function(APPEARANCE.read_text(), "defaultIconPath")
        self.assertIn('name.startsWith("/")', body)
        self.assertIn('return "file://" + name;', body)

    def test_resource_urls_are_never_queued_as_icon_names(self):
        # qrc:/... cannot resolve as an icon theme name. Queuing it makes the
        # resolver return an empty answer, bump iconRevision, and re-run every
        # icon binding -- including this one.
        text = APPEARANCE.read_text()
        self.assertIn('name.startsWith("qrc:")', qml_function(text, "queueIcon"))
        self.assertIn('name.startsWith("qrc:")', qml_function(text, "iconPath"))

    def test_resolver_only_invalidates_bindings_when_an_answer_changes(self):
        # Assigning resolvedIcons or bumping iconRevision on an unchanged
        # answer re-evaluates every icon binding and re-queues the same name.
        self.assertIn("changedKeys.length > 0", APPEARANCE.read_text())


if __name__ == "__main__":
    unittest.main()
