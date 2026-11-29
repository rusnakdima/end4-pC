pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.waffle.looks

FooterRectangle {
    id: root

    property real horizontalPadding: 32
    property real verticalPadding: 16
    property bool searching: text.length > 0
    property alias searchInput: searchInput
    property alias text: searchInput.text
    implicitHeight: outline.implicitHeight + verticalPadding * 2 + (completionStrip.visible ? completionStrip.implicitHeight + 4 : 0)

    signal accepted()

    Component.onCompleted: forceFocus()
    function forceFocus() {
        searchInput.forceActiveFocus();
    }

    focus: true
    color: searching ? Looks.colors.bgPanelBody : Looks.colors.bgPanelFooter

    Behavior on horizontalPadding {
        enabled: Config.options.waffles.tweaks.smootherSearchBar
        animation: Looks.transition.move.createObject(this)
    }
    Behavior on verticalPadding {
        enabled: Config.options.waffles.tweaks.smootherSearchBar
        animation: Looks.transition.move.createObject(this)
    }

    Rectangle {
        id: outline
        anchors {
            left: parent.left
            right: parent.right
            leftMargin: root.horizontalPadding
            rightMargin: root.horizontalPadding
            verticalCenter: parent.verticalCenter
        }
        implicitHeight: 32
        color: "transparent"
        radius: height / 2
        border.width: 1
        border.color: Looks.colors.bg2Border
    }

    Rectangle {
        id: searchInputBg
        anchors.fill: outline
        anchors.margins: 1
        radius: height / 2
        color: Looks.colors.inputBg

        RowLayout {
            anchors.fill: parent
            spacing: 11

            WAppIcon {
                Layout.leftMargin: 14
                iconName: "system-search"
                separateLightDark: true
                implicitSize: 18
            }

            WTextInput {
                id: searchInput
                focus: true
                Layout.fillWidth: true

                WText {
                    anchors {
                        left: parent.left
                        verticalCenter: parent.verticalCenter
                    }
                    color: Looks.colors.accentUnfocused
                    text: Translation.tr("Search for apps") // should also have "", settings, and documents" but we don't have those
                    visible: searchInput.text.length === 0
                    font.pixelSize: Looks.font.pixelSize.large
                }

                onAccepted: {
                    root.accepted();
                }
            }
        }
    }

    CompletionStrip {
        id: completionStrip
        anchors {
            top: outline.bottom
            topMargin: 4
            left: outline.left
            right: outline.right
        }
        visible: LauncherSearch.completions.length > 0
        searchInput: root.searchInput
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.IBeamCursor
        acceptedButtons: Qt.NoButton
    }
}
