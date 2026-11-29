from pathlib import Path
import re
ROOT = Path('/mnt/Other/THEMES/end4-pC')

def test_no_readonly_section_id_assignment():
    text = (ROOT / 'modules/ii/settings/pages/PowerBatteryConfig.qml').read_text()
    assert 'sectionId: "battery-style"' not in text

def test_region_selector_single_owner():
    owners = [p.name for p in (ROOT / 'modules/ii/settings/pages').glob('*.qml')
              if 'Region selector' in p.read_text()]
    assert owners == ['ToolsConfig.qml'], owners

def test_sidebar_section_groups_contiguous():
    reg = (ROOT / 'services/SettingsPages.qml').read_text()
    m = re.search(r'groups:\s*\[(.*?)\]', reg, re.S)
    assert m
    order = re.findall(r'"([^"]+)"', m.group(1))
    sb = (ROOT / 'modules/ii/settings/SettingsSidebarPane.qml').read_text()
    nav = re.search(r'navSections:\s*\[(.*?)\n    \]', sb, re.S)
    assert nav
    for block in re.finditer(r'groups:\s*\[(.*?)\]', nav.group(1), re.S):
        groups = re.findall(r'"([^"]+)"', block.group(1))
        idx = [order.index(g) for g in groups if g in order]
        assert idx == list(range(idx[0], idx[0] + len(idx))), (groups, idx)

def test_dashboard_only_settings_rehomed():
    dock = (ROOT / 'modules/ii/settings/pages/DockLockConfig.qml').read_text()
    appearance = (ROOT / 'modules/ii/settings/pages/AppearanceConfig.qml').read_text()
    assert 'Config.options.dock.showTooltips' in dock
    assert 'Config.options.dock.scrollToCycleWindows' in dock
    assert 'Config.options.background.widgets.glass.enable' in appearance

def test_active_result_highlight_exposed():
    sb = (ROOT / 'modules/ii/settings/SettingsSidebarPane.qml').read_text()
    assert 'highlightedPageId' in sb

if __name__ == '__main__':
    for fn in [test_no_readonly_section_id_assignment, test_region_selector_single_owner,
               test_sidebar_section_groups_contiguous, test_dashboard_only_settings_rehomed,
               test_active_result_highlight_exposed]:
        fn()
        print(fn.__name__, 'OK')
    print('AUDIT_FIX_STATIC_OK')


def test_duplicate_titles_are_qualified():
    import re
    from pathlib import Path
    pages = Path("modules/ii/settings/pages")
    owners = {}
    missing_icon = []
    for path in sorted(pages.glob("*.qml")):
        text = path.read_text()
        for line in text.splitlines():
            if re.search(r"ContentSection\s*\{", line):
                start = text.index(line)
                chunk = text[start:start + 500]
                title = re.search(r"title:\s*(?:Translation\.tr\()?\"([^\"]+)\"", chunk)
                icon = re.search(r"icon:\s*(?:Translation\.tr\()?\"([^\"]+)\"", chunk)
                if title:
                    owners.setdefault(title.group(1), []).append(path.name)
                if not icon:
                    missing_icon.append(path.name)
    assert not missing_icon, "ContentSection blocks without icon: " + str(missing_icon)
    qualifiers = ("hyprland", "niri", "cast", "vnc", "badge", "remote")
    ambiguous = {
        title: files for title, files in owners.items()
        if len(files) > 1 and not any(q in title.lower() for q in qualifiers)
    }
    assert not ambiguous, "ambiguous duplicate titles: " + str(ambiguous)
    print("QUALIFIED_DUPLICATES_OK")
