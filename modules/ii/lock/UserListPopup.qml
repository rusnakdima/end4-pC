pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * Windows-style user list for the themed lock screen.
 *
 * Clicking an existing session asks logind to activate it (the current
 * session stays locked and untouched). Clicking a user that has no session
 * asks SDDM for its greeter, where that user can authenticate. Nothing here
 * ever unlocks the current session.
 */
Rectangle {
    id: root
    property bool open: false
    property string statusMessage: ""

    property var sessions: []
    property var users: []
    property string pendingAction: ""

    readonly property string seatPath: "/org/freedesktop/DisplayManager/Seat0"
    readonly property string seatInterface: "org.freedesktop.DisplayManager.Seat"

    implicitWidth: 340
    implicitHeight: Math.min(contentColumn.implicitHeight + 20, 420)
    radius: Appearance.rounding.normal
    color: Appearance.colors.colLayer1
    border.width: 1
    border.color: Appearance.colors.colOutlineVariant

    function refresh() {
        sessionBuffer.output = "";
        userBuffer.output = "";
        sessionProc.running = true;
        userProc.running = true;
    }

    function activateSession(sessionId, userName) {
        root.pendingAction = "session";
        root.statusMessage = Translation.tr("Switching to") + " " + userName + "…";
        actionProc.exec({ command: ["loginctl", "activate", String(sessionId)] });
    }

    function switchToGreeter() {
        root.pendingAction = "greeter";
        root.statusMessage = Translation.tr("Opening the login screen…");
        actionProc.exec({
            command: ["dbus-send", "--system", "--dest=org.freedesktop.DisplayManager",
                      root.seatPath, root.seatInterface + ".SwitchToGreeter"]
        });
    }

    StdioCollector {
        id: sessionBuffer
        property string output: ""
        onStreamFinished: output = text
    }
    Process {
        id: sessionProc
        command: ["bash", "-c", "loginctl list-sessions --no-legend --json=short"]
        stdout: sessionBuffer
        onExited: {
            try {
                const list = JSON.parse(sessionBuffer.output);
                root.sessions = list.filter(s => s.seat === "seat0" && s.user !== SystemInfo.username);
            } catch (error) {
                root.sessions = [];
                console.warn("Switch user: could not read sessions", error);
            }
        }
    }

    StdioCollector {
        id: userBuffer
        property string output: ""
        onStreamFinished: output = text
    }
    Process {
        id: userProc
        command: ["bash", "-c",
            "getent passwd | awk -F: '$3 >= 1000 && $3 < 65534 && $7 !~ /(nologin|false)$/ { print $1 }'"]
        stdout: userBuffer
        onExited: {
            const names = userBuffer.output.split("\n").map(s => s.trim()).filter(s => s.length > 0);
            root.users = [...new Set(names)].sort();
        }
    }

    StdioCollector {
        id: actionErrorBuffer
        property string output: ""
        onStreamFinished: output = text
    }
    Process {
        id: actionProc
        stderr: actionErrorBuffer
        onExited: (exitCode) => {
            if (exitCode === 0) {
                root.statusMessage = "";
                root.open = false;
                return;
            }
            const detail = actionErrorBuffer.output.trim();
            root.statusMessage = detail.length > 0
                ? detail
                : Translation.tr("Could not switch user") + " (" + exitCode + ")";
            console.warn("Switch user: action failed", root.pendingAction, exitCode, detail);
            // logind can refuse activation of another user's session; the
            // greeter runs as root and can always activate it instead.
            if (root.pendingAction === "session") switchToGreeter();
        }
    }

    Connections {
        target: root
        function onOpenChanged() {
            if (root.open) root.refresh();
        }
    }

    Timer {
        interval: 5000
        repeat: true
        running: root.open
        onTriggered: root.refresh()
    }

    Flickable {
        anchors.fill: parent
        anchors.margins: 10
        contentWidth: width
        contentHeight: contentColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: contentColumn
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 6

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                MaterialSymbol {
                    fill: 1
                    text: "switch_account"
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colPrimary
                }
                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Switch user")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.Medium
                    color: Appearance.colors.colOnSurface
                }
                MaterialSymbol {
                    fill: 0
                    text: "close"
                    iconSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnSurfaceVariant
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.open = false
                    }
                }
            }

            Repeater {
                model: root.sessions
                delegate: RippleButton {
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 44
                    buttonRadius: Appearance.rounding.small
                    colBackground: "transparent"
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    onClicked: root.activateSession(modelData.session, modelData.user)
                    contentItem: RowLayout {
                        spacing: 10
                        MaterialSymbol {
                            fill: 1
                            text: "terminal"
                            iconSize: Appearance.font.pixelSize.large
                            color: Appearance.colors.colOnSurfaceVariant
                        }
                        Column {
                            Layout.fillWidth: true
                            StyledText {
                                width: parent.width
                                elide: Text.ElideRight
                                text: modelData.user + (modelData.tty ? " · " + modelData.tty : "")
                                color: Appearance.colors.colOnSurface
                            }
                            StyledText {
                                width: parent.width
                                elide: Text.ElideRight
                                text: Translation.tr("Return to this session")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnSurfaceVariant
                            }
                        }
                    }
                }
            }

            Repeater {
                model: root.users
                delegate: RippleButton {
                    required property string modelData
                    readonly property bool isCurrent: modelData === SystemInfo.username
                    Layout.fillWidth: true
                    implicitHeight: 44
                    buttonRadius: Appearance.rounding.small
                    colBackground: "transparent"
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    onClicked: {
                        if (isCurrent) {
                            root.open = false;
                            return;
                        }
                        // No session for this user yet: let the greeter
                        // authenticate them and start their own session.
                        root.switchToGreeter();
                    }
                    contentItem: RowLayout {
                        spacing: 10
                        MaterialSymbol {
                            fill: 1
                            text: "account_circle"
                            iconSize: Appearance.font.pixelSize.large
                            color: Appearance.colors.colOnSurfaceVariant
                        }
                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: modelData + (isCurrent ? " · " + Translation.tr("current") : "")
                            color: Appearance.colors.colOnSurface
                        }
                    }
                }
            }

            RippleButton {
                Layout.fillWidth: true
                implicitHeight: 44
                buttonRadius: Appearance.rounding.small
                colBackground: "transparent"
                colBackgroundHover: Appearance.colors.colLayer2Hover
                onClicked: root.switchToGreeter()
                contentItem: RowLayout {
                    spacing: 10
                    MaterialSymbol {
                        fill: 1
                        text: "person_add"
                        iconSize: Appearance.font.pixelSize.large
                        color: Appearance.colors.colOnSurfaceVariant
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Other user…")
                        color: Appearance.colors.colOnSurface
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                visible: root.statusMessage.length > 0
                wrapMode: Text.Wrap
                text: root.statusMessage
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colError
            }
        }
    }
}
