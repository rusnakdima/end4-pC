"""Static regression checks for the Settings QA audit fixes.

Every test in this module is intentionally a plain function so it can be run
either directly (``python3 tests/test_settings_audit_fixes.py``) or collected
by pytest. The assertions are deliberately source-level: the fixes are QML
binding/ownership changes that must stay stable across reloads, and these
checks guard the exact contracts the hosted Qt tests rely on.
"""

from pathlib import Path
import re
import unittest

ROOT = Path('/mnt/Other/THEMES/end4-pC')
PAGES = ROOT / 'modules/ii/settings/pages'
WIDGETS = ROOT / 'modules/common/widgets'

# Every source that contributes user-visible settings titles. Each locale
# catalog must carry every string these sources wrap in Translation.tr /
# QT_TR_NOOP; missing keys silently fall back to English.
SETTINGS_TRANSLATION_SOURCES = [
    ROOT / 'services/SettingsPages.qml',
    ROOT / 'services/SettingsQuickControls.qml',
    ROOT / 'services/SettingsSearchIndex.qml',
    ROOT / 'modules/ii/settings/SettingsSidebarPane.qml',
    ROOT / 'modules/ii/settings/DashboardSettingsCatalog.qml',
    PAGES / 'ControlCenterConfig.qml',
    PAGES / 'QuickConfig.qml',
    PAGES / 'ToolsConfig.qml',
    PAGES / 'BarConfig.qml',
    PAGES / 'ConfigBackupsConfig.qml',
    PAGES / 'About.qml',
    PAGES / 'PowerBatteryConfig.qml',
    PAGES / 'NotificationsConfig.qml',
    PAGES / 'AppearanceConfig.qml',
    PAGES / 'DockLockConfig.qml',
]
LOCALE_FILES = sorted((ROOT / 'translations').glob('*.json'))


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


def test_config_backups_is_in_the_account_nav_section():
    sb = (ROOT / 'modules/ii/settings/SettingsSidebarPane.qml').read_text()
    nav = re.search(r'navSections:\s*\[(.*?)\n    \]', sb, re.S)
    assert nav
    account = next(b for b in re.finditer(r'groups:\s*\[(.*?)\]', nav.group(1), re.S)
                   if '"profile"' in b.group(1))
    assert '"config-backups"' in account.group(1), (
        'config-backups must be reachable from the Account nav section')


def test_relocated_pages_declare_local_helpers():
    quick = (PAGES / 'QuickConfig.qml').read_text()
    assert 'function isUsed(' in quick
    assert 'readonly property color leftIconColor' in quick
    assert 'readonly property var barOptions: Config.options.bar' in quick
    assert 'function setSidebarToggleEnabled(' not in quick, 'dead quick-toggle helper'
    assert 'function moveSidebarToggle(' not in quick, 'dead quick-toggle helper'
    control = (PAGES / 'ControlCenterConfig.qml').read_text()
    # Control Center owns only its own settings; the bar helper declarations
    # were unused there and must not survive the relocation.
    for dead in ('barOptions', 'usedWidgets', 'function isUsed('):
        assert dead not in control, 'Control Center still declares ' + dead
    tools = (PAGES / 'ToolsConfig.qml').read_text()
    assert 'function isUsed(' in tools
    assert 'readonly property var barOptions: Config.options.bar' in tools
    network = (PAGES / 'NetworkConfig.qml').read_text()
    assert 'readonly property var networkOptions: Config.options.networking' in network


def test_bar_deeplinks_route_to_relocated_panes():
    bar = (PAGES / 'BarConfig.qml').read_text()
    fn = bar[bar.index('function openWidgetSettings'):]
    fn = fn[:fn.index('\n    }')]
    assert 'GlobalStates.openSettingsAt("quick"' in fn
    # Utility buttons were relocated to Tools, not Control Center.
    assert 'GlobalStates.openSettingsAt("tools"' in fn
    assert 'GlobalStates.openSettingsAt("control-center"' not in fn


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


def test_nav_hover_uses_tertiary_container_only_when_not_selected():
    sb = (ROOT / 'modules/ii/settings/SettingsSidebarPane.qml').read_text()
    hover_bindings = re.findall(
        r'colBackgroundHover:.*?(?=\n\s*onClicked|\n\s*contentItem)', sb, re.S)
    assert len(hover_bindings) == 2, (
        'both nav row buttons must define a hover background')
    for binding in hover_bindings:
        assert 'selectedPageId' in binding, binding
        assert 'highlightedPageId' in binding, binding
        assert 'Appearance.colors.colTertiaryContainer' in binding, binding


def test_quick_control_keys_follow_the_new_section_title():
    text = (ROOT / 'services/SettingsQuickControls.qml').read_text()
    assert '"services:Enable update checks"' not in text
    assert '"services:Check interval (mins)"' not in text
    assert '"about:System updates (Arch only)/Enable update checks"' in text
    assert '"about:System updates (Arch only)/Check interval (mins)"' in text


def test_notification_timeout_is_edited_in_seconds_and_stored_in_ms():
    """The popup minimum is a user-facing seconds spinbox over a ms config leaf."""
    page = (PAGES / 'NotificationsConfig.qml').read_text()
    assert 'Translation.tr("Minimum display time (seconds)")' in page
    assert 'Math.round(Config.options.notifications.timeout / 1000)' in page
    assert 'Math.round(value * 1000)' in page
    assert 'Config.options.notifications.timeout = next' in page
    assert 'onValueModified:' in page

    # The service must apply that minimum to every popup, not just to
    # notifications whose sender left the expiry unset.
    service = (ROOT / 'services/Notifications.qml').read_text()
    assert 'NotificationUtils.popupInterval(' in service
    assert 'Config?.options.notifications.timeout ?? 7000' in service

    # One canonical editor: the overview controls used to hold stale copies.
    for name in ('services/SettingsQuickControls.qml',
                 'modules/ii/settings/DashboardSettingsCatalog.qml'):
        assert 'notifications.timeout' not in (ROOT / name).read_text(), name


def test_invalid_material_symbols_are_replaced():
    dnd = [b for b in section_blocks('NotificationsConfig.qml')
           if 'Do Not Disturb' in b]
    assert dnd
    assert 'notifications_off' in dnd[0]
    assert 'notifications_none' not in dnd[0]
    wifi = (PAGES / 'WifiConfig.qml').read_text()
    assert 'bookmark_border' not in wifi
    assert 'icon: "bookmark"' in wifi


