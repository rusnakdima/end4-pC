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
            icon: "mouse"
            shape: MaterialShape.Shape.Cookie7Sided
            title: Translation.tr("Device batteries")

            GroupedList {
                ConfigRow {
                    uniform: true
                    ConfigSpinBox {
                        icon: "warning"
                        text: Translation.tr("Low warning")
                        value: Config.options.battery.peripheralLow
                        from: 0
                        to: 100
                        stepSize: 5
                        onValueChanged: {
                            Config.options.battery.peripheralLow = value;
                        }
                    }
                    ConfigSpinBox {
                        icon: "dangerous"
                        text: Translation.tr("Critical warning")
                        value: Config.options.battery.peripheralCritical
                        from: 0
                        to: 100
                        stepSize: 5
                        onValueChanged: {
                            Config.options.battery.peripheralCritical = value;
                        }
                    }
                }
                ConfigSwitch {
                    buttonIcon: "notifications"
                    text: Translation.tr("Notify when a device battery is low")
                    checked: Config.options.battery.peripheralNotify
                    onCheckedChanged: {
                        Config.options.battery.peripheralNotify = checked;
                    }
                }
            }
        }
        ContentSection {
            icon: "battery_android_full"
            shape: MaterialShape.Shape.SemiCircle
            title: Translation.tr("Power")
            visible: Battery.available

            GroupedList {
                ConfigRow {
                    uniform: true
                    ConfigSpinBox {
                        icon: "warning"
                        text: Translation.tr("Low warning")
                        value: Config.options.battery.low
                        from: 0
                        to: 100
                        stepSize: 5
                        onValueChanged: {
                            Config.options.battery.low = value;
                        }
                    }
                    ConfigSpinBox {
                        icon: "dangerous"
                        text: Translation.tr("Critical warning")
                        value: Config.options.battery.critical
                        from: 0
                        to: 100
                        stepSize: 5
                        onValueChanged: {
                            Config.options.battery.critical = value;
                        }
                    }
                }
                ConfigRow {
                    uniform: true
                    ConfigSwitch {
                        buttonIcon: "pause"
                        text: Translation.tr("Automatic suspend")
                        checked: Config.options.battery.automaticSuspend
                        onCheckedChanged: {
                            Config.options.battery.automaticSuspend = checked;
                        }
                    }
                    ConfigSpinBox {
                        enabled: Config.options.battery.automaticSuspend
                        text: Translation.tr("at")
                        value: Config.options.battery.suspend
                        from: 0
                        to: 100
                        stepSize: 5
                        onValueChanged: {
                            Config.options.battery.suspend = value;
                        }
                    }
                }
                ConfigSpinBox {
                    icon: "charger"
                    text: Translation.tr("Full warning")
                    value: Config.options.battery.full
                    from: 0
                    to: 101
                    stepSize: 5
                    onValueChanged: {
                        Config.options.battery.full = value;
                    }
                }
            }
        }

        ContentSection {
            sectionId: "battery-style"
            title: "Battery style"
            icon: "battery_full"
                ConfigComboBox {
                    Layout.fillWidth: true
                    buttonIcon: "style"
                    text: Translation.tr("Battery style")
                    fieldWidth: 220
                    fixedWidth: true
                    currentValue: Config.options.bar.battery.style
                    onSelected: newValue => { Config.options.bar.battery.style = newValue }
                    model: [
                        { displayName: "Android", value: "bar" },
                        { displayName: "iOS", value: "ios" },
                        { displayName: "macOS", value: "macos" },
                        { displayName: "Windows", value: "windows" },
                        { displayName: Translation.tr("Ring"), value: "ring" },
                        { displayName: Translation.tr("Icon"), value: "icon" },
                        { displayName: Translation.tr("Number"), value: "number" }
                    ]
                }
        }
    }
}
