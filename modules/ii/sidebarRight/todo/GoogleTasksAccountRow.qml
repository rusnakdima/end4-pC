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

    function listIndexFor(id) {
        for (var i = 0; i < Todo.lists.length; i++) {
            if (Todo.lists[i].id === id)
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
        text: Todo.connected ? Translation.tr("Google Tasks connected") : Translation.tr("Google Tasks: not connected")
    }

    RippleButton {
        id: googleTasksLoginButton
        objectName: "googleTasksLoginButton"
        Layout.alignment: Qt.AlignVCenter
        buttonText: Todo.connected ? Translation.tr("Sign out") : Translation.tr("Sign in with Google")
        onClicked: Todo.connected ? Todo.logoutRemote() : Todo.loginRemote()
    }

    RippleButton {
        id: googleTasksSyncButton
        objectName: "googleTasksSyncButton"
        Layout.alignment: Qt.AlignVCenter
        visible: Todo.connected
        buttonText: Translation.tr("Sync now")
        onClicked: Todo.syncRemote()
    }

    ComboBox {
        id: googleTasksListCombo
        objectName: "googleTasksListCombo"
        Layout.alignment: Qt.AlignVCenter
        Layout.preferredWidth: 140
        visible: Todo.connected && Todo.lists.length > 0
        model: Todo.lists
        textRole: "title"
        currentIndex: root.listIndexFor(Todo.currentListId)
        onCurrentIndexChanged: {
            var list = Todo.lists[currentIndex];
            if (list && list.id !== Todo.currentListId)
                Todo.selectList(list.id);
        }
    }
}
