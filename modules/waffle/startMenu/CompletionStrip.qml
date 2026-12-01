pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.waffle.looks

// Compact command/path suggestions shown under the start-menu search field.
RowLayout {
    id: root

    property var entries: LauncherSearch.completions
    property var searchInput: null

    spacing: 8
    implicitHeight: 28
    Layout.fillWidth: true

    Repeater {
        model: Math.min(root.entries.length, 5)

        delegate: Rectangle {
            id: chip
            required property int index

            implicitHeight: 24
            implicitWidth: label.implicitWidth + 16
            radius: 12
            color: area.containsMouse ? Looks.colors.bg2Hover : Looks.colors.inputBg
            border.width: 1
            border.color: Looks.colors.bg2Border

            Text {
                id: label
                anchors.centerIn: parent
                text: root.entries[chip.index]?.display ?? ""
                color: Looks.colors.fg
                font.pixelSize: Looks.font.pixelSize.normal
            }

            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    LauncherSearch.acceptCompletion(chip.index);
                    if (root.searchInput)
                        root.searchInput.forceActiveFocus();
                }
            }
        }
    }
}