def test_cards_use_semantic_surface():
    about = (PAGES / 'About.qml').read_text()
    assert 'color: Appearance.colors.colSurfacePane' in about
    card = (WIDGETS / 'AboutCard.qml').read_text()
    assert 'cardBgColor: Appearance.colors.colSurfaceCard' in card
    grouped = (WIDGETS / 'GroupedList.qml').read_text()
    assert 'bgcolor: Appearance.colors.colSurfaceCard' in grouped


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


# ---------------------------------------------------------------------------
# IMPORTANT I-1: quick-control catalog keys follow the owning page id
# ---------------------------------------------------------------------------

def catalog_keys(text):
    """Return (prefix, label) for every searchable quick-control catalog key."""
    return re.findall(r'^\s*"([a-z-]+):([^"]+)":', text, re.M)


def test_quick_control_prefixes_resolve_to_registered_pages():
    quick = (ROOT / 'services/SettingsQuickControls.qml').read_text()
    registry = (ROOT / 'services/SettingsPages.qml').read_text()
    page_ids = set(re.findall(r'\{ id: "([a-z-]+)"', registry))
    prefixes = {prefix for prefix, _ in catalog_keys(quick)}
    # `hyprland:` keys predate the compositor pane split and are tracked by a
    # separate audit; they are the only prefix deliberately outside the
    # registry. Every other prefix must be a real SettingsPages.byId() id.
    legacy_prefixes = {'hyprland'}
    unresolved = sorted(prefixes - page_ids - legacy_prefixes)
    assert not unresolved, 'unregistered catalog prefixes: ' + str(unresolved)
    relocated = {'tools', 'date-time', 'power-battery',
                 'sound', 'privacy-security'}
    assert relocated <= prefixes, 'missing relocated prefixes: ' + str(sorted(relocated - prefixes))


def test_no_stale_relocated_quick_control_keys():
    quick = (ROOT / 'services/SettingsQuickControls.qml').read_text()
    keys = [prefix + ':' + label for prefix, label in catalog_keys(quick)]
    assert 'general' not in {prefix for prefix, _ in catalog_keys(quick)}, (
        'General is a landing page; its controls must live on their owning panes')
    for stale in (
        'interface:Region selector (screen snipping/Google Lens)/Windows',
        'interface:Region selector (screen snipping/Google Lens)/Layers',
        'interface:Region selector (screen snipping/Google Lens)/Content',
        'interface:Show aim lines', 'interface:Stroke width', 'interface:Padding',
        'bar:Screen snip', 'bar:Color picker', 'bar:Keyboard toggle',
        'bar:Mic toggle', 'bar:Dark/Light toggle', 'bar:Performance Profile',
        'bar:Record Screen', 'bar:Speech to Text', 'bar:Wallpapers Toggle',
        'control-center:Screen snip', 'control-center:Color picker',
        'control-center:Keyboard toggle', 'control-center:Mic toggle',
        'control-center:Dark/Light toggle', 'control-center:Performance Profile',
        'control-center:Record Screen', 'control-center:Speech to Text',
        'control-center:Wallpapers Toggle',
    ):
        assert stale not in keys, 'stale quick-control key: ' + stale
    for fresh in (
        'tools:Region selector (screen snipping/Google Lens)/Windows',
        'tools:Screen snip', 'tools:Color picker', 'tools:Keyboard toggle',
        'tools:Mic toggle', 'tools:Dark/Light toggle',
        'tools:Performance Profile', 'tools:Record Screen',
        'tools:Speech to Text', 'tools:Wallpapers Toggle',
        'date-time:Format',
        'power-battery:Automatic suspend', 'sound:Earbang protection',
        'privacy-security:Hide clipboard images copied from sussy sources',
    ):
        assert fresh in keys, 'missing relocated quick-control key: ' + fresh
    # The two update keys renamed in the previous audit stay on About.
    assert '"about:System updates (Arch only)/Enable update checks"' in quick
    assert '"about:System updates (Arch only)/Check interval (mins)"' in quick


def test_dashboard_utility_cards_use_tools_keys():
    """Utility buttons moved to Tools; both catalogs must agree on the key."""
    quick = (ROOT / 'services/SettingsQuickControls.qml').read_text()
    catalog = (ROOT / 'modules/ii/settings/DashboardSettingsCatalog.qml').read_text()
    quick_keys = {prefix + ':' + label for prefix, label in catalog_keys(quick)}
    labels = (
        'Screen snip', 'Color picker', 'Keyboard toggle', 'Mic toggle',
        'Dark/Light toggle', 'Performance Profile', 'Record Screen',
        'Speech to Text', 'Wallpapers Toggle',
    )
    for label in labels:
        fresh = 'tools:' + label
        assert fresh in quick_keys, 'missing quick-control key: ' + fresh
        assert '"%s"' % fresh in catalog, 'missing dashboard card key: ' + fresh
        assert '"bar:%s"' % label not in catalog
        assert '"control-center:%s"' % label not in catalog


def test_bar_layout_section_binds_real_config():
    bar = (PAGES / 'BarConfig.qml').read_text()
    assert 'layouts.current' not in bar, 'bar.layouts.current does not exist'
    assert 'layouts.available' not in bar, 'bar.layouts.available does not exist'
    sections = [b for b in section_blocks('BarConfig.qml') if 'Bar layout' in b]
    assert len(sections) == 1, sections
    section = sections[0]
    for lane in ('leftLayout', 'middleLayout', 'rightLayout'):
        assert 'barOptions.layouts.' + lane in bar, 'bar layout never writes ' + lane
    assert 'function currentBarLayoutPreset()' in bar
    assert 'function applyBarLayoutPreset(' in bar
    assert 'currentBarLayoutPreset()' in section
    assert 'applyBarLayoutPreset(newValue)' in section


def test_bar_element_management_lives_only_in_the_layout_editor():
    """The Bar pane has one element-management block: the drag-and-drop editor."""
    bar = (PAGES / 'BarConfig.qml').read_text()
    assert 'title: Translation.tr("Bar elements")' not in bar, \
        'the redundant toggle block must not duplicate the layout editor'
    assert 'function toggleWidget(' not in bar, 'dead per-widget toggle helper'
    assert 'title: Translation.tr("Bar layout")' in bar
    assert bar.count('LayoutSection {') == 3, 'the editor owns the three lanes'
    for widget in ('resources', 'workspaces', 'systemIcons', 'utilButtons',
                   'powerButton', 'avatar', 'media'):
        assert '{ id: "%s"' % widget in bar, 'widget missing from the editor catalog: ' + widget


