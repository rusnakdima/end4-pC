import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

RowLayout {
    id: root

    readonly property var googleTasksStatusLabelItem: googleTasksStatusLabel
    readonly property var googleTasksLoginButtonItem: googleTasksLoginButton
    readonly property var googleTasksSyncButtonItem: googleTasksSyncButton
    readonly property var googleTasksListComboItem: googleTasksListCombo

    Layout.fillWidth: true
    Layout.preferredHeight: 34
    Layout.leftMargin: 10
    Layout.rightMargin: 10
    Layout.topMargin: 8
    spacing: 6

    readonly property bool googleConnected: Todo.backend !== null && Todo.backend.connected === true
    readonly property var googleLists: (Todo.backend !== null && Todo.backend.lists) ? Todo.backend.lists : []
    readonly property string googleCurrentListId: (Todo.backend !== null && Todo.backend.currentListId) ? Todo.backend.currentListId : ""  // Todo.currentListId follows active backend, not this row

    function listIndexFor(id) {
        for (var i = 0; i < root.googleLists.length; i++) {
            if (root.googleLists[i].id === id)
                return i;
        }
        return -1;
    }

    StyledText {
        id: googleTasksStatusLabel
        objectName: "googleTasksStatusLabel"
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        color: Appearance.colors.colOnLayer0
        font.pixelSize: Appearance.font.pixelSize.small
        elide: Text.ElideRight
        text: root.googleConnected ? Translation.tr("Google Tasks connected") : Translation.tr("Google Tasks: not connected")
    }

    RippleButton {
        id: googleTasksLoginButton
        objectName: "googleTasksLoginButton"
        Layout.alignment: Qt.AlignVCenter
        buttonText: root.googleConnected ? Translation.tr("Sign out") : Translation.tr("Sign in with Google")
        onClicked: root.googleConnected ? Todo.logoutRemote() : Todo.loginRemote()
    }

    RippleButton {
        id: googleTasksSyncButton
        objectName: "googleTasksSyncButton"
        Layout.alignment: Qt.AlignVCenter
        visible: root.googleConnected
        buttonText: Translation.tr("Sync now")
        onClicked: Todo.syncRemote()
    }

    ComboBox {
        id: googleTasksListCombo
        objectName: "googleTasksListCombo"
        Layout.alignment: Qt.AlignVCenter
        Layout.preferredWidth: 140
        visible: root.googleConnected && root.googleLists.length > 0
        model: root.googleLists  // Todo.lists follows the active backend, not this row
        textRole: "title"
        currentIndex: root.listIndexFor(root.googleCurrentListId)
        onCurrentIndexChanged: {
            var list = root.googleLists[currentIndex];
            if (list && list.id !== root.googleCurrentListId)
                if (Todo.backend && Todo.backend.selectList)
                    Todo.backend.selectList(list.id);
        }
    }
}
