import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

ContentPage {
    id: page
    forceWidth: true

    readonly property var dateFormatPresets: [
        "ddd, dd/MM", "dddd, dd MMMM yyyy", "ddd, dd MMM yyyy",
        "dd/MM/yyyy", "dd.MM.yyyy", "MM/dd/yyyy", "MMM dd, yyyy", "yyyy-MM-dd"
    ]

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 20

        ContentSection {
            icon: "menu"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("Menu Bar")
            Layout.fillWidth: true

            GroupedList {
                Layout.fillWidth: true

                ConfigSwitch {
                    buttonIcon: "router"
                    text: Translation.tr("Show hotspot client count")
                    checked: Config.options.bar.indicators.hotspot.showClientCount
                    onCheckedChanged: Config.options.bar.indicators.hotspot.showClientCount = checked
                }
                ConfigSwitch {
                    buttonIcon: "tooltip"
                    text: Translation.tr("Tooltips")
                    checked: Config.options.bar.tooltips.enable
                    onCheckedChanged: Config.options.bar.tooltips.enable = checked
                }
                ConfigSwitch {
                    buttonIcon: "touch_app"
                    text: Translation.tr("Show tooltip on click")
                    checked: Config.options.bar.tooltips.clickToShow
                    onCheckedChanged: Config.options.bar.tooltips.clickToShow = checked
                }
                ConfigSelectionArray {
                    text: Translation.tr("Tooltip style")
                    icon: "style"
                    currentValue: Config.options.bar.tooltips.style
                    options: [
                        { displayName: Translation.tr("Default"), icon: "blur_on", value: "default" },
                        { displayName: Translation.tr("Outline"), icon: "crop_square", value: "outline" }
                    ]
                    onSelected: newValue => Config.options.bar.tooltips.style = newValue
                }
                ConfigSwitch {
                    buttonIcon: "music_note"
                    text: Translation.tr("Always show media")
                    checked: Config.options.bar.media.alwaysVisible
                    onCheckedChanged: Config.options.bar.media.alwaysVisible = checked
                }
                ConfigSwitch {
                    buttonIcon: "short_text"
                    text: Translation.tr("Media title only")
                    checked: Config.options.bar.media.onlyTitle
                    onCheckedChanged: Config.options.bar.media.onlyTitle = checked
                }
                ConfigSwitch {
                    buttonIcon: "north_east"
                    text: Translation.tr("Auto-hide menu bar")
                    checked: Config.options.bar.autoHide.enable
                    onCheckedChanged: Config.options.bar.autoHide.enable = checked
                }
                ConfigSwitch {
                    buttonIcon: "push_pin"
                    text: Translation.tr("Push windows when hidden")
                    checked: Config.options.bar.autoHide.pushWindows
                    onCheckedChanged: Config.options.bar.autoHide.pushWindows = checked
                }
            }
        }
    }
}
