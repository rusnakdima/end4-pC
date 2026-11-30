import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.sidebarLeft.aiChat
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import Quickshell.Hyprland

/**
 * Floating, always-on-top chat surface for the voice assistant.
 *
 * It shares the shell's Ai conversation, so a spoken message and the answer
 * are the same messages the left sidebar shows. There is no click-away close
 * and no backdrop: clicking another window leaves this one visible.
 */
Window {
    id: root

    title: "Voice Assistant"
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    color: Appearance.colors.colUiBackground
    visible: VoiceAssistant.chatVisible
    width: Config.options.voiceAssistant.windowWidth
    height: Config.options.voiceAssistant.windowHeight

    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? null
    x: root.screen ? root.screen.x + root.screen.width - root.width - 24 : 0
    y: root.screen ? root.screen.y + root.screen.height - root.height - 24 : 0

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 48
            color: Appearance.colors.colLayer2

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 8
                spacing: 10

                MaterialSymbol {
                    text: "auto_awesome"
                    iconSize: 22
                    color: Appearance.colors.colPrimary
                }
                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Assistant")
                    font.pixelSize: Appearance.font.pixelSize.large
                    color: Appearance.m3colors.m3onSurface
                }
                RippleButton {
                    implicitWidth: 32
                    implicitHeight: 32
                    buttonRadius: Appearance.rounding.small
                    onClicked: VoiceAssistant.closeChat()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "close"
                        iconSize: 20
                        color: Appearance.colors.colOnSurfaceVariant
                    }
                }
            }
        }

        StyledListView {
            id: messageList
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10
            model: ScriptModel {
                values: Ai.messageIDs.filter(id => Ai.messageByID[id]?.visibleToUser ?? true)
            }
            onCountChanged: Qt.callLater(positionViewAtEnd)
            onContentHeightChanged: {
                if (atYEnd) Qt.callLater(positionViewAtEnd);
            }
            delegate: AiMessage {
                required property var modelData
                required property int index
                width: messageList.width
                messageIndex: index
                messageData: Ai.messageByID[modelData]
                messageInputField: inputField
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 8
            Layout.rightMargin: 8
            Layout.topMargin: 4
            Layout.bottomMargin: 8
            spacing: 6

            RippleButton {
                Layout.alignment: Qt.AlignBottom
                implicitWidth: 40
                implicitHeight: 40
                buttonRadius: Appearance.rounding.small
                toggled: VoiceAssistant.state === "listening"
                onClicked: VoiceAssistant.toggle()
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: VoiceAssistant.state === "listening" ? "stop_circle" : "mic"
                    iconSize: 22
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }

            ScrollView {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(120, inputField.implicitHeight)
                StyledTextArea {
                    id: inputField
                    anchors.fill: parent
                    wrapMode: TextArea.Wrap
                    padding: 10
                    placeholderText: Translation.tr("Message the assistant...")
                    color: activeFocus ? Appearance.m3colors.m3onSurface : Appearance.m3colors.m3onSurfaceVariant
                    background: null
                }
            }

            RippleButton {
                Layout.alignment: Qt.AlignBottom
                implicitWidth: 40
                implicitHeight: 40
                buttonRadius: Appearance.rounding.small
                enabled: inputField.text.trim().length > 0
                toggled: enabled
                onClicked: {
                    const said = inputField.text.trim();
                    if (said.length === 0) return;
                    Ai.sendUserMessage(said);
                    inputField.clear();
                }
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "send"
                    iconSize: 22
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }
        }
    }
}
