import QtQuick
import Quickshell
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

ContentPage {
    id: page
    forceWidth: true

    // The time/date, language, privacy, accessibility and power controls that
    // used to live here now own their own panes in the General group. Keep
    // this page as the group's landing view so the `general` deep link and
    // its sidebar row stay stable, and link to each relocated pane.
    function openPane(id) { GlobalStates.openSettingsAt(id, "", "", ""); }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 20

        ContentSection {
            icon: "tune"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("General")
            Layout.fillWidth: true

            GroupedList {
                Layout.fillWidth: true

                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Date & time")
                    buttonIcon: "schedule"
                    onClicked: page.openPane("date-time")
                }
                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Language & region")
                    buttonIcon: "language"
                    onClicked: page.openPane("language-region")
                }
                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Privacy & security")
                    buttonIcon: "shield"
                    onClicked: page.openPane("privacy-security")
                }
                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Accessibility")
                    buttonIcon: "accessibility"
                    onClicked: page.openPane("accessibility")
                }
                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Power & battery")
                    buttonIcon: "power"
                    onClicked: page.openPane("power-battery")
                }
            }
        }
    }
}
