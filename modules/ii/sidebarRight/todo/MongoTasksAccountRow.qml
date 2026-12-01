import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

RowLayout {
    id: root

    readonly property var mongoTasksStatusLabelItem: mongoTasksStatusLabel
    readonly property var mongoTasksConnectButton: mongoTasksConnectButton
    readonly property var mongoTasksDisconnectButton: mongoTasksDisconnectButton
    readonly property var mongoTasksListComboItem: mongoTasksListCombo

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

    readonly property bool mongoConnected: Todo.secondaryBackend !== null && Todo.secondaryBackend.connected === true

    StyledText {
        id: mongoTasksStatusLabel
        objectName: "mongoTasksStatusLabel"
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        color: Appearance.colors.colOnLayer0
        font.pixelSize: Appearance.font.pixelSize.small
        elide: Text.ElideRight
        text: root.mongoConnected ? Translation.tr("MongoDB tasks connected") : Translation.tr("MongoDB tasks: not connected")
    }

    RippleButton {
        id: mongoTasksConnectButton
        objectName: "mongoTasksConnectButton"
        Layout.alignment: Qt.AlignVCenter
        visible: !root.mongoConnected
        buttonText: Translation.tr("Connect MongoDB")
        onClicked: Todo.loginSecondary()
    }

    RippleButton {
        id: mongoTasksDisconnectButton
        objectName: "mongoTasksDisconnectButton"
        Layout.alignment: Qt.AlignVCenter
        visible: root.mongoConnected
        buttonText: Translation.tr("Disconnect")
        onClicked: Todo.logoutSecondary()
    }

    RippleButton {
        id: mongoTasksSyncButton
        objectName: "mongoTasksSyncButton"
        Layout.alignment: Qt.AlignVCenter
        visible: root.mongoConnected
        buttonText: Translation.tr("Sync now")
        onClicked: Todo.syncSecondary()
    }

    ComboBox {
        id: mongoTasksListCombo
        objectName: "mongoTasksListCombo"
        Layout.alignment: Qt.AlignVCenter
        Layout.preferredWidth: 140
        visible: root.mongoConnected && Todo.lists.length > 0
        model: Todo.lists
        textRole: "title"
        currentIndex: listIndexFor(Todo.currentListId)
        onCurrentIndexChanged: {
            var list = Todo.lists[currentIndex];
            if (list && list.id !== Todo.currentListId && Todo.secondaryBackend && Todo.secondaryBackend.selectList)
                Todo.secondaryBackend.selectList(list.id);
        }
    }
}