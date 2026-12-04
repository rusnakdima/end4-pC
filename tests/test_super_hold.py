import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "defaults/hyprland/keybinds.json"
SNIPPET = ROOT / "defaults/hyprland/keybinds-snippet.lua"
GLOBALSTATES = ROOT / "GlobalStates.qml"
WORKSPACES = ROOT / "modules/ii/bar/Workspaces.qml"

BLOCK_START = "-- >>> end4-pC tap-super launcher keybinds (managed by end4-pC)"
BLOCK_END = "-- <<< end4-pC tap-super launcher keybinds"


def tap_block(lines):
    """Return the tap-super block, without its marker lines."""
    try:
        start = next(i for i, line in enumerate(lines) if line == BLOCK_START)
        end = next(i for i, line in enumerate(lines) if line == BLOCK_END)
    except StopIteration:
        return []
    return lines[start + 1:end]


class SuperHoldTest(unittest.TestCase):
    def assert_hold_dispatches(self, lines, label):
        block = "\n".join(tap_block(lines))
        self.assertIn('quickshell:workspaceNumber"', block, label)
        self.assertIn('quickshell:workspaceNumberRelease"', block, label)
        # The release dispatch must live in the released branch, not next to
        # the tap commit only.
        pressed, _, released = block.partition("elseif state == 0")
        self.assertIn('quickshell:workspaceNumber"', pressed, label)
        self.assertIn('quickshell:workspaceNumberRelease"', released, label)

    def test_catalog_dispatches_super_hold(self):
        preamble = json.loads(CATALOG.read_text())["customPreamble"]
        self.assert_hold_dispatches(preamble, "catalog")

    def test_snippet_dispatches_super_hold(self):
        self.assert_hold_dispatches(SNIPPET.read_text().splitlines(), "snippet")

    def test_global_states_has_release_shortcut(self):
        qml = GLOBALSTATES.read_text()
        self.assertIn('name: "workspaceNumberRelease"', qml)
        block = qml.split('name: "workspaceNumberRelease"', 1)[1].split("}", 1)[0]
        self.assertIn("root.superDown = false", block)

    def test_workspaces_numbers_ignore_auto_hide_toggle(self):
        qml = WORKSPACES.read_text()
        self.assertNotIn(
            "if (!Config?.options.bar.autoHide.showWhenPressingSuper.enable)",
            qml,
        )
        self.assertIn("if (GlobalStates.superDown)", qml)


if __name__ == "__main__":
    unittest.main()