def test_bar_layout_editor_restored():
    """The bar layout must be editable, not just selectable from presets."""
    bar = (PAGES / 'BarConfig.qml').read_text()
    assert bar.count('LayoutSection {') == 3, 'expected three editable bar layout lanes'
    for lane in ('leftLayout', 'middleLayout', 'rightLayout'):
        assert 'layout: barOptions.layouts.' + lane in bar, 'lane not bound: ' + lane
    assert bar.count('onWidgetContextRequested: id => page.openWidgetSettings(id)') == 3, \
        'widget chips must open their own settings'


def test_restored_option_controls_are_owned_once():
    """Options that had no GUI after the redesign get exactly one owner."""
    # (owner page, human-readable key, exact binding strings accepted)
    pairs = (
        ('SpotlightConfig.qml', 'cheatsheet.superKey', ('Config.options.cheatsheet.superKey',)),
        ('SpotlightConfig.qml', 'fontSize.' + 'key', ('Config.options.cheatsheet.fontSize.key',)),
        ('SpotlightConfig.qml', 'fontSize.comment', ('Config.options.cheatsheet.fontSize.comment',)),
        ('SpotlightConfig.qml', 'search.prefix.math', ('searchOptions.prefix.math', 'Config.options.search.prefix.math')),
        ('ServicesConfig.qml', 'bar.weather.enableGPS', ('Config.options.bar.weather.enableGPS',)),
        ('BarConfig.qml', 'bar.workspaces.monochromeIcons', ('barOptions.workspaces.monochromeIcons', 'Config.options.bar.workspaces.monochromeIcons')),
    )
    texts = {path.name: path.read_text() for path in PAGES.glob('*.qml')}
    for page_file, key, bindings in pairs:
        owners = [name for name, text in texts.items() if any(b in text for b in bindings)]
        assert owners == [page_file], 'key %s owned by %s, expected %s' % (key, owners, page_file)


def test_unified_settings_empty_pane_offers_navigation():
    """A compact window with no open pane shows guidance instead of blank space."""
    shell = (ROOT / 'modules/ii/settings/UnifiedSettingsContent.qml').read_text()
    assert 'root.selectedPageId === ""' in shell
    assert 'Translation.tr("Select a pane")' in shell
    assert 'Translation.tr("Open navigation")' in shell
    assert 'root.userSidebarOpen = true' in shell
    assert 'Layout.fillHeight: true' in shell


def test_unified_settings_toolbar_has_sidebar_toggle():
    """The top toolbar must let the user show/hide the sidebar."""
    shell = (ROOT / 'modules/ii/settings/UnifiedSettingsContent.qml').read_text()
    assert 'left_panel_close' in shell and 'left_panel_open' in shell
    assert 'root.toggleSidebar()' in shell


def test_unified_settings_toolbar_has_collapse_expand_all():
    """The Settings window restores the collapse/expand all toolbar actions."""
    shell = (ROOT / 'modules/ii/settings/UnifiedSettingsContent.qml').read_text()
    assert 'text: "unfold_less"' in shell
    assert 'text: "unfold_more"' in shell
    assert 'root.setPageSectionsCollapsed(true)' in shell
    assert 'root.setPageSectionsCollapsed(false)' in shell
    assert 'Translation.tr("Collapse all")' in shell
    assert 'Translation.tr("Expand all")' in shell


def test_app_theming_controls_are_not_duplicated_in_settings():
    """App theming is managed from the right panel, not twice in Settings."""
    appearance = (PAGES / 'AppearanceConfig.qml').read_text()
    assert 'title: Translation.tr("App theming")' not in appearance
    assert 'appTheming.' not in appearance
    service = (ROOT / 'services/SystemTheming.qml').read_text()
    assert 'function applyAppTheming(' not in service
    assert 'function redetectThemes(' not in service


def test_dock_active_apps_has_a_real_layout_size():
    """Unpinned running apps must get width from their layout, not a circular anchor."""
    text = (ROOT / 'modules/ii/dock/DockActiveApps.qml').read_text()
    types = re.findall(r'^\s*([A-Z]\w+)\s*\{', text, re.M)
    assert types and types[0] == 'GridLayout', \
        'DockActiveApps root must be a GridLayout that derives its own implicit size: %s' % types[:3]
    assert 'model: root.activeUnpinned' in text
    assert 'anchors.fill: parent' not in text, \
        'an inner layout anchored to parent collapses the unpinned app row'


def test_dock_buttons_have_a_slot_sized_width():
    """Horizontal dock buttons must be a full slot wide, not height minus insets.

    DockAppButton's content (DockAppIcon) has no implicit height, so subtracting
    the insets from RippleButton's 30px minimum height collapses unpinned
    running apps to a 4px sliver in the dock's GridLayout.
    """
    text = (ROOT / 'modules/common/widgets/DockButton.qml').read_text()
    match = re.search(r'readonly property real naturalWidth:(.*?)\n\s*implicitWidth:', text, re.S)
    assert match, 'DockButton must define naturalWidth from explicit dock metrics'
    body = match.group(1)
    assert 'implicitHeight - topInset - bottomInset' not in body, \
        'a content item without an implicit height collapses horizontal dock buttons'
    assert 'DockStyle.buttonSize' in body, \
        'horizontal dock buttons must use the same slot width as pinned apps'


def test_all_settings_catalog_owns_options_once():
    """The advanced pane owns uncatalogued options and never exposes internals."""
    catalog = (ROOT / 'services/ConfigOptionCatalog.qml').read_text()
    paths = re.findall(r'path:\s*"([^"]+)"', catalog)
    assert len(paths) >= 15, 'expected a useful advanced-option catalog'
    hidden_match = re.search(r'hiddenPaths:\s*\[(.*?)\]', catalog, re.S)
    assert hidden_match
    hidden = re.findall(r'"([^"]+)"', hidden_match.group(1))
    texts = {path.name: path.read_text() for path in PAGES.glob('*.qml')}
    for option in paths:
        owners = [name for name, text in texts.items() if option in text]
        assert owners == ['AllSettingsConfig.qml'], \
            'catalog option %s owned by %s' % (option, owners)
    for internal in hidden:
        assert not any(internal in text for text in texts.values()), \
            'internal key leaked into a Settings pane: ' + internal


