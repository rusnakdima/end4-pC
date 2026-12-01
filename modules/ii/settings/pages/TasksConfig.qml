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

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 20

        ContentSection {
            icon: "task_alt"
            shape: MaterialShape.Shape.SoftBurst
            title: Translation.tr("Tasks & Sync")
            hint: Translation.tr("Tasks stay in local storage until a cloud backend is connected.")

            TodoWidgets.GoogleTasksAccountRow {
                id: googleTasksRow
            }

            TodoWidgets.MongoTasksAccountRow {
                id: mongoTasksRow
            }
        }
    }
}
