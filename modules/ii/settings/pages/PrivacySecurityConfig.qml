import QtQuick
import Quickshell
import Quickshell.Io
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

ContentPage {
    id: page
    readonly property var timeOptions: Config.options.time
    property string credentialMode: ""
    forceWidth: true

    readonly property var dateFormatPresets: [
        "ddd, dd/MM",
        "dddd, dd MMMM yyyy",
        "ddd, dd MMM yyyy",
        "dd/MM/yyyy",
        "dd.MM.yyyy",
        "MM/dd/yyyy",
        "MMM dd, yyyy",
        "yyyy-MM-dd"
    ]
    
    Process {
        id: translationProc
        property string locale: ""
        command: [Directories.aiTranslationScriptPath, translationProc.locale]
    }

    ColumnLayout {
        id: mainLayout 
        Layout.fillWidth: true   
        Layout.fillHeight: true
        spacing: 20



        ContentSection {
            icon: "key"
            shape: MaterialShape.Shape.PuffyDiamond
            title: Translation.tr("Credentials")
            GroupedList {
                RippleButton {
                    Layout.fillWidth: true
                    buttonIcon: "password"
                    buttonText: Translation.tr("Change account password")
                    onClicked: page.credentialMode = "password"
                }
                RippleButton {
                    Layout.fillWidth: true
                    buttonIcon: "passkey"
                    buttonText: Translation.tr("Change TPM PIN")
                    onClicked: page.credentialMode = "pin"
                }
            }
        }

        ContentSection {
            icon: "work_alert"
            shape: MaterialShape.Shape.PuffyDiamond
            title: Translation.tr("Policies")
            GroupedList {
                ConfigSwitch {
                    buttonIcon: "assignment"
                    text: Translation.tr("Hide clipboard images copied from sussy sources")
                    checked: Config.options.workSafety.enable.clipboard
                    onCheckedChanged: {
                        Config.options.workSafety.enable.clipboard = checked;
                    }
                }
                ConfigSwitch {
                    buttonIcon: "wallpaper"
                    text: Translation.tr("Hide sussy/anime wallpapers")
                    checked: Config.options.workSafety.enable.wallpaper
                    onCheckedChanged: {
                        Config.options.workSafety.enable.wallpaper = checked;
                    }
                }
            }
        }
    }

    // The dialog is a full-surface WindowDialog: its Loader must fill the
    // whole page, not just the settings column, or it positions wrongly.
    Loader {
        anchors.fill: parent
        active: page.credentialMode !== ""
        sourceComponent: CredentialsDialog {
            mode: page.credentialMode
            onDone: page.credentialMode = ""
        }
    }
}