def qml_block_containing(text, needle):
    idx = text.index(needle)
    starts = [i for i, char in enumerate(text[:idx]) if char == '{']
    for start in reversed(starts):
        depth = 0
        for j in range(start, len(text)):
            if text[j] == '{':
                depth += 1
            elif text[j] == '}':
                depth -= 1
                if depth == 0:
                    if j > idx:
                        return text[start:j + 1]
                    break
    return ''


def test_catalog_options_have_controls_and_matching_defaults():
    """Catalog metadata is enforced: every path renders once with its default."""
    catalog = (ROOT / 'services/ConfigOptionCatalog.qml').read_text()
    page = (PAGES / 'AllSettingsConfig.qml').read_text()
    config = (ROOT / 'modules/common/Config.qml').read_text()
    for path in re.findall(r'path:\s*"([^"]+)"', catalog):
        assert path in page, 'catalog option has no control in the all-settings pane: ' + path
    match = re.search(r'defaults:\s*\(\{(.*?)\}\)', catalog, re.S)
    assert match
    for path, raw in re.findall(r'"([^"]+)"\s*:\s*(true|false|\d+(?:\.\d+)?|"[^"]+")', match.group(1)):
        leaf = path.split('.')[-1]
        prop_type = 'bool' if raw in ('true', 'false') else (
            'string' if raw.startswith('"') else ('real' if '.' in raw else 'int'))
        assert re.search(r'property\s+%s\s+%s:\s*%s' % (prop_type, leaf, re.escape(raw)), config), \
            'catalog default for %s does not match Config.qml: %s' % (path, raw)


def test_hosted_nav_test_matches_registry():
    """The hosted nav test must assert the same section order as the registry."""
    hosted = (ROOT / 'tests/shell-tests/tst_unified_settings.qml').read_text()
    match = re.search(r'JSON\.stringify\(ids\),\s*JSON\.stringify\(\[(.*?)\]\)', hosted, re.S)
    assert match, 'hosted nav test no longer pins a section order'
    ids = re.findall(r'"([^"]+)"', match.group(1))
    assert ids == [section for section, _ in EXPECTED_NAV_SECTIONS], ids
    assert '"shell-dock"' in hosted, 'hosted test must know about the new section'


def test_all_settings_reset_backs_up_first():
    """Bulk reset of advanced options is backed up before writing defaults."""
    catalog = (ROOT / 'services/ConfigOptionCatalog.qml').read_text()
    match = re.search(r'defaults:\s*\(\{(.*?)\}\)', catalog, re.S)
    assert match, 'catalog must declare defaults for every advanced option'
    defaults = re.findall(r'"([^"]+)"\s*:', match.group(1))
    assert len(defaults) >= 15, 'every catalog path needs a default'
    page = (PAGES / 'AllSettingsConfig.qml').read_text()
    assert 'ConfigBackups.exportBackupThen(' in page, 'reset must wait for the backup process'
    assert 'Config.setNestedValue(' in page
    assert page.index('ConfigBackups.exportBackupThen(') < page.index('Config.setNestedValue('), \
        'backup must happen before any default is written'
    service = (ROOT / 'services/ConfigBackups.qml').read_text()
    assert 'Process {' in service and 'onExited' in service
    assert 'function exportBackupThen(' in service
    assert 'backupFailed(' in service, 'a failed backup must be reported, not silently ignored'


def test_network_management_stays_in_settings():
    """Quick-panel network details open Settings panes, not external apps."""
    wifi = (ROOT / 'modules/ii/sidebarRight/wifiNetworks/WifiDialog.qml').read_text()
    bluetooth = (ROOT / 'modules/ii/sidebarRight/bluetoothDevices/BluetoothDialog.qml').read_text()
    network = (PAGES / 'NetworkConfig.qml').read_text()
    assert 'GlobalStates.openSettingsAt("wifi"' in wifi
    assert 'GlobalStates.openSettingsAt("bluetooth"' in bluetooth
    assert 'Quickshell.execDetached' not in wifi
    assert 'Quickshell.execDetached' not in bluetooth
    assert 'nm-connection-editor' not in network
    assert 'advanced connection profiles are not available' in network, \
        'the removed editor capability must be stated honestly in the pane'


def test_toggle_rows_use_specific_valid_icons():
    valid = {
        line.strip() for line in
        (ROOT / 'tests/material-symbols-rounded.txt').read_text().splitlines()
        if line.strip()
    }
    registry = (ROOT / 'services/SettingsPages.qml').read_text()
    services = next(line for line in registry.splitlines() if 'id: "services"' in line)
    match = re.search(r'icon: "([^"]+)"', services)
    assert match and match.group(1) != 'settings', 'AI & services needs a specific icon'
    assert match.group(1) in valid, match.group(1)

    cases = {
        'ControlCenterConfig.qml': ('actionToggleIcon', (
            'wifi', 'bluetooth', 'graphic_eq', 'speed', 'coffee', 'bedtime',
            'dark_mode', 'brightness_7', 'cloud', 'mic', 'music_note',
            'notifications', 'keyboard', 'sports_esports',
            'screenshot_region', 'colorize',
        )),
    }
    for name, (helper, icons) in cases.items():
        text = (PAGES / name).read_text()
        assert 'buttonIcon: "bolt"' not in text, name + ' still uses a generic icon'
        assert 'text: modelData' not in text, name + ' still shows raw toggle IDs'
        assert 'function ' + helper + '(' in text, name + ' needs an icon mapping'
        for icon in icons:
            assert icon in valid, name + ' uses unvalidated icon ' + icon
            assert '"%s"' % icon in text, name + ' does not map to ' + icon


def test_new_settings_titles_have_translation_keys():
    """Every settings title must be present in *every* locale catalog."""
    import json
    required = set()
    for source in SETTINGS_TRANSLATION_SOURCES:
        for match in re.finditer(
            r'(?:Translation\.tr|QT_TR_NOOP)\(\s*"([^"]+)"', source.read_text()
        ):
            required.add(match.group(1))
    assert LOCALE_FILES, 'no locale catalogs found'
    for locale in LOCALE_FILES:
        translations = json.loads(locale.read_text())
        missing = sorted(title for title in required if title not in translations)
        assert not missing, 'missing %s translation keys: %s' % (locale.name, missing)


# ---------------------------------------------------------------------------
# MINOR M-1..M-4
# ---------------------------------------------------------------------------

