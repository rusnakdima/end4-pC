import QtQuick
import QtTest
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

TestCase {
    id: testCase
    name: "UnifiedSettings"
    when: true

    property var savedStyle: ""
    property var savedTarget: null
    property var savedDetail: null
    property var savedPageInstance: null
    property var capturedTarget: null
    property var content: null

    Connections {
        target: GlobalStates
        function onSettingsTargetChanged() {
            if (GlobalStates.settingsTarget)
                testCase.capturedTarget = GlobalStates.settingsTarget;
        }
    }

    function makeContent(width) {
        const component = Qt.createComponent("modules/ii/settings/UnifiedSettingsContent.qml");
        compare(component.status, Component.Ready, "UnifiedSettingsContent failed to load: " + component.errorString());
        const item = component.createObject(null, { width: width, height: 600 });
        verify(item !== null, "UnifiedSettingsContent could not be created");
        return item;
    }

    function init() {
        testCase.savedStyle = Config.options.settings.style;
        testCase.savedTarget = GlobalStates.settingsTarget;
        testCase.savedDetail = GlobalStates.settingsDetail;
        testCase.savedPageInstance = GlobalStates.currentPageInstance;
        GlobalStates.settingsDetail = null;
        Config.options.settings.style = "default";
        testCase.content = testCase.makeContent(1200);
    }

    function cleanup() {
        if (testCase.content !== null) testCase.content.destroy();
        Config.options.settings.style = testCase.savedStyle;
        GlobalStates.settingsTarget = testCase.savedTarget;
        GlobalStates.settingsDetail = testCase.savedDetail;
        GlobalStates.currentPageInstance = testCase.savedPageInstance;
    }

    function test_sidebar_lists_every_group_and_the_profile_row() {
        const sidebar = testCase.content.sidebarItem;
        verify(sidebar !== undefined && sidebar !== null, "the shell must expose a sidebar item");
        verify(testCase.content.searchFieldItem.visible, "the search field lives in the sidebar and must be visible");
        for (const group of SettingsPages.groups) {
            verify(sidebar.hasGroup(group), "sidebar is missing the group row for " + group);
        }
        verify(sidebar.hasPage("profile"), "the profile row must be reachable from the sidebar");
    }

    function test_chevron_reveals_network_children() {
        const sidebar = testCase.content.sidebarItem;
        verify(sidebar.pageVisible("wifi"), "network children start expanded by default");
        for (const child of SettingsPages.childrenOf("network")) {
            verify(sidebar.pageVisible(child.id), "network child must be visible by default: " + child.id);
        }
        sidebar.collapseGroup("network");
        verify(!sidebar.pageVisible("wifi"), "collapsing network must hide its children");
        sidebar.expandGroup("network");
        verify(sidebar.pageVisible("wifi"), "expanding network must reveal its children again");
    }

    function test_section_headings_sit_above_their_own_rows() {
        const sidebar = testCase.content.sidebarItem;
        // Positioner columns report zero geometry in this shell, so verify the
        // delegate order rather than pixel positions.
        const names = [];
        const walk = item => {
            for (const child of (item.children ?? [])) {
                const name = child.objectName ?? "";
                if (name.indexOf("settingsNav") === 0) names.push(name);
                walk(child);
            }
        };
        walk(sidebar);
        verify(names.length > 0, "the sidebar must expose nav rows");

        for (let i = 0; i < sidebar.navSections.length; i++) {
            const section = sidebar.navSections[i];
            const headerIndex = names.indexOf("settingsNavHeader-" + section.id);
            verify(headerIndex !== -1, "missing heading for section " + section.id);
            const rowIndexes = sidebar.pagesInSection(section.id).map(
                page => names.indexOf("settingsNavRow-" + page.id));
            for (const rowIndex of rowIndexes)
                verify(rowIndex > headerIndex, "rows must follow their own heading: " + section.id);
            const next = sidebar.navSections[i + 1];
            if (next !== undefined && rowIndexes.length > 0) {
                const nextHeader = names.indexOf("settingsNavHeader-" + next.id);
                verify(Math.max(...rowIndexes) < nextHeader,
                    "section " + section.id + " must end before " + next.id + " begins");
            }
        }
    }

    function test_section_heading_survives_collapse_and_can_reexpand() {
        const sidebar = testCase.content.sidebarItem;
        const sectionId = "connectivity";
        const effectivelyVisible = item => {
            while (item !== null) {
                if (!item.visible) return false;
                item = item.parent;
            }
            return true;
        };

        verify(sidebar.isSectionExpanded(sectionId), "sections start expanded");
        const header = sidebar.groupHeaderItems.find(item => item.objectName === "settingsNavHeader-" + sectionId);
        verify(header !== undefined, "the section heading must be exposed for tests");
        verify(effectivelyVisible(header), "the section heading starts visible");
        verify(sidebar.pageVisible("network"), "the section rows start visible");

        sidebar.collapseSection(sectionId);
        verify(!sidebar.pageVisible("network"), "collapsing the section must hide its rows");
        verify(effectivelyVisible(header),
            "the heading must stay visible after collapse so it can be clicked again");

        sidebar.expandSection(sectionId);
        verify(sidebar.pageVisible("network"), "re-expanding the section must restore its rows");
    }

    function test_control_center_toggle_writes_the_active_quick_panel_list() {
        const component = Qt.createComponent("modules/ii/settings/pages/ControlCenterConfig.qml");
        compare(component.status, Component.Ready, component.errorString());
        const page = component.createObject(null, { width: 800, height: 600 });
        verify(page !== null, "Control Center page must load");

        const savedFamily = Config.options.panelFamily;
        const savedStyle = Config.options.sidebar.quickToggles.style;
        const savedAndroid = Config.options.sidebar.quickToggles.android.toggles;
        const savedClassic = Config.options.sidebar.quickToggles.classic
            ? Config.options.sidebar.quickToggles.classic.toggles : [];
        const savedWaffle = Config.options.waffles.actionCenter.toggles;
        const hasType = (list, id) => (list ?? []).some(t => t === id || (t && t.type === id));

        try {
            Config.options.panelFamily = "ii";
            Config.options.sidebar.quickToggles.style = "android";
            let before = hasType(Config.options.sidebar.quickToggles.android.toggles, "screenSnip");
            page.toggleActionToggle("screenSnip");
            compare(hasType(Config.options.sidebar.quickToggles.android.toggles, "screenSnip"), !before,
                "ii/android: a toggle must change the tile list the right panel reads");

            Config.options.sidebar.quickToggles.style = "classic";
            const classicList = () => Config.options.sidebar.quickToggles.classic
                ? Config.options.sidebar.quickToggles.classic.toggles : [];
            before = hasType(classicList(), "screenSnip");
            page.toggleActionToggle("screenSnip");
            compare(hasType(classicList(), "screenSnip"), !before,
                "ii/classic: a toggle must change the classic toggle list");

            Config.options.panelFamily = "waffle";
            before = hasType(Config.options.waffles.actionCenter.toggles, "screenSnip");
            page.toggleActionToggle("screenSnip");
            compare(hasType(Config.options.waffles.actionCenter.toggles, "screenSnip"), !before,
                "waffle: a toggle must change the action center list");
        } finally {
            Config.options.panelFamily = savedFamily;
            Config.options.sidebar.quickToggles.style = savedStyle;
            Config.options.sidebar.quickToggles.android.toggles = savedAndroid;
            if (Config.options.sidebar.quickToggles.classic)
                Config.options.sidebar.quickToggles.classic.toggles = savedClassic;
            Config.options.waffles.actionCenter.toggles = savedWaffle;
            page.destroy();
        }
    }

    function test_search_filters_nav_items_and_accepts_the_first_result() {
        const sidebar = testCase.content.sidebarItem;
        verify(typeof sidebar.visiblePageIds === "function", "the sidebar must expose search results");
        verify(typeof sidebar.selectFirstSearchResult === "function", "the sidebar must accept a search result");

        const field = testCase.content.searchFieldItem;
        field.text = "wifi";
        const ids = sidebar.visiblePageIds();
        verify(ids.indexOf("wifi") !== -1, "wifi must appear in the filtered nav results");
        verify(ids.indexOf("profile") === -1, "profile must be filtered out by the query");
        verify(sidebar.pageVisible("wifi"), "the matching child row must be visible while searching");

        sidebar.selectFirstSearchResult();
        compare(testCase.content.selectedPageId, "wifi", "accepting a result navigates to that page");

        field.text = "";
    }

    function test_open_page_selects_the_page_and_loads_its_content() {
        testCase.content.openPage("wifi");
        compare(testCase.content.selectedPageId, "wifi");
        tryVerify(() => testCase.content.contentLoader.item !== null, 3000);
        verify(testCase.content.contentLoader.item.forceWidth !== undefined,
            "the loaded page must be a ContentPage");
    }

    function test_dynamic_network_detail_is_a_fourth_sidebar_level() {
        GlobalStates.settingsDetail = { kind: "wifi", key: "TestNet", title: "TestNet", icon: "wifi" };
        GlobalStates.settingsTarget = { page: "network-detail" };
        tryVerify(() => testCase.content.selectedPageId === "network-detail", 3000);
        tryVerify(() => testCase.content.contentLoader.item !== null, 3000);
        verify(testCase.content.contentLoader.item.forceWidth !== undefined,
            "the detail pane must load as a ContentPage");

        const names = [];
        const walk = item => {
            for (const child of (item.children ?? [])) {
                const name = child.objectName ?? "";
                if (name.indexOf("settingsNav") === 0) names.push(name);
                walk(child);
            }
        };
        walk(testCase.content.sidebarItem);
        verify(names.indexOf("settingsNavDetail-wifi") !== -1,
            "the selected Wi-Fi record must appear as a level-4 sidebar row, got " + JSON.stringify(names));
    }

    function test_dynamic_bluetooth_detail_is_the_fourth_sidebar_level() {
        GlobalStates.settingsDetail = { kind: "bluetooth", key: "AA:BB", title: "Headset", icon: "bluetooth" };
        GlobalStates.settingsTarget = { page: "network-detail" };
        tryVerify(() => testCase.content.selectedPageId === "network-detail", 3000);
        tryVerify(() => testCase.content.contentLoader.item !== null, 3000);
        verify(testCase.content.contentLoader.item.forceWidth !== undefined,
            "the Bluetooth detail pane must load as a ContentPage");

        const names = [];
        const walk = item => {
            for (const child of (item.children ?? [])) {
                const name = child.objectName ?? "";
                if (name.indexOf("settingsNav") === 0) names.push(name);
                walk(child);
            }
        };
        walk(testCase.content.sidebarItem);
        verify(names.indexOf("settingsNavDetail-bluetooth") !== -1,
            "the selected Bluetooth record must appear as a level-4 sidebar row, got " + JSON.stringify(names));
    }

    function test_default_page_loads_content_on_creation() {
        testCase.content.destroy();
        testCase.content = makeContent(1200);
        tryVerify(() => testCase.content.contentLoader.item !== null, 3000);
        verify(testCase.content.selectedPageId.length > 0, "a fresh shell must select a default page");
    }

    function test_narrow_ctrl_k_opens_sidebar_and_focuses_search() {
        testCase.content.width = 520;
        wait(50);
        testCase.content.focusSearch();
        verify(testCase.content.sidebarVisible, "focusSearch must reveal the narrow sidebar");
        tryVerify(() => testCase.content.searchFieldItem !== null && testCase.content.searchFieldItem.visible, 2000);
    }

    function test_narrow_window_hides_sidebar_until_toggled_without_clipping_content() {
        testCase.content.width = 520;
        wait(50);
        verify(!testCase.content.sidebarVisible, "a narrow window starts with the sidebar hidden");
        const pane = testCase.content.contentPaneItem;
        verify(pane.width >= testCase.content.minimumContentWidth - 1,
            "content keeps a usable width at 520: " + pane.width);
        verify(pane.x + pane.width <= 520 + 1, "content must not overflow the window");
        testCase.content.toggleSidebar();
        verify(testCase.content.sidebarVisible, "toggleSidebar opens the narrow overlay");
        verify(pane.width >= testCase.content.minimumContentWidth - 1,
            "the overlay must not shrink the content pane: " + pane.width);
    }

    function test_compatibility_surface_for_tab_handling() {
        verify(testCase.content.pages.length >= 20, "the flat page model must be available");
        verify(testCase.content.currentPage >= 0 && testCase.content.currentPage < testCase.content.pages.length);
        verify(testCase.content.showingProfile === false, "profile is a normal page, not a separate view");
        verify(typeof testCase.content.focusSearch === "function", "Ctrl+K needs focusSearch()");
        tryVerify(() => testCase.content.contentLoader.item !== null, 3000);
    }

    function test_content_pane_follows_surface_token() {
        const pane = testCase.content.contentPaneItem;
        compare(String(pane.color), String(Appearance.colors.colSurfaceWindow),
            "content pane must use the semantic window surface token");
        const savedEnable = Config.options.appearance.transparency.enable;
        const savedAutomatic = Config.options.appearance.transparency.automatic;
        const savedBackground = Config.options.appearance.transparency.backgroundTransparency;
        Config.options.appearance.transparency.enable = true;
        Config.options.appearance.transparency.automatic = false;
        Config.options.appearance.transparency.backgroundTransparency = 0.2;
        verify(pane.color.a < 1, "content pane must let the desktop show through when transparency is enabled");
        Config.options.appearance.transparency.enable = savedEnable;
        Config.options.appearance.transparency.automatic = savedAutomatic;
        Config.options.appearance.transparency.backgroundTransparency = savedBackground;
    }

    function test_search_row_stays_a_single_row() {
        const sidebar = testCase.content.sidebarItem;
        verify(sidebar.searchRow !== undefined && sidebar.searchRow !== null,
            "the sidebar must expose its search row for geometry checks");
        verify(sidebar.searchRow.height <= 48,
            "the search row must stay one row tall, got " + sidebar.searchRow.height);
        verify(testCase.content.searchFieldItem.height <= 48,
            "the search field must not stretch to the full sidebar height, got " + testCase.content.searchFieldItem.height);
    }

    function test_page_content_starts_at_the_top_left_of_its_pane() {
        tryVerify(() => testCase.content.contentLoader.item !== null, 3000);
        const page = testCase.content.contentLoader.item;
        verify(page.contentColumnItem !== undefined && page.contentColumnItem !== null,
            "the page must expose its content column for geometry checks");
        verify(page.contentColumnItem.x <= 24,
            "content must start at the left edge, got x=" + page.contentColumnItem.x);
        verify(page.contentColumnItem.y <= 24,
            "content must start at the top edge, got y=" + page.contentColumnItem.y);
    }

    function test_page_content_is_at_the_absolute_top_of_the_content_pane() {
        tryVerify(() => testCase.content.contentLoader.item !== null, 3000);
        const page = testCase.content.contentLoader.item;
        const pane = testCase.content.contentPaneItem;
        const pos = page.contentColumnItem.mapToItem(pane, 0, 0);
        const flick = page.flickableItem;
        const diag = " [diag contentY=" + flick.contentY
            + " flickH=" + flick.height + " flickContentH=" + flick.contentHeight
            + " pageY=" + page.y + " pageHeight=" + page.height
            + " columnY=" + page.contentColumnItem.y
            + " mapToPage=" + page.contentColumnItem.mapToItem(page, 0, 0).y
            + " mapToFlick=" + page.contentColumnItem.mapToItem(flick, 0, 0).y
            + " loaderY=" + (page.parent ? page.parent.y : -1)
            + " loaderH=" + (page.parent ? page.parent.height : -1)
            + " paneH=" + pane.height + "]";
        // The page starts below the pinned settings toolbar, not at the raw
        // top of the pane: 12 px pane margin + 36 px toolbar + 8 px layout
        // spacing + the page's own 20 px content margin = 76 px. The original
        // <= 60 predates the toolbar (added 2026-12-01); a few px of slack
        // keeps rounding from mattering without hiding a real offset.
        verify(pos.y <= 80,
            "content must start just below the settings toolbar, got absolute y=" + pos.y + diag);
        // The empty-state hint overlays the pane; if it ever reserves layout
        // space again, the page is squeezed into half the pane and its bottom
        // stops short.
        verify(page.mapToItem(pane, 0, page.height).y >= pane.height - 20,
            "the page must fill the content pane below the toolbar, got bottom="
            + page.mapToItem(pane, 0, page.height).y + diag);
        verify(pos.x <= 60,
            "content must start near the left of the content pane, got absolute x=" + pos.x);
    }

    function test_sidebar_group_blocks_show_sub_items_by_default() {
        tryVerify(() => testCase.content.sidebarItem !== null, 3000);
        const sidebar = testCase.content.sidebarItem;
        verify(sidebar.navSections !== undefined, "the sidebar must expose navigation sections");
        verify(sidebar.navSections.length >= 4, "the sidebar must have several navigation groups");
        verify(sidebar.groupHeaderItems !== undefined && sidebar.groupHeaderItems.length > 0,
            "the sidebar must expose section headers for inspection");
        for (const header of sidebar.groupHeaderItems) {
            verify(header.visible, "section headers must be visible in the nav list");
        }
        verify(sidebar.pageVisible("wifi"), "sub-items must be visible without expanding anything");
        verify(sidebar.pageVisible("quick"), "pages in other sections must be visible by default");
        sidebar.collapseSection("connectivity");
        verify(!sidebar.pageVisible("wifi"), "collapsing a section must hide its sub-items");
        sidebar.expandSection("connectivity");
        verify(sidebar.pageVisible("wifi"), "expanding a section must reveal its sub-items again");
    }

    function test_about_page_refreshes_system_info_when_opened() {
        SystemInfo.kernelVersion = "";
        testCase.content.openPage("about");
        tryVerify(() => testCase.content.contentLoader.item !== null, 3000);
        tryVerify(() => SystemInfo.kernelVersion.length > 0, 3000);
    }

    function test_multiline_button_reserves_enough_height() {
        const button = Qt.createQmlObject(
            'import QtQuick\nimport qs.modules.common.widgets\nRippleButton { width: 260; buttonText: "2026-11-27T17:08:00-hsbfan-reset.png\nsecond line" }',
            testCase, "multilineButton.qml");
        verify(button !== null, "the test button must be created");
        tryVerify(() => button.contentItem !== null, 1000);
        verify(button.implicitHeight >= button.contentItem.implicitHeight + 12,
            "a multiline button must reserve enough height, implicit=" + button.implicitHeight
            + " content=" + button.contentItem.implicitHeight);
        button.destroy();
    }

    function test_search_finds_date_time_pane() {
        const sidebar = testCase.content.sidebarItem;
        verify(sidebar.matchesQuery(SettingsPages.byId("date-time"), "clock"),
            "searching clock must find the new date and time pane");
        testCase.content.searchFieldItem.text = "clock";
        verify(sidebar.visiblePageIds().indexOf("date-time") !== -1,
            "date and time must appear in live search results for clock");
        testCase.content.searchFieldItem.text = "";
    }

    function test_relocated_panes_are_searchable() {
        const sidebar = testCase.content.sidebarItem;
        for (const id of ["language-region", "privacy-security", "accessibility"]) {
            verify(SettingsPages.byId(id) !== null, id + " must be registered");
        }
        verify(sidebar.matchesQuery(SettingsPages.byId("privacy-security"), "policies"),
            "privacy pane must be findable by its relocated content keyword");
        verify(sidebar.matchesQuery(SettingsPages.byId("spotlight"), "search"),
            "spotlight must be findable by its relocated Search section");
    }

    function test_battery_gauge_exists_and_formats_percentage() {
        const component = Qt.createComponent("modules/common/widgets/BatteryGauge.qml");
        verify(component.status === Component.Ready, "the Android-style battery gauge component must load");
        const gauge = component.createObject(testCase, { value: 0.42, charging: true });
        verify(gauge !== null, "the battery gauge must be constructible");
        verify(gauge.percentageText === "42%", "the gauge must expose a formatted percentage");
        gauge.destroy();
    }

    function test_android_tile_resize_never_exceeds_grid_columns() {
        // The Android shade's edit-mode resize handle changes a tile's span.
        // That span must never exceed the grid's column count, otherwise a
        // tile resized while columns were high overflows its row after the
        // user reduces Columns. The shared geometry helper owns that clamp.
        verify(typeof QuickToggles.clampSize === "function",
            "the quick-toggle geometry helper must expose a size clamp for edit-mode resize");
        compare(QuickToggles.clampSize(0, 5), 1, "an invalid span must fall back to one column");
        compare(QuickToggles.clampSize(2, 5), 2, "a valid span must be preserved");
        compare(QuickToggles.clampSize(4, 2), 2, "a span larger than the grid must be clamped to its columns");
    }

    function test_narrow_back_opens_sidebar_without_page() {
        const c = testCase.content;
        c.width = 600;
        c.openPage("wifi");
        c.back();
        verify(c.selectedPageId === "", "narrow Back must clear the current page");
        verify(c.sidebarVisible, "narrow Back must open the sidebar instead of loading profile");
        c.width = 1200;
    }

    function test_search_highlights_the_active_result() {
        const sidebar = testCase.content.sidebarItem;
        testCase.content.searchFieldItem.text = "wifi";
        verify(sidebar.highlightedPageId === "wifi", "active search result must be highlighted");
        testCase.content.searchFieldItem.text = "";
    }

    function test_content_section_expanded_height() {
        const component = Qt.createComponent("modules/common/widgets/ContentSection.qml");
        verify(component.status === Component.Ready, "ContentSection must compile");
        const section = component.createObject(testCase, { width: 300, title: "Gauge test" });
        verify(section !== null, "ContentSection must be constructible");
        verify(section.contentWrapperItem !== undefined, "ContentSection must expose its wrapper");
        verify(!section.contentWrapperItem.clip, "expanded content must not be clipped");
        tryVerify(() => section.contentWrapperItem.height >= section.sectionContentItem.implicitHeight - 2, 2000);
        section.destroy();
    }

    function test_config_backups_is_in_the_account_nav_section() {
        const sidebar = testCase.content.sidebarItem;
        const account = sidebar.navSections.find(section => section.id === "account");
        verify(account !== undefined, "the Account nav section must exist");
        verify(account.groups.indexOf("config-backups") !== -1,
            "Config & Backups must be reachable from the Account nav section");
    }

    function test_about_system_updates_section_is_a_sibling_of_the_distro_card() {
        testCase.content.openPage("about");
        tryVerify(() => testCase.content.contentLoader.item !== null, 3000);
        const page = testCase.content.contentLoader.item;
        const section = page._findItem(page.contentColumnItem,
            item => item.title === "System updates (Arch only)");
        verify(section !== null, "About must still expose the System updates section");
        compare(section.parent, page.contentColumnItem,
            "System updates must be a sibling of the distro card, not nested in it");
    }

    function test_general_page_has_meaningful_content() {
        testCase.content.openPage("general");
        tryVerify(() => testCase.content.contentLoader.item !== null, 3000);
        const page = testCase.content.contentLoader.item;
        verify(typeof page.openPane === "function",
            "the General landing page must link to its relocated panes");
    }

    function test_relocated_pages_own_their_helpers() {
        testCase.content.openPage("quick");
        tryVerify(() => testCase.content.contentLoader.item !== null, 3000);
        const quick = testCase.content.contentLoader.item;
        verify(typeof quick.isUsed === "function", "quick must define a local isUsed()");
        verify(quick.barOptions !== undefined, "quick must expose local barOptions");

        testCase.content.openPage("control-center");
        tryVerify(() => testCase.content.contentLoader.item !== null, 3000);
        const controlCenter = testCase.content.contentLoader.item;
        verify(typeof controlCenter.actionToggleIcon === "function",
            "Control Center must own its action-toggle icon mapping");
        verify(controlCenter.barOptions === undefined,
            "Control Center must not keep the unused bar helper declarations");
        verify(typeof controlCenter.isUsed !== "function",
            "Control Center must not keep the unused isUsed helper");
        testCase.content.openPage("network");
        tryVerify(() => testCase.content.contentLoader.item !== null, 3000);
        verify(testCase.content.contentLoader.item.networkOptions !== undefined,
            "Network must expose a local networkOptions property");
    }

    function test_all_audit_edited_pages_compile() {
        for (const file of ["About.qml", "AppearanceConfig.qml", "DockLockConfig.qml",
                            "GeneralConfig.qml", "BarConfig.qml", "ControlCenterConfig.qml",
                            "QuickConfig.qml", "NetworkConfig.qml", "PowerBatteryConfig.qml",
                            "ConfigBackupsConfig.qml", "NotificationsConfig.qml",
                            "WifiConfig.qml", "MenuBarConfig.qml"]) {
            const component = Qt.createComponent("modules/ii/settings/pages/" + file);
            compare(component.status, Component.Ready,
                file + " must compile: " + component.errorString());
        }
    }

    function test_config_switch_toggles_without_overwriting_checked() {
        const component = Qt.createComponent("modules/common/widgets/ConfigSwitch.qml");
        compare(component.status, Component.Ready, "ConfigSwitch must compile: " + component.errorString());
        const sw = component.createObject(testCase, { checked: false });
        verify(sw !== null, "ConfigSwitch must be constructible");
        verify(sw.checkable === true,
            "ConfigSwitch must use the button's native checkable toggle");
        let reported = null;
        sw.userToggled.connect(value => { reported = value; });
        sw.click();
        compare(sw.checked, true, "a click must toggle the switch on");
        compare(reported, true, "userToggled must report the new value");
        sw.destroy();
    }

    function test_ripple_button_paints_button_icon() {
        const button = Qt.createQmlObject(
            'import QtQuick\nimport QtQuick.Layouts\nimport qs.modules.common\nimport qs.modules.common.widgets\n'
            + 'RippleButton { width: 260; buttonText: "With icon"; buttonIcon: "settings" }',
            testCase, "iconButton.qml");
        verify(button !== null, "the test button must be created");
        tryVerify(() => button.contentItem !== null, 1000);
        let painted = false;
        const walk = item => {
            if (painted || !item) return;
            if (item.icon === "settings") painted = true;
            for (const child of (item.children ?? [])) walk(child);
        };
        walk(button.contentItem);
        verify(painted, "RippleButton must paint buttonIcon through an icon item");
        button.destroy();
    }

    function test_narrow_overlay_does_not_clamp_the_page_loader() {
        const c = testCase.content;
        c.width = 520;
        wait(50);
        verify(!c.sidebarVisible, "the narrow sidebar must start hidden");
        c.toggleSidebar();
        verify(c.sidebarVisible, "the narrow sidebar must open as an overlay");
        wait(50);
        const pane = c.contentPaneItem;
        verify(c.contentLoader.width >= pane.width - 25 && c.contentLoader.width <= pane.width - 20,
            "the overlay must leave the page loader at full pane width: loader=" + c.contentLoader.width
            + " pane=" + pane.width);
        c.toggleSidebar();
        c.width = 1200;
    }

    function test_search_navigation_scrolls_the_active_result_into_view() {
        const sidebar = testCase.content.sidebarItem;
        const flick = sidebar.paneFlickableItem;
        verify(flick !== undefined && flick !== null,
            "the sidebar must expose its nav flickable for geometry checks");
        testCase.content.searchFieldItem.text = "a";
        const ids = sidebar.visiblePageIds();
        verify(ids.length > 8, "the query must produce enough results to scroll: " + ids.length);
        for (let i = 0; i < ids.length - 1; i++) sidebar.moveSelection(1);
        wait(50);
        verify(flick.contentY > 0,
            "moving to the last search result must scroll the highlighted row into view");
        // contentY > 0 alone is not enough: a flat row stride can scroll while
        // still clipping the highlighted delegate. Locate the real delegate by
        // its objectName and require its full height to be inside the viewport.
        const highlighted = sidebar.highlightedPageId;
        const rows = collectItems(sidebar, item => item.objectName === "settingsNavRow-" + highlighted
            || item.objectName === "settingsNavChild-" + highlighted);
        compare(rows.length, 1, "exactly one delegate must be highlighted (" + highlighted + ")");
        // The positioner Columns do not assign real y coordinates in this
        // harness (see navContentHeight), so the nav's measured content-space
        // geometry is the authoritative position of the highlighted delegate.
        const geom = sidebar.navRowGeometry(highlighted);
        verify(geom !== null && geom !== undefined,
            "the highlighted delegate must have measured geometry: " + highlighted);
        const top = geom.y;
        const bottom = top + geom.height;
        verify(top >= flick.contentY - 1 && bottom <= flick.contentY + flick.height + 1,
            "the highlighted row must be fully inside the nav viewport: id=" + highlighted
            + " top=" + top + " bottom=" + bottom + " contentY=" + flick.contentY
            + " viewHeight=" + flick.height + " contentHeight=" + flick.contentHeight
            + " rowHeight=" + geom.height);
        testCase.content.searchFieldItem.text = "";
    }

    // ---- Screenshot QA: rendering, relocation and navigation -------------

    function collectItems(rootItem, predicate, out) {
        const found = out ?? [];
        if (!rootItem) return found;
        for (const child of (rootItem.children ?? [])) {
            if (predicate(child)) found.push(child);
            collectItems(child, predicate, out === undefined ? found : out);
        }
        return found;
    }

    function sectionsOf(page) {
        return collectItems(page.contentColumnItem,
            item => item.sectionId !== undefined && typeof item.sectionId === "string");
    }

    function sectionNamed(page, title) {
        const found = sectionsOf(page).filter(section => section.title === title);
        return found.length > 0 ? found[0] : null;
    }

    function verifySectionGeometry(section, label) {
        verify(section !== null, label + " section must exist");
        verify(section.height >= 48, label + " must reserve its header height, got " + section.height);
        verify(!section.contentWrapperItem.clip, label + " expanded content must not be clipped");
        verify(section.contentWrapperItem.height >= section.sectionContentItem.implicitHeight - 2,
            label + " wrapper must track its content: wrapper=" + section.contentWrapperItem.height
            + " content=" + section.sectionContentItem.implicitHeight);
    }

    function test_control_center_sections_do_not_overlap() {
        testCase.content.openPage("control-center");
        tryVerify(() => testCase.content.contentLoader.item !== null, 3000);
        const page = testCase.content.contentLoader.item;
        const sections = sectionsOf(page).sort((a, b) => a.y - b.y);
        const names = sections.map(section => section.title);
        compare(names.length, 2, "Control Center must own exactly two sections: " + names);
        verify(names.indexOf("Control Center toggles") !== -1, "Control Center toggles section is missing: " + names);
        verify(names.indexOf("Related settings") !== -1,
            "Action Center toggles must stay on Control Center: " + names);
        for (const section of sections) verifySectionGeometry(section, section.title);
        for (let i = 1; i < sections.length; i++) {
            const prior = sections[i - 1];
            const current = sections[i];
            const gap = current.y - (prior.y + prior.height);
            verify(gap >= -2, "sections must not overlap: " + prior.title + "/" + current.title
                + " gap=" + gap + " priorY=" + prior.y + " priorH=" + prior.height
                + " currentY=" + current.y);
        }
    }

    function test_repeated_toggle_rows_reserve_their_height() {
        testCase.content.openPage("control-center");
        tryVerify(() => testCase.content.contentLoader.item !== null, 3000);
        const page = testCase.content.contentLoader.item;
        const section = sectionNamed(page, "Control Center toggles");
        verifySectionGeometry(section, "Control Center toggles");
        const lists = collectItems(section, item => item.items !== undefined && item.implicitHeight > 0);
        verify(lists.length > 0, "Action Center must expose a GroupedList");
        verify(section.implicitHeight >= 16 * 30,
            "16 repeated toggles must reserve their rows: " + lists[0].implicitHeight);
    }

    function test_config_backups_rows_are_not_clipped() {
        testCase.content.openPage("config-backups");
        tryVerify(() => testCase.content.contentLoader.item !== null, 3000);
        const page = testCase.content.contentLoader.item;
        const section = sectionNamed(page, "Backups");
        verifySectionGeometry(section, "Backups");
        const lists = collectItems(section, item => item.items !== undefined && item.implicitHeight > 0);
        verify(lists.length > 0, "Backups must expose a GroupedList for its rows");
        for (const list of lists) {
            verify(list.height >= list.implicitHeight - 2,
                "backup rows must not be clipped: height=" + list.height
                + " implicit=" + list.implicitHeight);
        }
    }

    function test_wifi_available_networks_has_a_visible_empty_state() {
        testCase.content.openPage("wifi");
        tryVerify(() => testCase.content.contentLoader.item !== null, 3000);
        const page = testCase.content.contentLoader.item;
        const section = page.availableSectionItem;
        verifySectionGeometry(section, "Available networks");
        const empty = page.emptyStateItem;
        verify(empty !== undefined && empty !== null, "Wi-Fi must expose its empty-state label");
        if (Network.friendlyWifiNetworks.length === 0) {
            tryVerify(() => empty.height >= 48, 1000);
            verify(empty.visible, "the Wi-Fi empty-state message must be visible");
            verify(empty.text.length > 0, "the Wi-Fi empty-state message must be readable");
        }
    }

    function test_notifications_dnd_has_a_valid_icon_and_full_height() {
        testCase.content.openPage("notifications");
        tryVerify(() => testCase.content.contentLoader.item !== null, 3000);
        const page = testCase.content.contentLoader.item;
        const section = sectionNamed(page, "Do Not Disturb");
        verifySectionGeometry(section, "Do Not Disturb");
        compare(section.icon, "notifications_off", "DND must use a valid Material symbol");
        const icons = collectItems(section,
            item => item.text === "notifications_off" && item.iconSize !== undefined);
        verify(icons.length > 0, "the DND section must paint its header icon");
        verify(icons[0].visible, "the DND header icon must be visible");
        verify(icons[0].iconSize >= 16, "the DND header icon must be legible");
        const invalid = collectItems(page.contentColumnItem,
            item => item.iconSize !== undefined && item.text === "notifications_none");
        compare(invalid.length, 0, "notifications_none is not a valid Material symbol");
    }

    function test_nav_sections_have_the_predictable_order() {
        const sidebar = testCase.content.sidebarItem;
        const ids = sidebar.navSections.map(section => section.id);
        compare(JSON.stringify(ids),
            JSON.stringify(["account", "connectivity", "appearance", "shell-dock",
                            "desktop", "system", "about"]),
            "nav sections must follow the agreed order: " + ids);
        const appearance = sidebar.navSections.find(section => section.id === "appearance");
        verify(appearance.title === "Display & Appearance",
            "the third nav section must be Display & Appearance");
        const shellDock = sidebar.navSections.find(section => section.id === "shell-dock");
        verify(shellDock !== undefined, "shell-dock section must exist");
        verify(shellDock.title === "Shell & Dock", "shell-dock must be titled Shell & Dock");
        for (const group of ["shell-dock", "spotlight"]) {
            verify(shellDock.groups.indexOf(group) !== -1,
                group + " must be grouped under Shell & Dock");
        }
    }

    function collectTreeRows(item, out) {
        for (const child of (item.children ?? [])) {
            const name = child.objectName ?? "";
            if (name.indexOf("settingsNavResult-") === 0) out.push(child);
            testCase.collectTreeRows(child, out);
        }
    }

    function findTreeNode(nodes, predicate) {
        for (const node of nodes) {
            if (predicate(node)) return node;
            const found = testCase.findTreeNode(node.children ?? [], predicate);
            if (found !== null) return found;
        }
        return null;
    }

    // A single-character query expands the whole result tree. The sidebar's
    // content height used to walk every delegate, which turned the rebuild
    // into a layout feedback loop and blocked the UI for minutes. Keep a
    // generous wall-clock guard so that regression cannot pass silently.
    function test_broad_search_does_not_stall_the_sidebar() {
        const sidebar = testCase.content.sidebarItem;
        const field = testCase.content.searchFieldItem;
        const started = Date.now();
        field.text = "e";
        tryVerify(() => sidebar.flatTreeRows.length > 10, 3000);
        wait(300);
        const elapsed = Date.now() - started;
        verify(elapsed < 6000, "a broad settings query must not stall layout; took " + elapsed + "ms");
        verify(sidebar.paneFlickableItem.contentHeight > 0,
            "the sidebar must report a scrollable height for the result tree");
        field.text = "";
    }

    function test_search_tree_accepts_a_metadata_page_node() {
        const sidebar = testCase.content.sidebarItem;
        const field = testCase.content.searchFieldItem;
        field.text = "calendar";
        tryVerify(() => sidebar.searchTree.length > 0, 2000);
        const page = sidebar.searchTree.find(node => node.nodeId === "page:date-time");
        verify(page !== undefined, "calendar must find the Date & time page node");
        sidebar.acceptTreeNode(page);
        compare(testCase.content.selectedPageId, "date-time",
            "activating a page node must select its page");
        field.text = "";
    }

    function test_search_tree_rows_render_and_deep_link_the_option() {
        const sidebar = testCase.content.sidebarItem;
        const field = testCase.content.searchFieldItem;
        field.text = "codec";
        tryVerify(() => sidebar.searchTree.length > 0, 2000);

        const rows = [];
        testCase.collectTreeRows(sidebar, rows);
        verify(rows.length > 0, "the sidebar must render the search tree");
        verify(rows.some(row => row.objectName.indexOf("settingsNavResult-option:cast:Codec") !== -1),
            "the Codec option must appear as a tree leaf: " + rows.map(row => row.objectName));

        const codec = testCase.findTreeNode(sidebar.searchTree,
            node => node.result && node.result.rawLabel === "Codec");
        verify(codec !== null, "the tree must keep the original hit at the leaf");
        testCase.capturedTarget = null;
        sidebar.acceptResult(codec.result);
        tryVerify(() => testCase.capturedTarget !== null
            && testCase.capturedTarget.page === "cast", 2000);
        compare(testCase.capturedTarget.label, "Codec", "the raw catalog label must be deep-linked");
        compare(testCase.capturedTarget.section, "Stream", "the raw section must be deep-linked");

        field.text = "";
    }

    function test_search_tree_expands_collapses_and_keyboard_scroll() {
        const sidebar = testCase.content.sidebarItem;
        const field = testCase.content.searchFieldItem;
        field.text = "codec";
        tryVerify(() => sidebar.searchTree.length > 0, 2000);

        const before = sidebar.visibleTreeRowIds();
        verify(before.length > 0, "there must be visible tree rows");
        verify(sidebar.isTreeNodeExpanded("page:cast"), "page nodes start expanded");
        sidebar.toggleTreeNode("page:cast");
        const collapsed = sidebar.visibleTreeRowIds();
        compare(collapsed.length, 1, "collapsing a page must leave only its own re-expand row");
        compare(collapsed[0], "page:cast");
        sidebar.toggleTreeNode("page:cast");
        compare(sidebar.visibleTreeRowIds().length, before.length, "expanding restores the subtree");

        const index = sidebar.activeTreeResultIndex;
        sidebar.moveTreeSelection(1);
        verify(sidebar.activeTreeResultIndex !== index, "Down must move the tree selection");
        const nodeId = sidebar.visibleTreeRowIds()[sidebar.activeTreeResultIndex];
        verify(sidebar.navRowGeometry(nodeId) !== null, "the selected tree row must be measurable");
        field.text = "";
    }

    function test_search_tree_preserves_page_search_and_hides_when_cleared() {
        const sidebar = testCase.content.sidebarItem;
        const field = testCase.content.searchFieldItem;
        field.text = "wifi";
        verify(sidebar.visiblePageIds().indexOf("wifi") !== -1,
            "the page-only API must keep working while the tree is active");
        const rows = [];
        testCase.collectTreeRows(sidebar, rows);
        verify(rows.length > 0, "a page query must also show tree rows");

        field.text = "";
        const cleared = [];
        testCase.collectTreeRows(sidebar, cleared);
        compare(cleared.length, 0, "clearing the query must restore the ordinary nav list");
        verify(sidebar.pageVisible("wifi"), "ordinary nav rows must come back");
    }

    function test_search_tree_rows_fit_the_narrow_sidebar() {
        testCase.content.width = 520;
        wait(50);
        testCase.content.toggleSidebar();
        const sidebar = testCase.content.sidebarItem;
        const field = testCase.content.searchFieldItem;
        field.text = "codec";
        tryVerify(() => sidebar.searchTree.length > 0, 2000);
        const rows = [];
        testCase.collectTreeRows(sidebar, rows);
        verify(rows.length > 0, "the tree must be visible in narrow mode");
        for (const row of rows)
            verify(row.x + row.width <= sidebar.width + 1,
                "tree rows must not overflow the narrow sidebar: " + row.objectName);
        field.text = "";
    }

    function test_search_tree_visual_rows_are_indented_and_have_no_cards() {
        const sidebar = testCase.content.sidebarItem;
        const field = testCase.content.searchFieldItem;
        field.text = "codec";
        tryVerify(() => sidebar.searchTree.length > 0, 2000);
        const rows = [];
        testCase.collectTreeRows(sidebar, rows);

        const rowFor = id => rows.find(row => row.objectName === "settingsNavResult-" + id);
        const page = rowFor("page:cast");
        const section = rowFor("section:cast:Stream");
        const option = rowFor("option:cast:Codec");
        verify(page && section && option, "the page, section and option rows must all render");
        const marginOf = row => row.contentItem ? row.contentItem.anchors.leftMargin : -1;
        verify(marginOf(page) < marginOf(section) && marginOf(section) < marginOf(option),
            "deeper tree rows must be indented further: " + [marginOf(page), marginOf(section), marginOf(option)]);
        for (const row of rows) {
            const controls = collectItems(row, item => item.hasControl !== undefined);
            compare(controls.length, 0, "the sidebar tree must not use the launcher's inline option cards");
        }
        field.text = "";
    }

    function test_profile_layout_keeps_identity_and_presets() {
        testCase.content.openPage("profile");
        tryVerify(() => testCase.content.contentLoader.item !== null, 3000);
        const page = testCase.content.contentLoader.item;
        const titles = collectItems(page.contentColumnItem,
            item => typeof item.title === "string" && item.title.length > 0).map(item => item.title);
        verify(titles.indexOf("Presets") !== -1, "Presets must stay on the Profile page: " + titles);
        verify(titles.indexOf("Identity") !== -1,
            "Identity must stay in the Avatar section or its own section: " + titles);
        // Distro/Uptime are legitimate options of the "Description text"
        // selector; they must never be promoted to standalone buttons.
        const labelled = item => {
            for (let parent = item.parent; parent; parent = parent.parent) {
                if (parent.text === "Description text" || parent.title === "Description text") return true;
            }
            return false;
        };
        const stray = collectItems(page.contentColumnItem, item =>
            (item.buttonText === "Distro" || item.buttonText === "Uptime") && !labelled(item));
        compare(stray.length, 0, "Profile must not render stray Distro/Uptime buttons");
    }
}
