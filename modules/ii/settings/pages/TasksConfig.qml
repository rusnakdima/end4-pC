import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: page
    forceWidth: true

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
                Layout.fillWidth: true
                text: Translation.tr("Task lists are stored locally by default. Connect a cloud backend to sync them across devices.")
                color: Appearance.colors.colOnSurfaceVariant
                font.pixelSize: Appearance.font.pixelSize.small
                wrapMode: Text.Wrap
            }
        }
    }
}
