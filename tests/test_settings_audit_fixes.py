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
    owners = {}
    missing = []
    for path in Path("modules/ii/settings/pages").glob("*.qml"):
        lines = path.read_text().splitlines(keepends=True)
        i = 0
        while i < len(lines):
            if re.search(r"\bContentSection\s*\{", lines[i]):
                depth = 0
                j = i
                while j < len(lines):
                    depth += lines[j].count("{") - lines[j].count("}")
                    if depth == 0:
                        break
                    j += 1
                block = "".join(lines[i:j + 1])
                match = re.search(r'title:\s*(?:Translation\.tr\()?"([^"]+)"', block)
                if match:
                    name = match.group(1)
                    files = owners.setdefault(name, [])
                    if path.name not in files:
                        files.append(path.name)
                    if not re.search(r'\bicon:\s*', block):
                        missing.append((path.name, name))
                i = j + 1
            else:
                i += 1
    assert not missing, "missing icons: " + str(missing)
    qualifiers = ("hyprland", "niri", "cast", "vnc", "badge", "remote")
    ambiguous = {
        name: files for name, files in owners.items()
        if len(files) > 1 and not any(q in name.lower() for q in qualifiers)
    }
    assert not ambiguous, "ambiguous duplicate titles: " + str(ambiguous)
    print("QUALIFIED_DUPLICATES_OK")


if __name__ == "__main__":
    test_duplicate_titles_are_qualified()
