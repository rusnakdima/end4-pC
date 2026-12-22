import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/**
 * Compact search row for a settings list: search glyph, text field and a
 * clear button that only exists while there is something to clear.
 *
 * Purely declarative on purpose - the owning page keeps the filter string
 * (through the `text` alias) and decides which rows to show, so the same
 * field serves Available/Saved network lists and Paired/Nearby devices.
 */
Item {
    id: root

    property alias text: field.text
    property string placeholderText: ""

    implicitHeight: 36
    Layout.fillWidth: true

    Rectangle {
        anchors.fill: parent
        radius: Appearance.rounding.small
        color: Appearance.colors.colLayer2
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 4
        spacing: 6

        MaterialSymbol {
            text: "search"
            iconSize: 16
            color: Appearance.colors.colOnSurfaceVariant
        }

        ToolbarTextField {
            id: field
            colBackground: "transparent"
            padding: 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            placeholderText: root.placeholderText
        }

        IconToolbarButton {
            text: "close"
            visible: field.text.length > 0
            onClicked: field.text = ""
        }
    }
}
