import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../../sidebarRight/todo" as TodoWidgets

ContentPage {
    id: page
    forceWidth: true

    // The hosted Qt Test harness cannot call findChild on a QML object, so
    // the real rows are exposed as named properties for assertions.
    readonly property var googleTasksAccountRowItem: googleTasksRow
    readonly property var mongoTasksAccountRowItem: mongoTasksRow
    readonly property var googleTasksImportButtonItem: googleImportButton
    readonly property var mongoTasksImportButtonItem: mongoImportButton
    readonly property var googleTasksImportStatusItem: googleImportStatus
    readonly property var mongoTasksImportStatusItem: mongoImportStatus

    // Todo picks the connected backend; with neither connected it keeps using
    // the local JSON file, so the import controls only appear for a backend
    // that is actually available to receive the tasks.
    readonly property string activeBackendName: Todo.backend && Todo.backend.connected === true
        ? "Google Tasks"
        : (Todo.secondaryBackend && Todo.secondaryBackend.connected === true
            ? "MongoDB"
            : "local tasks")

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 20

        ContentSection {
            icon: "task_alt"
            shape: MaterialShape.Shape.SoftBurst
            title: Translation.tr("Tasks & Sync")
            hint: Translation.tr("Tasks stay in local storage until a cloud backend is connected.")

            StyledText {
                Layout.leftMargin: 10
                Layout.rightMargin: 10
                Layout.fillWidth: true
                color: Appearance.colors.colOnLayer0
                font.pixelSize: Appearance.font.pixelSize.small
                text: Translation.tr("Active backend: %1").arg(page.activeBackendName)
            }

            TodoWidgets.GoogleTasksAccountRow {
                id: googleTasksRow
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 10
                Layout.rightMargin: 10
                spacing: 6

                StyledText {
                    id: googleImportStatus
                    objectName: "googleTasksImportStatus"
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    color: Appearance.colors.colOnLayer0
                    font.pixelSize: Appearance.font.pixelSize.small
                    elide: Text.ElideRight
                    text: "Google Tasks — " + (
                        GoogleTasks.error !== "" ? GoogleTasks.error
                        : (GoogleTasks.syncing ? Translation.tr("Importing local tasks…")
                            : (GoogleTasks.connected ? Translation.tr("Connected") : Translation.tr("Not connected")))
                    )
                }

                RippleButton {
                    id: googleImportButton
                    objectName: "googleTasksImportButton"
                    Layout.alignment: Qt.AlignVCenter
                    visible: GoogleTasks.connected
                    buttonText: Translation.tr("Import local tasks now")
                    onClicked: GoogleTasks.importLocal()
                }
            }

            TodoWidgets.MongoTasksAccountRow {
                id: mongoTasksRow
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 10
                Layout.rightMargin: 10
                spacing: 6

                StyledText {
                    id: mongoImportStatus
                    objectName: "mongoTasksImportStatus"
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    color: Appearance.colors.colOnLayer0
                    font.pixelSize: Appearance.font.pixelSize.small
                    elide: Text.ElideRight
                    text: "MongoDB — " + (
                        MongoTasks.error !== "" ? MongoTasks.error
                        : (MongoTasks.syncing ? Translation.tr("Importing local tasks…")
                            : (MongoTasks.connected ? Translation.tr("Connected") : Translation.tr("Not connected")))
                    )
                }

                RippleButton {
                    id: mongoImportButton
                    objectName: "mongoTasksImportButton"
                    Layout.alignment: Qt.AlignVCenter
                    visible: MongoTasks.connected
                    buttonText: Translation.tr("Import local tasks now")
                    onClicked: MongoTasks.importLocal()
                }
            }
        }
    }
}
