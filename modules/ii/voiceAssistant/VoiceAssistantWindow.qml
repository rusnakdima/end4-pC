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
 *
 * A regular top-level window like Advanced Paste: the Hyprland window rule
 * for title "Voice Assistant" (float + pin, see keybinds-snippet.lua) keeps
 * it floating at the configured size on every workspace, and dragging the
 * header moves it natively via startSystemMove(). Created fresh by the
 * shell Loader on open and shown in onCompleted, like PeekPanel.
 */
Window {
    id: root

    title: "Voice Assistant"
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    color: "transparent"
    visible: false
    width: Config.options.voiceAssistant.windowWidth
    height: Config.options.voiceAssistant.windowHeight
    minimumWidth: width
    maximumWidth: width
    minimumHeight: height
    maximumHeight: height

    onClosing: event => {
        VoiceAssistant.closeChat();
    }

    Component.onCompleted: {
        root.show();
        root.requestActivate();
        // Only the initial spawn is anchored (bottom-right of the current
        // screen). After that the compositor owns the position and the
        // user moves the window by dragging its header.
        Qt.callLater(() => {
            const geometry = root.screen?.geometry;
            if (geometry) {
                root.x = geometry.x + geometry.width - root.width - 24;
                root.y = geometry.y + geometry.height - root.height - 24;
            }
        });
    }

    Rectangle {
        id: card
        anchors.fill: parent
        radius: Appearance.rounding.large
        color: Appearance.colors.colUiBackground
        border.width: 1
        border.color: Appearance.colors.colOutlineVariant
        clip: true

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        Rectangle {
            z: 1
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
                    // Mirror the service state so the surface clearly says it
                    // is listening before a transcript arrives. The "Listening..."
                    // key already exists in every shipped locale.
                    text: VoiceAssistant.state === "listening"
                        ? Translation.tr("Listening...")
                        : (SpeechToText.transcribing
                            ? Translation.tr("Transcribing...")
                            : Translation.tr("Assistant"))
                    font.pixelSize: Appearance.font.pixelSize.large
                    color: Appearance.m3colors.m3onSurface
                }
                // Drag here to move the window like any normal window.
                MouseArea {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    cursorShape: Qt.SizeAllCursor
                    onPressed: root.startSystemMove()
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

        // Recorder failures must be visible here: a backend error or a
        // missing microphone otherwise looks like a stuck "Listening...".
        Rectangle {
            z: 1
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.topMargin: 4
            visible: SpeechToText.error.trim().length > 0
            radius: Appearance.rounding.small
            color: Appearance.colors.colErrorContainer
            implicitHeight: errorText.implicitHeight + 16

            StyledText {
                id: errorText
                anchors.fill: parent
                anchors.margins: 8
                text: SpeechToText.error
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colOnErrorContainer
            }
        }

        StyledListView {
            id: messageList
            property bool stickToBottom: true
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            topMargin: 8
            bottomMargin: 8
            spacing: 10
            cacheBuffer: 400
            animateAppearance: false
            model: ScriptModel {
                values: Ai.messageIDs.filter(id => Ai.messageByID[id]?.visibleToUser ?? true)
            }
            function scrollToBottom() {
                if (!stickToBottom) return;
                const maxY = Math.max(0, contentHeight - height + topMargin + bottomMargin);
                // Only advance downward during streaming so a transient
                // markdown/table re-layout collapse never snaps the view up.
                if (maxY > contentY) {
                    contentY = maxY;
                } else if (contentHeight <= height) {
                    contentY = 0;
                }
            }
            Timer {
                id: scrollSettleTimer
                interval: 40
                repeat: false
                onTriggered: messageList.scrollToBottom()
            }
            onMovementEnded: {
                const maxY = Math.max(0, contentHeight - height + topMargin + bottomMargin);
                stickToBottom = contentY >= maxY - 24;
            }
            onCountChanged: {
                stickToBottom = true;
                scrollSettleTimer.restart();
            }
            onContentHeightChanged: {
                if (stickToBottom) scrollSettleTimer.restart();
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

        Rectangle {
            z: 1
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.bottomMargin: 4
            visible: VoiceAssistant.state === "listening" && VoiceAssistant.liveTranscript.length > 0
            radius: Appearance.rounding.small
            color: Appearance.colors.colPrimaryContainer
            implicitHeight: livePhraseRow.implicitHeight + 16

            RowLayout {
                id: livePhraseRow
                anchors.fill: parent
                anchors.margins: 8
                spacing: 8
                MaterialSymbol {
                    text: "graphic_eq"
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colOnPrimaryContainer
                }
                StyledText {
                    Layout.fillWidth: true
                    text: VoiceAssistant.liveTranscript
                    wrapMode: Text.Wrap
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnPrimaryContainer
                }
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
}