def test_ripple_button_paints_button_icon():
    text = (WIDGETS / 'RippleButton.qml').read_text()
    assert 'property string buttonIcon' in text, 'RippleButton must expose buttonIcon'
    assert 'contentItem: RowLayout' in text
    assert 'OptionalMaterialSymbol' in text
    assert 'icon: root.buttonIcon' in text


def test_settings_buttons_use_button_icon_instead_of_icon_name():
    callers = ('GeneralConfig.qml', 'ConfigBackupsConfig.qml', 'NetworkConfig.qml',
               'NotificationsConfig.qml', 'PowerBatteryConfig.qml', 'BarConfig.qml',
               'SpotlightConfig.qml', 'InterfaceConfig.qml')
    for name in callers:
        text = (PAGES / name).read_text()
        assert 'icon.name:' not in text, name + ' still assigns the unpainted icon.name'
    general = (PAGES / 'GeneralConfig.qml').read_text()
    assert general.count('buttonIcon:') == 5, 'all five General landing buttons need an icon'


def test_narrow_loader_ignores_overlay_sidebar_width():
    unified = (ROOT / 'modules/ii/settings/UnifiedSettingsContent.qml').read_text()
    assert 'const rail = root.narrow ? 0 : sidebarShell.width' in unified
    assert 'readonly property int rail: root.narrow ? 0 : sidebarShell.width' in unified
    assert 'Layout.preferredWidth: Math.max(0, root.width - 24 - rail)' in unified
    assert 'Layout.maximumWidth: Math.max(0, root.width - 24 - rail)' in unified
    assert 'width: availableWidth()' in unified
    assert 'loader.item.baseWidth = Math.max(0, contentPane.width - 40);' in unified


def test_search_navigation_scrolls_highlighted_row_into_view():
    sb = (ROOT / 'modules/ii/settings/SettingsSidebarPane.qml').read_text()
    fn = sb[sb.index('function moveSelection'):]
    fn = fn[:fn.index('\n    }')]
    assert 'ensureResultVisible' in fn, 'moveSelection must scroll the highlighted row into view'
    assert 'paneFlickable.contentY' in sb
    assert 'objectName: "settingsNavRow-" + pageData.id' in sb
    assert 'objectName: "settingsNavChild-" + modelData.id' in sb
    # A flat rowStride cannot model 42px parents, 38px children, spacing and
    # section headers: it clips the highlighted row. Geometry must come from
    # the actual settingsNavRow-*/settingsNavChild-* delegate.
    geometry = sb[sb.index('function navRowGeometry'):sb.index('function moveSelection')]
    assert 'rowStride' not in geometry, 'ensureResultVisible must not assume a flat row stride'
    assert 'settingsNavRow-' in geometry or 'settingsNavChild-' in geometry, (
        'ensureResultVisible must locate the highlighted delegate by objectName')
    assert 'height' in geometry and 'paneColumn' in geometry, (
        'ensureResultVisible must measure the delegate height, not guess its y')
    # Search Enter/Up/Down/Esc wiring must remain intact.
    assert 'onAccepted: root.acceptCurrentResult()' in sb
    assert 'root.moveSelection(1)' in sb and 'root.moveSelection(-1)' in sb
    assert 'event.key === Qt.Key_Escape && text !== ""' in sb


def test_config_backups_preset_gallery_url():
    text = (PAGES / 'ConfigBackupsConfig.qml').read_text()
    assert '"https://github.com/pctrade/end4-pCpresets"' in text, (
        'the preset gallery URL must point at the pctrade organisation')
    assert 'https://github.com/end4-pCpresets"' not in text, (
        'the malformed preset gallery URL is still present')


def test_quick_control_literal_lookups_resolve():
    """Every literal SettingsQuickControls.controls[...] lookup must resolve.

    A rename in the quick-control catalog silently turns an unguarded literal
    lookup into a null dereference; cross-check every literal against the
    catalog so no page can keep reading a stale ownership key.
    """
    quick = (ROOT / 'services/SettingsQuickControls.qml').read_text()
    keys = {prefix + ':' + label for prefix, label in catalog_keys(quick)}
    unresolved = []
    for path in sorted(ROOT.rglob('*.qml')):
        if '.worktrees' in path.parts or '.git' in path.parts:
            continue
        for key in re.findall(
            r'SettingsQuickControls\.controls\[\s*"([^"]+)"\s*\]', path.read_text()
        ):
            if key not in keys:
                unresolved.append((str(path.relative_to(ROOT)), key))
    assert not unresolved, 'unresolved literal quick-control lookups: ' + str(unresolved)


def test_dashboard_time_card_controls_are_null_guarded():
    text = (ROOT / 'modules/ii/settings/DashboardTimeCard.qml').read_text()
    for label in ('Format', 'Second precision', 'Show date'):
        assert '"date-time:' + label + '"' in text, 'stale key for ' + label
        assert '"general:' + label + '"' not in text, 'general:* key survived for ' + label
    for control in ('formatControl', 'secondsControl', 'dateControl'):
        assert control + '?.get()' in text, control + ' is not null-guarded'
    assert 'String(formatControl?.get() ?? "")' in text


