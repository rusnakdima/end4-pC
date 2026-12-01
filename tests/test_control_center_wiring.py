from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PAGES = ROOT / "modules" / "ii" / "settings" / "pages"
CONFIG = ROOT / "modules" / "common" / "Config.qml"
CLASSIC = ROOT / "modules" / "ii" / "sidebarRight" / "quickToggles" / "ClassicQuickPanel.qml"


def test_control_center_edits_the_active_quick_panel_list():
    """The pane must write the list the visible quick panel actually reads."""
    text = (PAGES / "ControlCenterConfig.qml").read_text()
    assert "Config.options.panelFamily" in text, "pane must detect the panel family"
    assert "Config.options.sidebar.quickToggles.style" in text, "pane must detect the ii quick style"
    assert "Config.options.sidebar.quickToggles.android" in text, "ii android target is missing"
    assert "Config.options.sidebar.quickToggles.classic" in text, "ii classic target is missing"
    assert "Config.options.waffles.actionCenter" in text, "waffle target is missing"
    assert "function activeToggleTarget" in text, "pane must resolve the active target"


def test_classic_quick_panel_renders_configured_toggles():
    config = CONFIG.read_text()
    assert 'property list<string> toggles: ["network", "bluetooth", "hotspot"' in config, (
        "classic quick toggles need a configurable default list"
    )
    panel = CLASSIC.read_text()
    assert "Config.options.sidebar.quickToggles.classic.toggles" in panel, (
        "classic panel must read the configured list"
    )
    assert "Repeater" in panel and "Loader" in panel, (
        "classic panel must render toggles from the list, not hard-coded rows"
    )
