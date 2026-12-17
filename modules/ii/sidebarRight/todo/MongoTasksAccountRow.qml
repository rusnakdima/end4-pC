import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: root

    readonly property var mongoTasksStatusLabelItem: mongoTasksStatusLabel
    readonly property var mongoTasksConnectButton: mongoConnectButton
    readonly property var mongoTasksDisconnectButton: mongoDisconnectButton
    readonly property var mongoTasksListComboItem: mongoTasksListCombo
    readonly property var mongoTasksLocalButton: mongoLocalButton
    readonly property var mongoTasksLocalHostField: localHostField
    readonly property var mongoTasksLocalPortField: localPortField
    readonly property var mongoTasksLocalDatabaseField: localDatabaseField
    readonly property var mongoTasksLocalCollectionField: localCollectionField
    readonly property var mongoTasksLocalConnectButton: localConnectButton

    // The local connection form expands under the account row instead of
    // overlaying the page: the row is a layout child, so an overlay Item would
    // be laid out as a row entry.
    property bool showLocalDialog: false

    Layout.fillWidth: true
    Layout.leftMargin: 10
    Layout.rightMargin: 10
    Layout.topMargin: 8
    spacing: 6

    function listIndexFor(id) {
        for (var i = 0; i < root.mongoLists.length; i++) {
            if (root.mongoLists[i].id === id)
                return i;
        }
        return -1;
    }

    readonly property bool mongoConnected: Todo.secondaryBackend !== null && Todo.secondaryBackend.connected === true
    readonly property var mongoLists: (Todo.secondaryBackend !== null && Todo.secondaryBackend.lists) ? Todo.secondaryBackend.lists : []
    readonly property string mongoCurrentListId: (Todo.secondaryBackend !== null && Todo.secondaryBackend.currentListId) ? Todo.secondaryBackend.currentListId : ""  // Todo.currentListId follows active backend, not this row

    RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 34
        spacing: 6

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
            id: mongoConnectButton
            objectName: "mongoTasksConnectButton"
            Layout.alignment: Qt.AlignVCenter
            visible: !root.mongoConnected
            buttonText: Translation.tr("Connect MongoDB")
            onClicked: Todo.loginSecondary()
        }

        RippleButton {
            id: mongoDisconnectButton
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

        RippleButton {
            id: mongoLocalButton
            objectName: "mongoTasksLocalButton"
            Layout.alignment: Qt.AlignVCenter
            visible: !root.mongoConnected
            buttonText: Translation.tr("Local MongoDB")
            onClicked: root.showLocalDialog = !root.showLocalDialog
        }

        ComboBox {
            id: mongoTasksListCombo
            objectName: "mongoTasksListCombo"
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredWidth: 140
            visible: root.mongoConnected && root.mongoLists.length > 0
            model: root.mongoLists  // Todo.lists follows the active backend, not this row
            textRole: "title"
            currentIndex: root.listIndexFor(root.mongoCurrentListId)
            onCurrentIndexChanged: {
                var list = root.mongoLists[currentIndex];
                if (list && list.id !== root.mongoCurrentListId && Todo.secondaryBackend && Todo.secondaryBackend.selectList)
                    Todo.secondaryBackend.selectList(list.id);
            }
        }
    }

    ColumnLayout {
        id: localForm
        Layout.fillWidth: true
        visible: root.showLocalDialog
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            MaterialTextField {
                id: localHostField
                Layout.fillWidth: true
                placeholderText: Translation.tr("Host")
                text: "127.0.0.1"
            }

            MaterialTextField {
                id: localPortField
                Layout.preferredWidth: 90
                placeholderText: Translation.tr("Port")
                text: "27017"
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            MaterialTextField {
                id: localDatabaseField
                Layout.fillWidth: true
                placeholderText: Translation.tr("Database")
                text: "end4pc"
            }

            MaterialTextField {
                id: localCollectionField
                Layout.fillWidth: true
                placeholderText: Translation.tr("Collection")
                text: "tasks"
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignRight
            spacing: 5

            DialogButton {
                buttonText: Translation.tr("Cancel")
                onClicked: root.showLocalDialog = false
            }

            DialogButton {
                id: localConnectButton
                buttonText: Translation.tr("Connect")
                onClicked: {
                    Todo.loginSecondaryLocal(
                        localHostField.text.trim(), localPortField.text.trim(),
                        localDatabaseField.text.trim(), localCollectionField.text.trim());
                    root.showLocalDialog = false;
                }
            }
        }
    }
}
