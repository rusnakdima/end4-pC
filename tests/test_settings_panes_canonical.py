from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent.parent
PAGES = ROOT / "modules/ii/settings/pages"
SECTION_RE = re.compile(r"\bContentSection\s*\{")
TITLE_RE = re.compile(r'title:\s*(?:Translation\.tr\(\s*)?"([^"]+)"')


def titles(name):
    lines = (PAGES / name).read_text().splitlines()
    result = []
    i = 0
    while i < len(lines):
        if SECTION_RE.search(lines[i]):
            depth = 0
            j = i
            while j < len(lines):
                depth += lines[j].count("{") - lines[j].count("}")
                if depth == 0:
                    break
                j += 1
            block = "\n".join(lines[i:j+1])
            m = TITLE_RE.search(block)
            if m:
                result.append(m.group(1))
            i = j + 1
        else:
            i += 1
    return result


def test_no_duplicate_titles_in_a_pane():
    for path in sorted(PAGES.glob("*.qml")):
        found = titles(path.name)
        assert len(found) == len(set(found)), f"duplicate section in {path.name}: {found}"


def test_canonical_ownership():
    forbidden = {
        "DateTimeConfig.qml": {"Language", "Policies"},
        "PowerBatteryConfig.qml": {"Language", "Policies"},
        "MenuBarConfig.qml": {"Clock & date"},
        "BarConfig.qml": {"Utility buttons"},
        "InterfaceConfig.qml": {"Color Schemes", "Transparency", "Fonts", "Color generation",
                                "Dock", "Lock screen", "Overlay", "Region selector",
                                "On-screen display", "Wallpaper selector"},
    }
    for name, bad in forbidden.items():
        found = set(titles(name))
        assert not (found & bad), f"{name} still owns {sorted(found & bad)}"
    assert "Bar layout" in titles("BarConfig.qml"), "BarConfig is the canonical owner of Bar layout"
    assert "Clock & date" in titles("DateTimeConfig.qml")
    assert "Sound effects" in titles("SoundConfig.qml")
    assert "User agent" in titles("NetworkConfig.qml")


def test_expanded_sections_do_not_clip():
    text = (ROOT / "modules/common/widgets/ContentSection.qml").read_text()
    assert "clip: root.collapsed" in text, "expanded section content must not be clipped"


if __name__ == "__main__":
    test_no_duplicate_titles_in_a_pane()
    test_canonical_ownership()
    test_expanded_sections_do_not_clip()
    print("CANONICAL_TESTS_OK")
