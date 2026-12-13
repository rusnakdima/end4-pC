"""Guard vertical scrolling in the cheatsheet Keybinds tab.

The tab used to pin the flickable's contentHeight to its own height, which
leaves a zero vertical scroll range, and fixed the Flow's height to the
viewport with each category as one unbreakable column. Categories taller
than the viewport (Window, Workspace) then overflowed below the fold,
clipped and unreachable by mouse wheel, touchpad or scrollbar.

The fix wraps categories left-to-right at the viewport width, lets the
Flow grow to its natural height below the fold, and reports that height
as the flickable's contentHeight so vertical scrolling covers it all --
the same pattern CheatsheetTimetable's flickable already uses.
"""

from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def read(relative_path):
    return (ROOT / relative_path).read_text()


def test_keybinds_flickable_can_scroll_vertically():
    source = read("modules/ii/cheatsheet/CheatsheetKeybinds.qml")
    assert "contentHeight: height" not in source
    assert "contentHeight: flow.implicitHeight" in source
    assert "contentWidth: width" in source


def test_keybinds_flow_wraps_at_viewport_width_not_height():
    source = read("modules/ii/cheatsheet/CheatsheetKeybinds.qml")
    assert "flow: Flow.LeftToRight" in source
    assert "width: flickable.width" in source
    assert "height: flickable.height" not in source
    assert "flow: Flow.TopToBottom" not in source


if __name__ == "__main__":
    for name, test in sorted(globals().items()):
        if name.startswith("test_") and callable(test):
            test()
            print(f"PASS {name}")
