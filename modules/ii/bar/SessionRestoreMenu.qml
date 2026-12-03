pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import Quickshell

/** Themed click menu: save the current layout or restore a named session. */
PopupWindow {
    id: root
    signal menuClosed()

    color: "transparent"
    implicitWidth: menuBackground.implicitWidth + Appearance.sizes.elevationMargin * 2
    implicitHeight: menuBackground.implicitHeight + Appearance.sizes.elevationMargin * 2

    function saveCurrent() {
        if (!SessionRestore.available || SessionRestore.busy) return;
        if (nameField.text.trim() === "") return;
        SessionRestore.save(nameField.text);
        root.menuClosed();
    }

    Component.onCompleted: {
        root.visible = true;
        GlobalFocusGrab.addDismissable(root);
        SessionRestore.refresh();
    }
    Component.onDestruction: GlobalFocusGrab.removeDismissable(root)

    Connections {
        target: GlobalFocusGrab
        function onDismissed() { root.menuClosed() }
    }

    StyledRectangularShadow { target: menuBackground }

    Rectangle {
        id: menuBackground
        anchors.centerIn: parent
        color: Appearance.colors.colUiPopupBackground
        radius: Appearance.rounding.normal
        border.width: 1
        border.color: Appearance.colors.colLayer0Border
        implicitWidth: menuColumn.implicitWidth + 16
        implicitHeight: menuColumn.implicitHeight + 16
        focus: true
        Keys.onEscapePressed: root.menuClosed()

        WindowGlass {
            anchors.fill: parent
            glassEnabled: (parent?.color.a ?? 0) > 0
            cardRadius: parent?.radius ?? 0
            tint: parent?.color ?? "transparent"
        }

        ColumnLayout {
            id: menuColumn
            anchors.centerIn: parent
            spacing: 6

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Session restore")
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.Medium
                color: Appearance.colors.colOnSurface
            }

            StyledText {
                Layout.fillWidth: true
                Layout.maximumWidth: 320
                visible: !SessionRestore.available || SessionRestore.error !== ""
                text: !SessionRestore.available
                    ? Translation.tr("Install hypr-persist with yay to save sessions")
                    : SessionRestore.error
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colError
                wrapMode: Text.WordWrap
            }

            RowLayout {
                Layout.fillWidth: true
                visible: SessionRestore.busy
                spacing: 8

                MaterialLoadingIndicator {
                    Layout.alignment: Qt.AlignVCenter
                    implicitSize: 18
                    loading: SessionRestore.busy
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Working…")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }

            Repeater {
                model: SessionRestore.sessions
                delegate: RippleButton {
                    id: sessionRow
                    required property var modelData
                    Layout.fillWidth: true
                    implicitWidth: 240
                    implicitHeight: 34
                    buttonRadius: Appearance.rounding.small
                    enabled: !SessionRestore.busy && SessionRestore.available

                    contentItem: RowLayout {
                        spacing: 8
                        MaterialSymbol {
                            Layout.alignment: Qt.AlignVCenter
                            text: "restart_alt"
                            iconSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: sessionRow.modelData.name
                            elide: Text.ElideRight
                            color: Appearance.colors.colOnSurface
                            font.pixelSize: Appearance.font.pixelSize.small
                        }
                        RippleButton {
                            id: deleteButton
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: 28
                            implicitHeight: 28
                            buttonRadius: Appearance.rounding.small
                            enabled: !SessionRestore.busy && SessionRestore.available
                            contentItem: MaterialSymbol {
                                text: "delete"
                                iconSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colError
                            }
                            onClicked: {
                                SessionRestore.remove(sessionRow.modelData.name);
                                root.menuClosed();
                            }
                        }
                    }

                    onClicked: {
                        SessionRestore.restore(sessionRow.modelData.name);
                        root.menuClosed();
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                visible: SessionRestore.available && SessionRestore.sessions.length === 0
                text: Translation.tr("No saved sessions yet")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }

            StyledText {
                Layout.fillWidth: true
                Layout.maximumWidth: 320
                visible: SessionRestore.available && SessionRestore.sessions.length > 0
                text: Translation.tr("Restoring reopens the saved apps.")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
                wrapMode: Text.WordWrap
            }

            RowLayout {
                Layout.fillWidth: true
                visible: SessionRestore.available
                spacing: 6

                MaterialTextField {
                    id: nameField
                    Layout.fillWidth: true
                    implicitWidth: 150
                    enabled: !SessionRestore.busy
                    placeholderText: Translation.tr("New session name")
                    onAccepted: root.saveCurrent()
                }

                RippleButton {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 34
                    implicitHeight: 34
                    buttonRadius: Appearance.rounding.small
                    enabled: !SessionRestore.busy && nameField.text.trim() !== ""
                    contentItem: MaterialSymbol {
                        text: "save"
                        iconSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colPrimary
                    }
                    onClicked: root.saveCurrent()
                }
            }
        }
    }
}
