"""Static regression checks for the Settings QA audit fixes.

Every test in this module is intentionally a plain function so it can be run
either directly (``python3 tests/test_settings_audit_fixes.py``) or collected
by pytest. The assertions are deliberately source-level: the fixes are QML
binding/ownership changes that must stay stable across reloads, and these
checks guard the exact contracts the hosted Qt tests rely on.
"""

from pathlib import Path
import re

ROOT = Path('/mnt/Other/THEMES/end4-pC')
PAGES = ROOT / 'modules/ii/settings/pages'
WIDGETS = ROOT / 'modules/common/widgets'


def section_blocks(name):
    """Yield each ContentSection source block for a page by brace matching."""
    lines = (PAGES / name).read_text().splitlines()
    i = 0
    while i < len(lines):
        if re.search(r'\bContentSection\s*\{', lines[i]):
            depth = 0
            j = i
            while j < len(lines):
                depth += lines[j].count('{') - lines[j].count('}')
                if depth == 0:
                    break
                j += 1
            yield '\n'.join(lines[i:j + 1])
            i = j + 1
        else:
            i += 1


# ---------------------------------------------------------------------------
# Pre-existing audit checks (kept so the module stays the single entry point)
# ---------------------------------------------------------------------------

def test_no_readonly_section_id_assignment():
    text = (PAGES / 'PowerBatteryConfig.qml').read_text()
    assert 'sectionId: "battery-style"' not in text


