import QtQuick
import QtTest
import qs.services

TestCase {
    id: testCase
    name: "SettingsOptionCatalog"
    when: true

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
