import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TASKBAR = ROOT / "services/TaskbarApps.qml"


def qml_binding(text: str, name: str) -> str:
    match = re.search(r"property\s+list<var>\s+" + re.escape(name) + r"\s*:\s*\{", text)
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


class TaskbarAppsBindingTest(unittest.TestCase):
    def test_apps_binding_does_not_create_qml_objects(self):
        # Creating QML objects inside a property binding makes the binding
        # re-entrant: every re-evaluation (window title/appId change) creates
        # fresh delegates, invalidates the dock model and loops under load.
        body = qml_binding(TASKBAR.read_text(), "apps")
        self.assertNotIn("createObject", body)
        self.assertIn("appId: key", body)
        self.assertIn("toplevels: value.toplevels", body)
        self.assertIn("pinned: value.pinned", body)


if __name__ == "__main__":
    unittest.main()
