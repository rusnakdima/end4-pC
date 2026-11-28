pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * Windows/SDDM-style user list for the themed lock screen.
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

    implicitWidth: 360
    implicitHeight: Math.min(contentColumn.implicitHeight + 16, 520)
    radius: Appearance.rounding.normal
    color: Appearance.colors.colLayer1
    border.width: 1
    border.color: Appearance.colors.colOutlineVariant

    // Rounded 48px avatar, like the user list in the SDDM greeter theme.
    component UserPicture: Item {
        id: picture
        required property string userName
        implicitWidth: 48
        implicitHeight: 48

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: faceImage.status === Image.Ready
                ? Appearance.colors.colSurfaceContainerHighest
                : Appearance.colors.colPrimaryContainer

            Image {
                id: faceImage
                anchors.fill: parent
                source: "file:///home/" + picture.userName + "/.face"
                sourceSize.width: width * 2
                sourceSize.height: height * 2
                fillMode: Image.PreserveAspectCrop
                cache: false
                visible: status === Image.Ready
                layer.enabled: true
                layer.effect: OpacityMask {
                    maskSource: Rectangle {
                        width: faceImage.width
                        height: faceImage.height
                        radius: faceImage.width / 2
                    }
                }
            }

            MaterialSymbol {
                anchors.centerIn: parent
                text: "account_circle"
                iconSize: 30
                fill: 1
                color: Appearance.colors.colOnPrimaryContainer
                visible: faceImage.status !== Image.Ready
            }
        }
    }

    // One SDDM-style row: 58px tall, circular avatar, subtle press animation.
    component UserRow: Item {
        id: row
        required property string userName
        property string subtitle: ""
        property bool selected: false
        property bool isOther: false
        signal clicked()

        Layout.fillWidth: true
        implicitHeight: 58

        Rectangle {
            anchors.fill: parent
            radius: Appearance.rounding.small
            color: row.selected
                ? Appearance.colors.colPrimaryContainer
                : (rowMouse.containsMouse ? Appearance.colors.colLayer2Hover : "transparent")

            Behavior on color {
                ColorAnimation { duration: 120 }
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.margins: 5
            spacing: 12

            Item {
                Layout.preferredWidth: 48
                Layout.preferredHeight: 48
                UserPicture {
                    anchors.fill: parent
                    userName: row.userName
                    visible: !row.isOther
                }
                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: Appearance.colors.colPrimaryContainer
                    visible: row.isOther
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "person_add"
                        iconSize: 26
                        fill: 1
                        color: Appearance.colors.colOnPrimaryContainer
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                StyledText {
                    Layout.fillWidth: true
                    text: row.userName
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.Medium
                    color: row.selected
                        ? Appearance.colors.colOnPrimaryContainer
                        : Appearance.colors.colOnSurface
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: row.subtitle.length > 0
                    text: row.subtitle
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: row.selected
                        ? Appearance.colors.colOnPrimaryContainer
                        : Appearance.colors.colOnSurfaceVariant
                }
            }
        }

        MouseArea {
            id: rowMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: row.clicked()
        }

        transform: Scale {
            origin.x: row.width / 2
            origin.y: row.height / 2
            xScale: rowMouse.pressed ? 0.98 : 1
            yScale: rowMouse.pressed ? 0.98 : 1
            Behavior on xScale {
                NumberAnimation { duration: 120; easing.type: Easing.OutQuad }
            }
            Behavior on yScale {
                NumberAnimation { duration: 120; easing.type: Easing.OutBack }
            }
        }
    }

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
        anchors.margins: 8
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
                Layout.preferredHeight: 32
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
                delegate: UserRow {
                    required property var modelData
                    userName: modelData.user
                    subtitle: (modelData.tty ? modelData.tty + " · " : "") + Translation.tr("Return to this session")
                    onClicked: root.activateSession(modelData.session, modelData.user)
                }
            }

            Repeater {
                model: root.users
                delegate: UserRow {
                    required property string modelData
                    userName: modelData
                    subtitle: modelData === SystemInfo.username ? Translation.tr("current") : ""
                    selected: modelData === SystemInfo.username
                    onClicked: {
                        if (modelData === SystemInfo.username) {
                            root.open = false;
                            return;
                        }
                        // No session for this user yet: let the greeter
                        // authenticate them and start their own session.
                        root.switchToGreeter();
                    }
                }
            }

            UserRow {
                userName: Translation.tr("Other user…")
                isOther: true
                onClicked: root.switchToGreeter()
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
