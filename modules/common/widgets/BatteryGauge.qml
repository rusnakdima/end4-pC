import QtQuick
import qs.modules.common

Item {
    id: root
    property real value: 0
    property bool charging: false
    property bool showPercentage: true
    readonly property string percentageText: Math.round(root.value * 100) + "%"

    implicitWidth: 80
    implicitHeight: 30

    Rectangle {
        id: shell
        anchors.fill: parent
        radius: 6
        color: "transparent"
        border.width: 2
        border.color: Appearance.colors.colOnSurfaceVariant
    }

    Rectangle {
        id: tip
        anchors { verticalCenter: parent.verticalCenter; right: parent.right; rightMargin: -4 }
        width: 3
        height: 12
        radius: 2
        color: Appearance.colors.colOnSurfaceVariant
    }

    Item {
        anchors { fill: shell; margins: 3 }
        clip: true
        Rectangle {
            anchors { top: parent.top; bottom: parent.bottom; left: parent.left }
            width: parent.width * Math.max(0, Math.min(1, root.value))
            radius: 3
            color: root.charging ? Appearance.colors.colPrimary : Appearance.colors.colSecondary
            Behavior on width { NumberAnimation { duration: 200 } }
        }
    }

    Text {
        anchors.centerIn: parent
        visible: root.showPercentage
        text: root.percentageText
        color: Appearance.colors.colOnSurface
        font.pixelSize: 14
        font.bold: true
    }

    Text {
        anchors { right: parent.right; verticalCenter: parent.verticalCenter; rightMargin: 10 }
        visible: root.charging
        text: "⚡"
        color: Appearance.colors.colOnSurface
        font.pixelSize: 12
    }
}