def test_region_selector_single_owner():
    owners = [p.name for p in PAGES.glob('*.qml')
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
    dock = (PAGES / 'DockLockConfig.qml').read_text()
    appearance = (PAGES / 'AppearanceConfig.qml').read_text()
    assert 'Config.options.dock.showTooltips' in dock
    assert 'Config.options.dock.scrollToCycleWindows' in dock
    assert 'Config.options.background.widgets.glass.enable' in appearance


def test_active_result_highlight_exposed():
    sb = (ROOT / 'modules/ii/settings/SettingsSidebarPane.qml').read_text()
    assert 'highlightedPageId' in sb


def test_duplicate_titles_are_qualified():
    owners = {}
    missing = []
    for path in PAGES.glob('*.qml'):
        lines = path.read_text().splitlines(keepends=True)
        i = 0
        while i < len(lines):
            if re.search(r'\bContentSection\s*\{', lines[i]):
                depth = 0
                j = i
                while j < len(lines):
                    depth += lines[j].count('{') - lines[j].count('}')
                    if depth == 0:
                        break
                    j += 1
                block = ''.join(lines[i:j + 1])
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
    assert not missing, 'missing icons: ' + str(missing)
    qualifiers = ('hyprland', 'niri', 'cast', 'vnc', 'badge', 'remote')
    ambiguous = {
        name: files for name, files in owners.items()
        if len(files) > 1 and not any(q in name.lower() for q in qualifiers)
    }
    assert not ambiguous, 'ambiguous duplicate titles: ' + str(ambiguous)


# ---------------------------------------------------------------------------
# CRITICAL: ConfigSwitch has no `option` property
# ---------------------------------------------------------------------------

def test_no_invalid_option_property_on_controls():
    for page in PAGES.glob('*.qml'):
        text = page.read_text()
        assert not re.search(r'^\s*option:\s*Config\.options', text, re.M), page.name


def test_invalid_option_switches_use_declarative_binding():
    cases = (
        ('AppearanceConfig.qml', 'Config.options.background.widgets.glass.enable'),
        ('DockLockConfig.qml', 'Config.options.dock.showTooltips'),
        ('DockLockConfig.qml', 'Config.options.dock.scrollToCycleWindows'),
    )
    for name, option in cases:
        text = (PAGES / name).read_text()
        assert 'checked: ' + option in text, (name, option)
        assert option + ' = checked' in text, (name, option)
        assert 'ConfigBinding {' in text, name


# ---------------------------------------------------------------------------
# HIGH
# ---------------------------------------------------------------------------

def test_about_updates_section_is_sibling_of_distro_card():
    lines = (PAGES / 'About.qml').read_text().splitlines()
    section_line = next(i for i, l in enumerate(lines)
                        if 'System updates (Arch only)' in l)
    rect_start = next(i for i, l in enumerate(lines)
                      if re.search(r'^\s*Rectangle\s*\{', l))
    depth = 0
    rect_end = None
    for i in range(rect_start, len(lines)):
        depth += lines[i].count('{') - lines[i].count('}')
        if depth == 0:
            rect_end = i
            break
    assert rect_end is not None
    assert section_line > rect_end, (
        'System updates section must be a sibling AFTER the distro card '
        'Rectangle, not nested inside it: section line %d, card ends %d'
        % (section_line + 1, rect_end + 1))


def test_general_page_is_repopulated():
    text = (PAGES / 'GeneralConfig.qml').read_text()
    for dead in ('timeOptions', 'dateFormatPresets', 'translationProc'):
        assert dead not in text, 'dead declaration still present: ' + dead
    assert re.search(r'title:\s*Translation\.tr\(', text)
    assert 'GlobalStates.openSettingsAt(' in text
    registry = (ROOT / 'services/SettingsPages.qml').read_text()
    assert 'id: "general"' in registry


def test_config_backups_is_in_the_system_nav_section():
    sb = (ROOT / 'modules/ii/settings/SettingsSidebarPane.qml').read_text()
    nav = re.search(r'navSections:\s*\[(.*?)\n    \]', sb, re.S)
    assert nav
    system = next(b for b in re.finditer(r'groups:\s*\[(.*?)\]', nav.group(1), re.S)
                  if '"system"' in b.group(1))
    assert '"config-backups"' in system.group(1), (
        'config-backups must be reachable from the System nav section')


def test_relocated_pages_declare_local_helpers():
    quick = (PAGES / 'QuickConfig.qml').read_text()
    assert 'function isUsed(' in quick
    assert 'readonly property color leftIconColor' in quick
    assert 'readonly property var barOptions: Config.options.bar' in quick
    control = (PAGES / 'ControlCenterConfig.qml').read_text()
    assert 'function isUsed(' in control
    assert 'readonly property var barOptions: Config.options.bar' in control
    network = (PAGES / 'NetworkConfig.qml').read_text()
    assert 'readonly property var networkOptions: Config.options.networking' in network


def test_bar_deeplinks_route_to_relocated_panes():
    bar = (PAGES / 'BarConfig.qml').read_text()
    fn = bar[bar.index('function openWidgetSettings'):]
    fn = fn[:fn.index('\n    }')]
    assert 'GlobalStates.openSettingsAt("quick"' in fn
    assert 'GlobalStates.openSettingsAt("control-center"' in fn


# ---------------------------------------------------------------------------
# MEDIUM
# ---------------------------------------------------------------------------

def test_highlighted_search_row_uses_secondary_container():
    sb = (ROOT / 'modules/ii/settings/SettingsSidebarPane.qml').read_text()
    assert sb.count('highlightedPageId') >= 3, (
        'both nav row colBackground bindings must check highlightedPageId')
    for binding in re.findall(r'colBackground:.*?(?=\n\s*onClicked|\n\s*contentItem)', sb, re.S):
        if 'pageData.id' in binding or 'modelData.id' in binding:
            assert 'highlightedPageId' in binding, binding
            assert 'colSecondaryContainer' in binding, binding


def test_quick_control_keys_follow_the_new_section_title():
    text = (ROOT / 'services/SettingsQuickControls.qml').read_text()
    assert '"services:Enable update checks"' not in text
    assert '"services:Check interval (mins)"' not in text
    assert '"about:System updates (Arch only)/Enable update checks"' in text
    assert '"about:System updates (Arch only)/Check interval (mins)"' in text


def test_invalid_material_symbols_are_replaced():
    dnd = [b for b in section_blocks('NotificationsConfig.qml')
           if 'Do Not Disturb' in b]
    assert dnd
    assert 'notifications_off' in dnd[0]
    assert 'notifications_none' not in dnd[0]
    wifi = (PAGES / 'WifiConfig.qml').read_text()
    assert 'bookmark_border' not in wifi
    assert 'icon: "bookmark"' in wifi


def test_cards_use_opaque_surface():
    about = (PAGES / 'About.qml').read_text()
    assert 'color: Appearance.colors.colLayer1Base' in about
    card = (WIDGETS / 'AboutCard.qml').read_text()
    assert 'cardBgColor: Appearance.colors.colLayer1Base' in card
    grouped = (WIDGETS / 'GroupedList.qml').read_text()
    assert 'bgcolor: Appearance.colors.colLayer1Base' in grouped


def test_power_battery_battery_style_is_a_cross_reference():
    text = (PAGES / 'PowerBatteryConfig.qml').read_text()
    assert 'Config.options.bar.battery.style' not in text
    assert 'GlobalStates.openSettingsAt("bar"' in text
    section = [b for b in section_blocks('PowerBatteryConfig.qml')
               if 'Battery style' in b]
    assert section
    assert 'Translation.tr(' in section[0]


def test_config_backups_popup_is_parented_to_overlay():
    text = (PAGES / 'ConfigBackupsConfig.qml').read_text()
    popup = text[text.index('Popup {'):]
    popup = popup[:popup.index('\n    }')]
    assert 'parent: Overlay.overlay' in popup


def test_plain_string_content_section_titles_are_wrapped():
    for name in ('AppearanceConfig.qml', 'DockLockConfig.qml',
                 'PowerBatteryConfig.qml'):
        for block in section_blocks(name):
            assert not re.search(r'^\s*title:\s*"', block, re.M), (
                name + ' has a plain-string ContentSection title')


def test_config_switch_does_not_overwrite_checked_binding():
    text = (WIDGETS / 'ConfigSwitch.qml').read_text()
    assert 'checked = !checked' not in text
    assert 'checkable: true' in text


def test_content_section_title_fill_width_and_elide():
    text = (WIDGETS / 'ContentSection.qml').read_text()
    title = text.index('text: root.title')
    start = text.rindex('StyledText {', 0, title)
    end = text.index('MaterialSymbol {', title)
    window = text[start:end]
    assert 'Layout.fillWidth: true' in window
    assert 'elide: Text.ElideRight' in window


# ---------------------------------------------------------------------------
# LOW (low-risk cleanups only)
# ---------------------------------------------------------------------------

def test_dead_declarations_removed():
    sb = (ROOT / 'modules/ii/settings/SettingsSidebarPane.qml').read_text()
    assert 'groupLabels' not in sb
    assert 'showGroupHeaders' not in sb
    unified = (ROOT / 'modules/ii/settings/UnifiedSettingsContent.qml').read_text()
    assert 'categoryIconsOnly' not in unified
    menu = (PAGES / 'MenuBarConfig.qml').read_text()
    assert 'dateFormatPresets' not in menu


def test_nav_icon_honours_page_rotation():
    sb = (ROOT / 'modules/ii/settings/SettingsSidebarPane.qml').read_text()
    assert 'rotation: pageData.iconRotation ?? 0' in sb


def test_fit_loaded_page_runs_synchronously():
    unified = (ROOT / 'modules/ii/settings/UnifiedSettingsContent.qml').read_text()
    assert 'root.fitLoadedPage();' in unified


ALL_TESTS = [
    test_no_readonly_section_id_assignment,
    test_region_selector_single_owner,
    test_sidebar_section_groups_contiguous,
    test_dashboard_only_settings_rehomed,
    test_active_result_highlight_exposed,
    test_duplicate_titles_are_qualified,
    test_no_invalid_option_property_on_controls,
    test_invalid_option_switches_use_declarative_binding,
    test_about_updates_section_is_sibling_of_distro_card,
    test_general_page_is_repopulated,
    test_config_backups_is_in_the_system_nav_section,
    test_relocated_pages_declare_local_helpers,
    test_bar_deeplinks_route_to_relocated_panes,
    test_highlighted_search_row_uses_secondary_container,
    test_quick_control_keys_follow_the_new_section_title,
    test_invalid_material_symbols_are_replaced,
    test_cards_use_opaque_surface,
    test_power_battery_battery_style_is_a_cross_reference,
    test_config_backups_popup_is_parented_to_overlay,
    test_plain_string_content_section_titles_are_wrapped,
    test_config_switch_does_not_overwrite_checked_binding,
    test_content_section_title_fill_width_and_elide,
    test_dead_declarations_removed,
    test_nav_icon_honours_page_rotation,
    test_fit_loaded_page_runs_synchronously,
]

if __name__ == '__main__':
    for fn in ALL_TESTS:
        fn()
        print(fn.__name__, 'OK')
    print('AUDIT_FIX_STATIC_OK')
