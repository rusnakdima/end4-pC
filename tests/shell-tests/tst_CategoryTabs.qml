import QtQuick
import QtTest
import qs.services
import qs.modules.common

TestCase {
    id: testCase
    name: "CategoryTabs"
    when: true

    function test_category_labels() {
        const component = Qt.createComponent("modules/ii/overview/CategoryTabs.qml");
        tryCompare(component, "status", Component.Ready, 3000);
        const tabs = component.createObject(testCase);
        verify(tabs !== null);
        compare(tabs.labelFor("all"), Translation.tr("All"));
        compare(tabs.labelFor("apps"), Translation.tr("Apps"));
        compare(tabs.labelFor("links"), Translation.tr("Links"));
        compare(tabs.labelFor("commands"), Translation.tr("Commands"));
        compare(tabs.labelFor("folders"), Translation.tr("Folders"));
        compare(tabs.labelFor("media"), Translation.tr("Media"));
        tabs.destroy();
    }

    function test_all_tab_is_always_present() {
        const component = Qt.createComponent("modules/ii/overview/CategoryTabs.qml");
        tryCompare(component, "status", Component.Ready, 3000);
        const tabs = component.createObject(testCase);
        verify(tabs !== null);
        let repeater = null;
        for (let i = 0; i < tabs.children.length; i++) {
            if (tabs.children[i] instanceof Repeater) {
                repeater = tabs.children[i];
                break;
            }
        }
        verify(repeater !== null);
        // All + every enabled category: the strip mirrors the config list.
        compare(repeater.count, 1 + Config.options.search.tabs.enabledCategories.length);
        compare(repeater.itemAt(0).modelData, "all");
        tabs.destroy();
    }
}
