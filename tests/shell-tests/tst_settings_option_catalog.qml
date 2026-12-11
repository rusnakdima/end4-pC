import QtQuick
import QtTest
import qs.services

TestCase {
    id: testCase
    name: "SettingsOptionCatalog"
    when: true

    property var capturedTarget: null

    Connections {
        target: GlobalStates
        function onSettingsTargetChanged() {
            if (GlobalStates.settingsTarget)
                testCase.capturedTarget = GlobalStates.settingsTarget;
        }
    }

    function test_catalog_has_entries_for_real_pages() {
        verify(SettingsOptionCatalog.entries.length > 100, "expected a full inventory");
        verify(SettingsOptionCatalog.byPage("bar").length > 0, "Bar page must have options");
        verify(SettingsOptionCatalog.byPage("all-settings").length > 0, "advanced block must have options");
    }

    function test_page_id_for_dashboard_display_names() {
        compare(SettingsOptionCatalog.pageIdFor("Bar"), "bar");
        compare(SettingsOptionCatalog.pageIdFor("Desktop"), "desktop");
        compare(SettingsOptionCatalog.pageIdFor("Hyprland"), "hyprland-layout");
        compare(SettingsOptionCatalog.pageIdFor("No such page"), "all");
    }

    function test_every_entry_has_a_page_and_label() {
        for (const entry of SettingsOptionCatalog.entries) {
            verify(entry.label && entry.label.length > 0, "label: " + JSON.stringify(entry));
            verify(entry.pageId && entry.pageId.length > 0, "pageId: " + JSON.stringify(entry));
        }
    }

    function test_repeated_labels_are_distinct_entries() {
        const counts = new Map();
        for (const entry of SettingsOptionCatalog.entries) {
            counts.set(entry.label, (counts.get(entry.label) ?? 0) + 1);
        }
        let repeated = 0;
        for (const [label, count] of counts) {
            if (count > 1) repeated++;
        }
        verify(repeated > 0, "some labels repeat across pages");
        compare(SettingsOptionCatalog.entries.length, new Set(SettingsOptionCatalog.entries.map(
            entry => [entry.pageId, entry.section, entry.subsection, entry.label, entry.path].join("|"))).size);
    }

    function test_advanced_option_resolves_a_control() {
        const entry = SettingsOptionCatalog.entries.find(e => e.path === "windowSwitcher.cardWidth");
        verify(entry !== undefined, "card width must be catalogued");
        const control = SettingsOptionCatalog.controlFor(entry);
        verify(control !== null, "card width must have a control");
        compare(control.type, "spin");
    }

    function test_profile_display_name_is_found_by_both_search_limits() {
        // The launcher calls search() with two arguments, the in-Settings pane
        // with three (keybinds included). Both must see the same option.
        for (const limit of [8, 15]) {
            for (const includeKeybinds of [false, true]) {
                const results = SettingsSearchIndex.search("Display name", limit, includeKeybinds);
                const hit = results.find(r => r.path === "profile.displayName");
                verify(hit !== undefined, "Display name missing for limit=" + limit
                    + " keybinds=" + includeKeybinds + ": "
                    + JSON.stringify(results.map(r => r.label)));
                compare(hit.pageId, "profile");
                compare(hit.section, "Avatar");
                compare(hit.subsection, "Identity");
                compare(hit.kind, "option");
            }
        }
    }

    function test_settings_pane_shows_the_profile_option_with_breadcrumb() {
        const component = Qt.createComponent("modules/ii/settings/SettingsSearchPane.qml");
        compare(component.status, Component.Ready, component.errorString());
        const pane = component.createObject(null);
        pane.query = "Display name";
        pane.runSearch();
        const hit = pane.results.find(r => r.path === "profile.displayName");
        verify(hit !== undefined, "the in-Settings search must show Display name");
        const crumb = pane.breadcrumbOf(hit);
        verify(crumb.endsWith("Profile › Avatar › Identity"), "unexpected breadcrumb: " + crumb);
        pane.destroy();
    }

    function findChildNamed(item, name) {
        for (const child of item.children) {
            if (child.objectName === name) return child;
            const nested = findChildNamed(child, name);
            if (nested !== null) return nested;
        }
        return null;
    }

    function test_text_option_has_an_inline_editor() {
        const entry = SettingsOptionCatalog.entries.find(e => e.path === "profile.displayName");
        const control = SettingsOptionCatalog.controlFor(entry);
        verify(control !== null && control.type === "text", "Display name needs a text control");
        const inline = Qt.createComponent("modules/common/widgets/SettingInlineControl.qml")
            .createObject(testCase, { control: control });
        verify(inline !== null && inline.hasControl, "inline editor must be active");
        verify(findChildNamed(inline, "inlineText") !== null, "text control must render an editor");
        inline.destroy();
    }

    function test_accepting_a_settings_result_uses_raw_labels_for_deep_links() {
        const component = Qt.createComponent("modules/ii/settings/SettingsSearchPane.qml");
        compare(component.status, Component.Ready, component.errorString());
        const pane = component.createObject(null);
        const result = SettingsSearchIndex.search("Display name", 10)
            .find(r => r.path === "profile.displayName");
        verify(result !== undefined, "result must exist");
        const saved = GlobalStates.settingsTarget;
        testCase.capturedTarget = null;
        verify(pane.accept(result), "accept must succeed");
        // openSettingsAt() sets the target on the next event-loop turn, and an
        // open Settings pane may consume it immediately, so read it from the
        // signal instead of from the property.
        tryVerify(() => testCase.capturedTarget !== null, 3000);
        const target = testCase.capturedTarget;
        compare(target.page, "profile");
        // ContentPage.goTo() matches the raw QML title/text literals, not the
        // translated labels shown in the result row.
        compare(target.label, result.rawLabel);
        compare(target.section, result.rawSection);
        compare(target.subsection, result.rawSubsection);
        GlobalStates.settingsTarget = saved;
        testCase.capturedTarget = null;
        pane.destroy();
    }

    function test_accepting_a_section_result_targets_the_block_itself() {
        const component = Qt.createComponent("modules/ii/settings/SettingsSearchPane.qml");
        compare(component.status, Component.Ready, component.errorString());
        const pane = component.createObject(null);
        const hit = SettingsSearchIndex.search("idle", 10)
            .find(r => r.kind === "section" && r.pageId === "hyprland-behaviour");
        verify(hit !== undefined, "the Idle section hit must exist");
        const saved = GlobalStates.settingsTarget;
        testCase.capturedTarget = null;
        verify(pane.accept(hit), "accept must succeed");
        tryVerify(() => testCase.capturedTarget !== null, 3000);
        const target = testCase.capturedTarget;
        compare(target.page, "hyprland-behaviour");
        // ContentPage.goTo() expands and flashes the block when the label is
        // the section title itself.
        compare(target.label, "Idle");
        compare(target.section, "Idle");
        GlobalStates.settingsTarget = saved;
        testCase.capturedTarget = null;
        pane.destroy();
    }

    function test_config_path_does_not_find_the_profile_option() {
        const results = SettingsSearchIndex.search("profile.displayName", 15, true);
        verify(!results.some(r => r.path === "profile.displayName"),
            "config paths are metadata, not search text");
        const visible = SettingsSearchIndex.search("Display name", 15, true);
        verify(visible.some(r => r.path === "profile.displayName"),
            "visible label words must still find the Profile option");
    }

    function test_dashboard_section_target_can_be_opened() {
        const component = Qt.createComponent("modules/ii/settings/DashboardSettingsPage.qml");
        compare(component.status, Component.Ready, component.errorString());
        const pager = Qt.createQmlObject("import QtQuick 2.0; Item { property string searchQuery: \"\" }", testCase);
        const page = component.createObject(testCase, { pager: pager });
        verify(page !== null, "dashboard settings page must load");
        page.openSection("Bar", "Bar layout");
        compare(GlobalStates.dashboardGroup, "Bar");
        compare(page.pendingSection, "Bar layout");
        page.destroy();
        pager.destroy();
    }

    function test_dashboard_card_resolves_a_control() {
        const entry = SettingsOptionCatalog.entries.find(e => e.controlKey === "bar:Show Frame");
        verify(entry !== undefined, "dashboard card must be catalogued");
        verify(SettingsOptionCatalog.controlFor(entry) !== null, "dashboard card must have a control");
    }
}