def test_dashboard_card_control_keys_resolve():
    """Every Dashboard card controlKey resolves to a real control.

    Card keys are resolved as ``override ?? SettingsQuickControls.controls[key]``
    where override comes from the catalog's own custom/hyprControls maps.
    Widget-type cards (layout editor, weather map, webapps, …) are rendered by
    dedicated components and do not use a controlKey lookup.
    """
    quick = (ROOT / 'services/SettingsQuickControls.qml').read_text()
    catalog = (ROOT / 'modules/ii/settings/DashboardSettingsCatalog.qml').read_text()
    quick_keys = {prefix + ':' + label for prefix, label in catalog_keys(quick)}
    override_keys = set(re.findall(r'^\s*"([^"]+)":\s*', catalog, re.M))
    widget_types = {
        'barlayout', 'iconpicker', 'collagelayouts', 'widgets',
        'timepreview', 'webapps', 'weathermap',
    }
    unresolved = []
    for line in catalog.splitlines():
        key_match = re.search(r'\bkey:\s*"([^"]+)"', line)
        if not key_match:
            continue
        type_match = re.search(r'\btype:\s*"([^"]+)"', line)
        card_type = type_match.group(1) if type_match else ''
        if card_type in widget_types:
            continue
        key = key_match.group(1)
        if key not in quick_keys and key not in override_keys:
            unresolved.append((card_type, key))
    assert not unresolved, 'unresolved dashboard card keys: ' + str(unresolved)

    # Explicitly pin the sixteen keys relocated off the stale general/services
    # prefixes to their actual owning-page prefixes in the quick-control
    # singleton (verified against services/SettingsQuickControls.qml).
    relocations = {
        'general:Format': 'date-time:Format',
        'general:Second precision': 'date-time:Second precision',
        'general:Show date': 'date-time:Show date',
        'general:Low warning': 'power-battery:Low warning',
        'general:Critical warning': 'power-battery:Critical warning',
        'general:Full warning': 'power-battery:Full warning',
        'general:Automatic suspend': 'power-battery:Automatic suspend',
        'general:Earbang protection': 'sound:Earbang protection',
        'general:Max allowed increase': 'sound:Max allowed increase',
        'general:Volume limit': 'sound:Volume limit',
        'general:Sounds/Battery': 'sound:Sounds/Battery',
        'general:Sounds/Pomodoro': 'sound:Sounds/Pomodoro',
        'general:Hide clipboard images copied from sussy sources':
            'privacy-security:Hide clipboard images copied from sussy sources',
        'general:Hide sussy/anime wallpapers':
            'privacy-security:Hide sussy/anime wallpapers',
        'services:Enable update checks':
            'about:System updates (Arch only)/Enable update checks',
        'services:Check interval (mins)':
            'about:System updates (Arch only)/Check interval (mins)',
    }
    for stale, fresh in relocations.items():
        assert '"' + stale + '"' not in catalog, 'stale dashboard card key: ' + stale
        assert '"' + fresh + '"' in catalog, 'missing dashboard card key: ' + fresh
        assert fresh in quick_keys, 'key is not in the quick-control catalog: ' + fresh


def test_power_battery_dead_declarations_are_removed():
    text = (PAGES / 'PowerBatteryConfig.qml').read_text()
    for dead in ('timeOptions', 'dateFormatPresets', 'translationProc'):
        assert dead not in text, 'dead declaration still present: ' + dead


# ---------------------------------------------------------------------------
# Screenshot QA: rendering class, relocation and predictable navigation
# ---------------------------------------------------------------------------

EXPECTED_GROUPS = [
    "profile", "config-backups",
    "connectivity", "network",
    "appearance", "displays", "shell-dock", "spotlight",
    "desktop",
    "advanced", "general", "system", "keyboard",
    "about",
]

EXPECTED_NAV_SECTIONS = [
    ("account", ["profile", "config-backups"]),
    ("connectivity", ["connectivity", "network"]),
    ("appearance", ["appearance", "displays"]),
    ("shell-dock", ["shell-dock", "spotlight"]),
    ("desktop", ["desktop"]),
    ("system", ["advanced", "general", "system", "keyboard"]),
    ("about", ["about"]),
]

INVALID_MATERIAL_SYMBOLS = {"notifications_none", "bookmark_border"}


def nav_sections(text):
    """Parse the ordered (id, groups) pairs from navSections."""
    match = re.search(r'navSections:\s*\[(.*?)\n    \]', text, re.S)
    assert match, 'navSections not found'
    result = []
    for block in re.finditer(
        r'\{\s*id:\s*"([^"]+)",\s*title:\s*QT_TR_NOOP\("[^"]+"\),\s*groups:\s*\[([^\]]*)\]\s*\}',
        match.group(1), re.S
    ):
        result.append((block.group(1), re.findall(r'"([^"]+)"', block.group(2))))
    return result


def page_titles(name):
    """Return every ContentSection title declared by a page."""
    result = []
    for block in section_blocks(name):
        match = re.search(r'title:\s*(?:Translation\.tr\(\s*)?"([^"]+)"', block)
        if match:
            result.append(match.group(1))
    return result


def test_registry_group_order_matches_nav_sections():
    reg = (ROOT / 'services/SettingsPages.qml').read_text()
    match = re.search(r'readonly property var groups:\s*\[(.*?)\]', reg, re.S)
    assert match
    assert re.findall(r'"([^"]+)"', match.group(1)) == EXPECTED_GROUPS


def test_nav_sections_are_predictable():
    sb = (ROOT / 'modules/ii/settings/SettingsSidebarPane.qml').read_text()
    assert nav_sections(sb) == EXPECTED_NAV_SECTIONS
    assert 'title: QT_TR_NOOP("Display & Appearance")' in sb


def test_nav_sections_cover_every_registered_group():
    reg = (ROOT / 'services/SettingsPages.qml').read_text()
    match = re.search(r'readonly property var groups:\s*\[(.*?)\]', reg, re.S)
    groups = re.findall(r'"([^"]+)"', match.group(1))
    sb = (ROOT / 'modules/ii/settings/SettingsSidebarPane.qml').read_text()
    covered = [group for _, section_groups in nav_sections(sb) for group in section_groups]
    assert sorted(covered) == sorted(groups), (covered, groups)


def test_control_center_sections_are_relocated_by_type():
    assert page_titles('ControlCenterConfig.qml') == [
        'Control Center toggles', 'Related settings'
    ], page_titles('ControlCenterConfig.qml')
    assert 'Sidebar quick toggles' not in page_titles('QuickConfig.qml'), \
        'quick toggles are managed from the right panel, not in Settings'
    assert 'Utility buttons' in page_titles('ToolsConfig.qml')
    assert 'Bar layout' not in page_titles('ControlCenterConfig.qml')
    # No Settings pane may carry a redundant quick-toggle editor.
    for path in PAGES.glob('*.qml'):
        assert 'Sidebar quick toggles' not in page_titles(path.name), path.name
    control = (PAGES / 'ControlCenterConfig.qml').read_text()
    quick = (PAGES / 'QuickConfig.qml').read_text()
    assert 'Config.options.sidebar.quickToggles' in control, (
        'Control Center must edit the active quick panel toggle list'
    )
    assert 'Config.options.sidebar.quickToggles' not in quick


def test_relocated_sections_have_a_single_owner():
    expected = {
        'Utility buttons': 'ToolsConfig.qml',
        'Control Center toggles': 'ControlCenterConfig.qml', 'Related settings': 'ControlCenterConfig.qml',
    }
    for title, owner in expected.items():
        owners = [p.name for p in sorted(PAGES.glob('*.qml'))
                  if title in page_titles(p.name)]
        assert owners == [owner], (title, owners)


def test_content_sections_are_not_nested():
    for path in sorted(PAGES.glob('*.qml')):
        for block in section_blocks(path.name):
            body = block[block.index('{') + 1:-1]
            assert not re.search(r'\bContentSection\s*\{', body), (
                path.name + ' nests a ContentSection inside another ContentSection')


