import QtQuick
import QtTest
import qs
import qs.services

TestCase {
    id: testCase
    name: "AllSettings"
    when: true

    function hasSection(item, title) {
        if (item === null || item === undefined) return false;
        if (item.title === title) return true;
        for (const child of (item.children ?? [])) {
            if (testCase.hasSection(child, title)) return true;
        }
        return false;
    }

    function test_catalog_paths_are_unique_and_hidden_keys_are_excluded() {
        verify(ConfigOptionCatalog.paths.length >= 15, "expected a useful advanced catalog");
        const seen = {};
        for (const path of ConfigOptionCatalog.paths) {
            verify(!seen[path], "duplicate catalog path: " + path);
            seen[path] = true;
        }
        for (const internal of ConfigOptionCatalog.hiddenPaths) {
            verify(ConfigOptionCatalog.paths.indexOf(internal) === -1,
                "internal key must not be rendered: " + internal);
        }
    }

    function test_all_settings_page_exposes_catalog_sections() {
        const component = Qt.createComponent("modules/ii/settings/pages/AllSettingsConfig.qml");
        compare(component.status, Component.Ready, component.errorString());
        const page = component.createObject(null, { width: 800, height: 600 });
        verify(page !== null, "All settings page failed to create");
        for (const section of ConfigOptionCatalog.sections) {
            verify(testCase.hasSection(page, section.title), "missing section: " + section.title);
        }
        verify(typeof page.resetAdvanced === "function", "page must expose resetAdvanced()");
        for (const path of ConfigOptionCatalog.paths) {
            verify(path in ConfigOptionCatalog.defaults, "missing default for " + path);
        }
        page.destroy();
    }
}
