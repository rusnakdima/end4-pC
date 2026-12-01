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
 * Compact user picker for the themed lock screen, styled after the ii SDDM
 * theme's UserButton: a pill showing the current user, opening a dropdown of
 * all available accounts.
 *
 * Selecting an account that already has a session asks logind to activate it;
 * selecting a new account asks SDDM for its greeter. The current session is
 * never unlocked on this path.
 */
Item {
    id: root
    signal ownUserClicked()

    property bool popupOpen: false
    property string statusMessage: ""

    property var sessions: []
    property var users: []
    property string pendingAction: ""

    readonly property string seatPath: "/org/freedesktop/DisplayManager/Seat0"
    readonly property string seatInterface: "org.freedesktop.DisplayManager.Seat"
    readonly property string otherUserLabel: Translation.tr("Other user…")
    readonly property int rowHeight: 42

    implicitWidth: 200
    implicitHeight: 42

    function togglePopup() {
        root.popupOpen = !root.popupOpen;
    }

    function closePopup() {
        root.popupOpen = false;
    }

    function sessionFor(userName) {
        for (const session of root.sessions) {
            if (session.user === userName) return session;
        }
        return null;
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

    function selectUser(userName) {
        root.closePopup();
        if (userName === SystemInfo.username) {
            root.ownUserClicked();
            return;
        }
        const session = root.sessionFor(userName);
        if (session !== null) {
            root.activateSession(session.session, userName);
            return;
        }
        root.switchToGreeter();
    }

    // Round avatar with the same look as the ii SDDM theme.
    component UserPicture: Item {
        id: picture
        required property string userName
        required property real avatarSize

        implicitWidth: avatarSize
        implicitHeight: avatarSize

        property int candidateIndex: 0
        property var avatarCandidates: [
            "file:///var/lib/AccountsService/icons/" + picture.userName,
            "file:///usr/share/sddm/faces/" + picture.userName + ".face.icon",
            "file:///home/" + picture.userName + "/.face.icon",
            "file:///home/" + picture.userName + "/.face"
        ]

        onUserNameChanged: candidateIndex = 0

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: faceImage.status === Image.Ready
                ? Appearance.colors.colSurfaceContainerHighest
                : Appearance.colors.colOnSurfaceVariant

            Image {
                id: faceImage
                anchors.fill: parent
                source: picture.avatarCandidates[picture.candidateIndex] || ""
                sourceSize.width: width * 2
                sourceSize.height: height * 2
                fillMode: Image.PreserveAspectCrop
                cache: false
                visible: status === Image.Ready
                onStatusChanged: {
                    if (status === Image.Error
                            && picture.candidateIndex < picture.avatarCandidates.length - 1)
                        picture.candidateIndex++;
                }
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
                text: picture.userName === root.otherUserLabel ? "person_add" : "account_circle"
                iconSize: picture.avatarSize * 0.62
                fill: 1
                color: Appearance.colors.colSurfaceContainer
                visible: faceImage.status !== Image.Ready
            }
        }
    }

    // ii SDDM theme row: 42px tall, round avatar, primary highlight.
    component UserRow: Item {
        id: rowItem
        required property string userName
        property string subtitle: ""
        property bool selected: false
        property bool isOther: false
        signal clicked()

        Layout.fillWidth: true
        implicitHeight: root.rowHeight

        Rectangle {
            anchors.fill: parent
            radius: 12
            color: rowItem.selected
                ? Appearance.colors.colPrimary
                : (rowMouse.containsMouse ? Appearance.colors.colPrimaryContainerHover
                                          : Appearance.colors.colPrimaryContainer)
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 10

            UserPicture {
                Layout.preferredWidth: 26
                Layout.preferredHeight: 26
                avatarSize: 26
                userName: rowItem.userName
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                StyledText {
                    Layout.fillWidth: true
                    text: rowItem.userName
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.normal
                    color: rowItem.selected
                        ? Appearance.colors.colOnPrimary
                        : Appearance.colors.colOnPrimaryContainer
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: rowItem.subtitle.length > 0
                    text: rowItem.subtitle
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: rowItem.selected
                        ? Appearance.colors.colOnPrimary
                        : Appearance.colors.colOnPrimaryContainer
                }
            }
        }

        MouseArea {
            id: rowMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: rowItem.clicked()
        }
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
                root.sessions = list.filter(s => s.seat === "seat0");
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
            "\"" + Quickshell.shellPath("scripts/switchuser/list-users.sh") + "\"" +
                (Config.options.lock.showAllAccounts ? " true" : "")]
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

    Component.onCompleted: root.refresh()

    Timer {
        interval: 5000
        repeat: true
        running: root.visible
        onTriggered: root.refresh()
    }

    // The pill: current user + chevron, styled like the ii SDDM theme.
    Rectangle {
        id: pill
        anchors.fill: parent
        radius: Appearance.rounding.full
        color: pillMouse.containsMouse
            ? Appearance.colors.colSurfaceContainerHighest
            : Appearance.colors.colSurfaceContainer
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 8

        UserPicture {
            Layout.preferredWidth: 24
            Layout.preferredHeight: 24
            avatarSize: 24
            userName: SystemInfo.username
        }

        StyledText {
            Layout.fillWidth: true
            text: SystemInfo.username
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.normal
            color: Appearance.colors.colOnSurfaceVariant
        }

        MaterialSymbol {
            text: root.popupOpen ? "keyboard_arrow_up" : "keyboard_arrow_down"
            iconSize: 18
            fill: 1
            color: Appearance.colors.colOnSurfaceVariant
        }
    }

    MouseArea {
        id: pillMouse
        anchors.fill: parent
        hoverEnabled: true
        onClicked: root.togglePopup()
    }

    // Dropdown, mirroring the ii SDDM theme's user popup.
    Rectangle {
        id: popup
        visible: root.popupOpen
        z: 2
        width: Math.max(root.width, 240)
        height: Math.min((root.users.length + 1) * (root.rowHeight + 6) + 12, 420)
        anchors {
            bottom: root.top
            bottomMargin: 6
            left: root.left
        }
        radius: 16
        color: Appearance.colors.colPrimaryContainer

        Flickable {
            anchors.fill: parent
            anchors.margins: 6
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: width
            contentHeight: rowsColumn.implicitHeight

            ColumnLayout {
                id: rowsColumn
                anchors.left: parent.left
                anchors.right: parent.right
                spacing: 6

                Repeater {
                    model: root.users
                    delegate: UserRow {
                        required property string modelData
                        userName: modelData
                        selected: modelData === SystemInfo.username
                        subtitle: {
                            if (modelData === SystemInfo.username) return Translation.tr("current");
                            const session = root.sessionFor(modelData);
                            return session !== null
                                ? (session.tty ? session.tty + " · " : "") + Translation.tr("Return to this session")
                                : "";
                        }
                        onClicked: root.selectUser(modelData)
                    }
                }

                UserRow {
                    userName: root.otherUserLabel
                    isOther: true
                    onClicked: {
                        root.closePopup();
                        root.switchToGreeter();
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
}