def test_content_section_icons_are_valid_and_visible():
    for path in sorted(PAGES.glob('*.qml')):
        for block in section_blocks(path.name):
            icon = re.search(r'^\s*icon:\s*"([^"]+)"', block, re.M)
            assert icon, path.name + ' has a ContentSection without an icon'
            assert icon.group(1) not in INVALID_MATERIAL_SYMBOLS, (
                path.name + ' uses invalid icon ' + icon.group(1))
    text = (WIDGETS / 'ContentSection.qml').read_text()
    title_pos = text.index('text: root.title')
    icon_start = text.rindex('MaterialShapeWrappedMaterialSymbol {', 0, title_pos)
    icon_block = text[icon_start:title_pos]
    assert 'visible: false' not in icon_block, 'section icon must stay visible'
    assert 'iconSize:' in icon_block, 'section icon must have an explicit size'
    notifications = (PAGES / 'NotificationsConfig.qml').read_text()
    assert 'notifications_none' not in notifications


def test_content_section_cards_use_semantic_surface():
    text = (WIDGETS / 'ContentSection.qml').read_text()
    card_start = text.index('id: card')
    fill = text[text.index('color: headerArea.containsMouse', card_start):text.index('border.width:', card_start)]
    assert 'Appearance.colors.colSurfaceCardHover' in fill, 'card hover fill must follow the semantic surface token'
    assert 'Appearance.colors.colSurfaceCard' in fill, 'card fill must follow the semantic surface token'
    assert 'Base' not in fill, 'card fill must not force an opaque base colour'
    assert 'ColorUtils.transparentize' not in fill, 'card fill must come from Appearance'
    for name in ('NotificationsConfig.qml', 'ConfigBackupsConfig.qml',
                 'ControlCenterConfig.qml', 'WifiConfig.qml'):
        page = (PAGES / name).read_text()
        assert 'color: Appearance.colors.colLayer1\n' not in page, (
            name + ' still paints a translucent card')


def test_non_settings_popups_are_opaque():
    # Popups and dialogs outside Settings must stay solid: the wallpaper may
    # not show through them. These are the exact pre-migration assignments.
    expected = {
        'modules/ii/bar/AvatarPopup.qml': 'color: Appearance.colors.colLayer2Base',
        'modules/common/widgets/WindowDialog.qml': 'color: Appearance.m3colors.m3surfaceContainerHigh',
        'modules/common/widgets/StyledComboBox.qml': 'color: Appearance.m3colors.m3surfaceContainerHigh',
        'modules/common/widgets/SelectionDialog.qml': 'color: Appearance.m3colors.m3surfaceContainerHigh',
        'modules/common/widgets/PresetPopup.qml': 'color: Appearance.m3colors.m3surfaceContainerHigh',
        'modules/common/widgets/StreamDeviceSelector.qml': 'color: Appearance.m3colors.m3surfaceContainerHigh',
        'modules/ii/sidebarRight/todo/TodoWidget.qml': 'color: Appearance.m3colors.m3surfaceContainerHigh',
        'modules/ii/bar/BluetoothPopup.qml': 'color: Appearance.colors.colLayer1Base',
    }
    for rel, assignment in expected.items():
        text = (ROOT / rel).read_text()
        assert assignment in text, rel + ' must restore ' + assignment


def test_non_settings_overlays_are_opaque():
    expected = {
        'modules/ii/overlay/OverlayBackground.qml': 'color: Appearance.m3colors.m3surfaceContainer',
        'modules/ii/overlay/OverlayTaskbar.qml': 'color: Appearance.m3colors.m3surfaceContainer',
        'modules/ii/sidebarLeft/SidebarPlayerControl.qml': 'color: Appearance.m3colors.m3surfaceContainer',
        'modules/ii/sidebarLeft/anime/BooruImage.qml': 'color: Appearance.m3colors.m3surfaceContainer',
        'modules/ii/windowSwitcher/WindowSwitcherCard.qml': 'color: Appearance.m3colors.m3surfaceContainerHigh',
        'modules/ii/utilities/ScreenRuler.qml': 'color: Appearance.colors.colLayer2Base',
        'modules/ii/sidebarLeft/FootballPage.qml': 'color: Appearance.colors.colLayer1Base',
        'modules/ii/wallpaperSelector/WallpaperSelectorContent.qml': 'color: Appearance.m3colors.m3surfaceContainer',
    }
    for rel, assignment in expected.items():
        text = (ROOT / rel).read_text()
        assert assignment in text, rel + ' must restore ' + assignment
    glyph = (ROOT / 'modules/ii/bar/BatteryGlyph.qml').read_text()
    assert 'color: Appearance.m3colors.m3surface' in glyph


def test_no_opaque_surface_fills():
    # Settings surfaces must keep following the translucent semantic tokens.
    # Non-Settings surfaces are intentionally opaque and pinned by the
    # per-file tests above, so this guard is scoped to the Settings side only.
    pattern = re.compile(
        r'^\s*(?:(?:readonly\s+)?property\s+color\s+)?'
        r'(?:color|colBackground|colBackgroundHover|cardBgColor|bgcolor):\s*'
        r'Appearance\.(?:colors\.colLayer\d+Base|m3colors\.m3surfaceContainer\w*)\b'
    )
    files = sorted((ROOT / 'modules/ii/settings').rglob('*.qml')) + [
        ROOT / 'modules/common/widgets/ContentSection.qml',
        ROOT / 'modules/common/widgets/AboutCard.qml',
        ROOT / 'modules/common/widgets/GroupedList.qml',
    ]
    hits = []
    for path in files:
        for lineno, line in enumerate(path.read_text().splitlines(), 1):
            if pattern.search(line):
                hits.append(str(path.relative_to(ROOT)) + ':' + str(lineno) + ': ' + line.strip())
    assert not hits, 'Settings surfaces must stay translucent:\n' + '\n'.join(hits)


def test_empty_states_reserve_a_minimum_height_and_message():
    wifi = (PAGES / 'WifiConfig.qml').read_text()
    assert 'Layout.minimumHeight' in wifi, 'Wi-Fi empty state needs a minimum height'
    assert 'No networks found' in wifi, 'Wi-Fi empty state needs a visible message'
    assert 'Wi-Fi is off' in wifi, 'Wi-Fi-off state needs a visible message'
    text = (WIDGETS / 'ContentSection.qml').read_text()
    assert 'sectionContent.implicitHeight' in text
    assert 'clip: root.collapsed' in text


