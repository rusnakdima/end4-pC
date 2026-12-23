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
        compare(tabs.labelFor("emojis"), Translation.tr("Emojis"));
        compare(tabs.labelFor("clipboard"), Translation.tr("Clipboard"));
        compare(tabs.labelFor("settings"), Translation.tr("Settings"));
        compare(tabs.iconFor("apps"), "apps");
        compare(tabs.iconFor("emojis"), "add_reaction");
        compare(tabs.iconFor("clipboard"), "content_paste_search");
        compare(tabs.iconFor("settings"), "settings");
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
        compare(repeater.count, tabs.tabIds().length);
        compare(repeater.itemAt(0).modelData, "all");
        tabs.destroy();
    }

    function findChildNamed(item, name) {
        for (const child of item.children) {
            if (child.objectName === name) return child;
            const nested = findChildNamed(child, name);
            if (nested !== null) return nested;
        }
        return null;
    }

    function test_labels_adapt_to_available_width() {
        const component = Qt.createComponent("modules/ii/overview/CategoryTabs.qml");
        tryCompare(component, "status", Component.Ready, 3000);
        // No parent: a child of the (invisible) test case would have its
        // visible flag forced false, and this test reads the label's own.
        const tabs = component.createObject(null);
        verify(tabs !== null);
        let repeater = null;
        for (let i = 0; i < tabs.children.length; i++) {
            if (tabs.children[i] instanceof Repeater) {
                repeater = tabs.children[i];
                break;
            }
        }
        verify(repeater !== null);
        const label = findChildNamed(repeater.itemAt(0), "tabLabel");
        verify(label !== null);
        // Room for every label: the pill shows icon + text.
        tabs.availableWidth = tabs.labeledTotalWidth + 100;
        verify(tabs.labelsFit);
        verify(label.visible);
        // Too narrow: all labels hide together.
        tabs.availableWidth = 10;
        verify(!tabs.labelsFit);
        verify(!label.visible);
        // And back: deciding from the strip's own width latched at the
        // icon-only fixed point, an independent width must not.
        tabs.availableWidth = tabs.labeledTotalWidth + 100;
        verify(tabs.labelsFit);
        verify(label.visible);
        tabs.destroy();
    }
}
