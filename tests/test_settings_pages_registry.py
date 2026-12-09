"""Wi-Fi and Bluetooth must be reachable as normal Settings pages."""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REGISTRY = ROOT / "services/SettingsPages.qml"
SEARCH_INDEX = ROOT / "services/SettingsSearchIndex.qml"
PAGES = ROOT / "modules/ii/settings/pages"
DOCS = ROOT / "docs/settings-pages.md"


class SettingsPagesRegistryTest(unittest.TestCase):
    def setUp(self):
        self.source = REGISTRY.read_text()

    def test_wifi_and_bluetooth_pages_are_registered(self):
        for page_id in ("wifi", "bluetooth"):
            self.assertIn('id: "%s"' % page_id, self.source)

    def test_page_files_exist(self):
        for name in ("WifiConfig.qml", "BluetoothConfig.qml"):
            self.assertTrue((PAGES / name).is_file(), name)

    def test_search_index_has_wifi_and_bluetooth_keywords(self):
        text = SEARCH_INDEX.read_text()
        self.assertIn('wifi: ["network", "wireless", "wifi"]', text)
        self.assertIn('bluetooth: ["bluetooth", "pair"]', text)

    def test_settings_docs_describe_pages_and_tile_redirect(self):
        self.assertTrue(DOCS.is_file(), "docs/settings-pages.md")
        text = DOCS.read_text()
        self.assertIn("Wi-Fi", text)
        self.assertIn("Bluetooth", text)
        self.assertIn("settingsTarget", text)

    def page_lines(self):
        return [line for line in self.source.splitlines() if 'id: "' in line and "file:" in line]

    def test_every_page_has_a_group_and_an_order(self):
        for line in self.page_lines():
            self.assertRegex(line, r'group: "[a-z-]+"', line)
            self.assertRegex(line, r'order: \d+', line)

    def test_sidebar_groups_are_declared(self):
        self.assertIn("readonly property var groups:", self.source)
        for group in ("profile", "network", "spotlight", "config-backups", "connectivity",
                      "shell-dock", "general"):
            self.assertIn('"%s"' % group, self.source.split("readonly property var groups:")[1].split("]")[0])

    def test_pages_are_grouped_by_where_they_belong(self):
        by_id = {}
        for line in self.page_lines():
            page_id = line.split('id: "')[1].split('"')[0]
            by_id[page_id] = line
        for page_id in ("bar", "menu-bar", "control-center", "quick", "dock", "lock"):
            self.assertIn('group: "shell-dock"', by_id[page_id], page_id)
        for page_id in ("sound", "notifications"):
            self.assertIn('group: "general"', by_id[page_id], page_id)

    def test_new_page_ids_are_registered(self):
        ids = []
        for line in self.page_lines():
            ids.append(line.split('id: "')[1].split('"')[0])
        for page_id in ("profile", "sound", "network", "notifications", "menu-bar",
                        "control-center", "spotlight", "config-backups", "all-settings"):
            self.assertEqual(ids.count(page_id), 1, page_id)

    def test_existing_page_ids_still_exist_once(self):
        ids = []
        for line in self.page_lines():
            ids.append(line.split('id: "')[1].split('"')[0])
        for page_id in ("quick", "appearance", "desktop", "bar", "interface", "dock", "lock",
                        "tools", "advanced-paste", "general", "default-apps", "keyboard",
                        "wifi", "bluetooth", "hotspot", "battery", "services", "vnc", "cast", "about",
                        "hyprland-displays", "hyprland-layout", "hyprland-input",
                        "hyprland-decoration", "hyprland-behaviour", "hyprland-startup",
                        "projection", "niri-displays", "niri-layout", "niri-input", "niri-decoration"):
            self.assertEqual(ids.count(page_id), 1, page_id)

    def test_network_children_are_marked_with_their_parent(self):
        by_id = {}
        for line in self.page_lines():
            page_id = line.split('id: "')[1].split('"')[0]
            by_id[page_id] = line
        for child in ("wifi", "bluetooth", "hotspot", "vnc", "cast", "projection"):
            self.assertIn('parentId: "network"', by_id[child], child)
        self.assertIn('group: "connectivity"', by_id["wifi"])

    def test_group_and_child_helpers_exist(self):
        self.assertIn("function pagesInGroup(group)", self.source)
        self.assertIn("function childrenOf(id)", self.source)

    def test_wifi_is_the_primary_network_page(self):
        # The categories rail shows one page per category; Wi-Fi is the
        # entry point even though the legacy `network` landing page shares
        # the same category. Deep links to `network` must stay stable.
        by_id = {}
        for line in self.page_lines():
            page_id = line.split('id: "')[1].split('"')[0]
            by_id[page_id] = line
        self.assertIn("primary: true", by_id["wifi"])
        self.assertNotIn("primary: true", by_id["network"])
        self.assertIn('?? "System"', self.source)
        self.assertIn("page.primary === true", self.source)

    def test_moved_options_live_in_exactly_one_page(self):
        moved = (
            "Config.options.audio.protection",
            "Config.options.notifications.timeout",
            "Config.options.bar.indicators.notifications.showUnreadCount",
            "Config.options.launcher",
            "Config.options.time.format",
            "Config.options.time.secondPrecision",
            "Config.options.time.showDate",
            "Config.options.time.dateFormat",
            "Config.options.time.firstDayOfWeek",
            "Config.options.bar.autoHide.enable",
            "Config.options.bar.media.alwaysVisible",
            "Config.options.bar.media.onlyTitle",
            "Config.options.bar.tooltips.enable",
            "Config.options.bar.tooltips.clickToShow",
            "Config.options.bar.tooltips.style",
            "Config.options.notifications.position",
            "Config.options.networking.userAgent",
            "Config.options.search.engineBaseUrl",
            "Config.options.search.prefix.webSearch",
            "Config.options.search.prefix.clipboard",
            "Config.options.search.sloppy",
            "Config.options.search.clipboardPreviewPopup",
        )
        for option in moved:
            with self.subTest(option=option):
                owners = [
                    path.name
                    for path in sorted(PAGES.glob("*.qml"))
                    if option in path.read_text()
                ]
                self.assertEqual(len(owners), 1, "%s found in %s" % (option, owners))