def test_grouped_list_rows_track_child_implicit_height():
    text = (WIDGETS / 'GroupedList.qml').read_text()
    assert 'function rowImplicitHeight(' in text
    assert 'root.rowImplicitHeight(root.items[index])' in text
    assert 'child.itemAt(i)' in text, 'Repeater delegates must contribute their height'
    assert 'implicitHeight: col.implicitHeight' in text


class SemanticSurfaceTests(unittest.TestCase):
    """Make the semantic-surface guards run under unittest discover.

    This module's other checks are plain functions collected only by its
    __main__ block; the surface contracts need to run in the repo's normal
    Python test command too.
    """

    def test_cards_use_semantic_surface(self):
        test_cards_use_semantic_surface()

    def test_content_section_cards_use_semantic_surface(self):
        test_content_section_cards_use_semantic_surface()

    def test_non_settings_popups_are_opaque(self):
        test_non_settings_popups_are_opaque()

    def test_non_settings_overlays_are_opaque(self):
        test_non_settings_overlays_are_opaque()

    def test_no_opaque_surface_fills(self):
        test_no_opaque_surface_fills()

    def test_settings_pages_keep_semantic_surfaces(self):
        for rel in ('modules/ii/settings/pages/DefaultAppsConfig.qml',
                    'modules/ii/settings/DashboardHomePage.qml',
                    'modules/ii/settings/DashboardGroupRail.qml'):
            text = (ROOT / rel).read_text()
            assert 'color: Appearance.colors.colSurfaceDialog' in text, rel + ' must stay translucent'

    def test_shared_surfaces_are_scoped_per_caller(self):
        toolbar = (ROOT / 'modules/common/widgets/Toolbar.qml').read_text()
        assert 'property color colBackground: Appearance.m3colors.m3surfaceContainer' in toolbar
        grouped = (ROOT / 'modules/common/widgets/GroupedList.qml').read_text()
        assert 'property color bgcolor: Appearance.colors.colSurfaceCard' in grouped
        dashboard = (ROOT / 'modules/ii/settings/DashboardContent.qml').read_text()
        assert 'colBackground: ui.surface' in dashboard
        night = (ROOT / 'modules/ii/sidebarRight/nightLight/NightLightDialog.qml').read_text()
        assert night.count('bgcolor: Appearance.colors.colLayer1Base') == 4
        network = (ROOT / 'modules/ii/bar/NetworkSpeedPopup.qml').read_text()
        assert 'bgcolor: Appearance.colors.colLayer1Base' in network

    def test_popup_background_alias_is_opaque_outside_settings(self):
        appearance = (ROOT / 'modules/common/Appearance.qml').read_text()
        assert ('property color colUiPopupBackground: '
                'Config?.options.appearance.uiBackground === "oled" ? "#000000" : colLayer1Base') in appearance
        search = (ROOT / 'modules/ii/settings/SettingsSearchPane.qml').read_text()
        assert 'color: Appearance.colors.colSurfacePopup' in search


ALL_TESTS = [
    test_notification_timeout_is_edited_in_seconds_and_stored_in_ms,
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
    test_config_backups_is_in_the_account_nav_section,
    test_relocated_pages_declare_local_helpers,
    test_bar_deeplinks_route_to_relocated_panes,
    test_highlighted_search_row_uses_secondary_container,
    test_nav_hover_uses_tertiary_container_only_when_not_selected,
    test_quick_control_keys_follow_the_new_section_title,
    test_invalid_material_symbols_are_replaced,
    test_cards_use_semantic_surface,
    test_power_battery_battery_style_is_a_cross_reference,
    test_config_backups_popup_is_parented_to_overlay,
    test_plain_string_content_section_titles_are_wrapped,
    test_config_switch_does_not_overwrite_checked_binding,
    test_content_section_title_fill_width_and_elide,
    test_dead_declarations_removed,
    test_nav_icon_honours_page_rotation,
    test_fit_loaded_page_runs_synchronously,
    test_quick_control_prefixes_resolve_to_registered_pages,
    test_no_stale_relocated_quick_control_keys,
    test_dashboard_utility_cards_use_tools_keys,
    test_bar_layout_section_binds_real_config,
    test_bar_element_management_lives_only_in_the_layout_editor,
    test_bar_layout_editor_restored,
    test_restored_option_controls_are_owned_once,
    test_unified_settings_empty_pane_offers_navigation,
    test_unified_settings_toolbar_has_sidebar_toggle,
    test_unified_settings_toolbar_has_collapse_expand_all,
    test_app_theming_controls_are_not_duplicated_in_settings,
    test_dock_active_apps_has_a_real_layout_size,
    test_dock_buttons_have_a_slot_sized_width,
    test_all_settings_catalog_owns_options_once,
    test_network_management_stays_in_settings,
    test_catalog_options_have_controls_and_matching_defaults,
    test_hosted_nav_test_matches_registry,
    test_all_settings_reset_backs_up_first,
    test_toggle_rows_use_specific_valid_icons,
    test_new_settings_titles_have_translation_keys,
    test_ripple_button_paints_button_icon,
    test_settings_buttons_use_button_icon_instead_of_icon_name,
    test_narrow_loader_ignores_overlay_sidebar_width,
    test_search_navigation_scrolls_highlighted_row_into_view,
    test_config_backups_preset_gallery_url,
    test_quick_control_literal_lookups_resolve,
    test_dashboard_time_card_controls_are_null_guarded,
    test_dashboard_card_control_keys_resolve,
    test_power_battery_dead_declarations_are_removed,
    test_registry_group_order_matches_nav_sections,
    test_nav_sections_are_predictable,
    test_nav_sections_cover_every_registered_group,
    test_control_center_sections_are_relocated_by_type,
    test_relocated_sections_have_a_single_owner,
    test_content_sections_are_not_nested,
    test_content_section_icons_are_valid_and_visible,
    test_content_section_cards_use_semantic_surface,
    test_non_settings_popups_are_opaque,
    test_non_settings_overlays_are_opaque,
    test_no_opaque_surface_fills,
    test_empty_states_reserve_a_minimum_height_and_message,
    test_grouped_list_rows_track_child_implicit_height,
]

if __name__ == '__main__':
    for fn in ALL_TESTS:
        fn()
        print(fn.__name__, 'OK')
    print('AUDIT_FIX_STATIC_OK')
