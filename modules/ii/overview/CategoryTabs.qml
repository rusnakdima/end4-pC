pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

RowLayout {
    id: root

    signal activated()

    Layout.fillWidth: true
    Layout.topMargin: 4
    Layout.bottomMargin: 6
    spacing: 6

    FontMetrics {
        id: labelMetrics
        font.pixelSize: Appearance.font.pixelSize.small
    }

    function labeledWidth(id) {
        return 18 + 4 + labelMetrics.advanceWidth(root.labelFor(id)) + 24; // icon + gap + text + padding
    }

    readonly property real labeledTotalWidth: {
        const ids = root.tabIds();
        let total = 0;
        for (const id of ids)
            total += root.labeledWidth(id);
        return total + Math.max(0, ids.length - 1) * root.spacing;
    }

    // The strip's own width shrinks to icon pills once labels hide, so
    // deciding from it would latch: the labels could never come back. The
    // window width does not depend on this row. The popup is content sized,
    // so a strip that fits may still widen it; when it does not fit, the
    // icon-only pills keep it narrow. 64 is the popup's horizontal padding.
    property real availableWidth: (root.Window?.width ?? 0) - 64

    // All labels or none: a truncated "Com..." is worse than a bare icon.
    readonly property bool labelsFit: root.availableWidth >= root.labeledTotalWidth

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
        case "emojis": return Translation.tr("Emojis")
        case "clipboard": return Translation.tr("Clipboard")
        case "folders": return Translation.tr("Folders")
        case "media": return Translation.tr("Media")
        case "settings": return Translation.tr("Settings")
        default: return String(id ?? "")
        }
    }

    function iconFor(id) {
        switch (id) {
        case "apps": return "apps"
        case "links": return "travel_explore"
        case "commands": return "terminal"
        case "emojis": return "add_reaction"
        case "clipboard": return "content_paste_search"
        case "folders": return "folder_open"
        case "media": return "play_circle"
        case "settings": return "settings"
        default: return "search"
        }
    }

    Repeater {
        model: root.tabIds()
        delegate: Rectangle {
            id: tab
            required property string modelData
            readonly property bool selected: LauncherSearch.activeCategory === tab.modelData

            Layout.fillWidth: false
            Layout.preferredWidth: root.labelsFit ? root.labeledWidth(tab.modelData) : 36
            Layout.alignment: Qt.AlignHCenter
            implicitHeight: 26
            radius: 13
            color: tab.selected ? Appearance.colors.colTertiaryContainer : Appearance.colors.colSurfaceContainerHigh

            Row {
                anchors.centerIn: parent
                spacing: 4
                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    iconSize: 18
                    text: root.iconFor(tab.modelData)
                    color: tab.selected ? Appearance.colors.colOnTertiaryContainer
                                        : Appearance.colors.colOnSurfaceVariant
                }
                Text {
                    objectName: "tabLabel"
                    visible: root.labelsFit
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.labelFor(tab.modelData)
                    color: tab.selected ? Appearance.colors.colOnTertiaryContainer
                                        : Appearance.colors.colOnSurfaceVariant
                    font.pixelSize: Appearance.font.pixelSize.small
                }
            }

            MouseArea {
                anchors.fill: parent
                // Icon-only pills still need a spoken name for screen readers.
                Accessible.role: Accessible.Button
                Accessible.name: root.labelFor(tab.modelData)
                onClicked: {
                    LauncherSearch.activateCategory(tab.modelData);
                    root.activated();
                }
            }
        }
    }
}
