pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.services

RowLayout {
    id: root

    signal activated()

    Layout.fillWidth: true
    Layout.topMargin: 4
    Layout.bottomMargin: 6
    spacing: 6

    function tabIds() {
        const ids = ["all"];
        const enabled = Config.options.search.tabs.enabledCategories;
        for (let i = 0; i < enabled.length; i++)
            ids.push(enabled[i]);
        return ids;
    }

    function forceFocus() {
        root.forceActiveFocus();
    }

    function moveSelection(delta) {
        const ids = root.tabIds();
        if (ids.length === 0) return;
        let index = ids.indexOf(String(LauncherSearch.activeCategory));
        if (index < 0) index = 0;
        const next = (index + delta + ids.length) % ids.length;
        LauncherSearch.setActiveCategory(ids[next]);
    }

    function labelFor(id) {
        switch (id) {
        case "all": return Translation.tr("All")
        case "apps": return Translation.tr("Apps")
        case "links": return Translation.tr("Links")
        case "commands": return Translation.tr("Commands")
        case "folders": return Translation.tr("Folders")
        case "media": return Translation.tr("Media")
        default: return String(id ?? "")
        }
    }

    Repeater {
        model: root.tabIds()
        delegate: Rectangle {
            id: tab
            required property string modelData
            readonly property bool selected: LauncherSearch.activeCategory === tab.modelData

            Layout.fillWidth: true
            implicitHeight: 26
            radius: 13
            color: tab.selected ? Appearance.colors.colPrimary : Appearance.colors.colSurfaceContainerHigh

            Text {
                anchors.centerIn: parent
                text: root.labelFor(tab.modelData)
                color: tab.selected ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurfaceVariant
                font.pixelSize: Appearance.font.pixelSize.small
                elide: Text.ElideRight
            }

            MouseArea {
                anchors.fill: parent
                onClicked: {
                    LauncherSearch.setActiveCategory(tab.modelData);
                    root.activated();
                }
            }
        }
    }
}
