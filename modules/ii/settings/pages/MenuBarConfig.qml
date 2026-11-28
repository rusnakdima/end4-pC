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

        ContentSection {
            icon: "schedule"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("Clock & date")
            Layout.fillWidth: true

            GroupedList {
                Layout.fillWidth: true

                ConfigSelectionArray {
                    text: Translation.tr("Format")
                    icon: "schedule"
                    currentValue: StringUtils.removeSecondsFromFormat(DateTime.timeFormat)
                    options: [
                        { displayName: Translation.tr("24h"), icon: "schedule", value: "hh:mm" },
                        { displayName: Translation.tr("12h am/pm"), icon: "schedule", value: "h:mm ap" },
                        { displayName: Translation.tr("12h AM/PM"), icon: "schedule", value: "h:mm AP" }
                    ]
                    onSelected: newValue => {
                        const is24Hour = !/ap/i.test(newValue);
                        const expression = is24Hour ? "s/\\TIME12\\b/TIME/" : "s/\\TIME\\b/TIME12/";
                        Quickshell.execDetached(["bash", "-c",
                            `sed -i '${expression}' '${FileUtils.trimFileProtocol(Directories.config)}/hypr/hyprlock.conf'`]);
                        Config.options.time.format = StringUtils.setFormatSeconds(newValue, Config.options.time.secondPrecision);
                    }
                }
                ConfigSwitch {
                    buttonIcon: "pace"
                    text: Translation.tr("Show seconds")
                    checked: Config.options.time.secondPrecision
                    onCheckedChanged: {
                        Config.options.time.format = StringUtils.setFormatSeconds(DateTime.timeFormat, checked);
                        Config.options.time.secondPrecision = checked;
                    }
                }
                ConfigSwitch {
                    buttonIcon: "date_range"
                    text: Translation.tr("Show date")
                    checked: Config.options.time.showDate
                    onCheckedChanged: Config.options.time.showDate = checked
                }
                ConfigTextArea {
                    Layout.fillWidth: true
                    buttonIcon: "scoreboard"
                    text: Translation.tr("Clock String Format")
                    placeholderText: Translation.tr("Clock String Format")
                    value: DateTime.timeFormat
                    onValueChanged: Config.options.time.format = value
                }
                ConfigComboBox {
                    Layout.fillWidth: true
                    buttonIcon: "date_range"
                    text: Translation.tr("Presets")
                    fieldWidth: 240
                    currentValue: Config.options.time.dateFormat
                    model: {
                        const current = Config.options.time.dateFormat;
                        const presets = page.dateFormatPresets;
                        const choices = current !== "" && presets.indexOf(current) === -1
                            ? [current, ...presets] : presets;
                        return choices.map(pattern => ({ displayName: pattern, value: pattern }));
                    }
                    onSelected: newValue => Config.options.time.dateFormat = newValue
                }
                ConfigTextArea {
                    Layout.fillWidth: true
                    buttonIcon: "calendar_month"
                    text: Translation.tr("Date String Format")
                    placeholderText: Translation.tr("Date String Format")
                    value: Config.options.time.dateFormat
                    onValueChanged: Config.options.time.dateFormat = value
                }
                ConfigSelectionArray {
                    text: Translation.tr("First day of week")
                    icon: "calendar_view_week"
                    currentValue: String(Config.options.time.firstDayOfWeek)
                    options: [
                        { displayName: Translation.tr("Monday"), icon: "calendar_view_week", value: "0" },
                        { displayName: Translation.tr("Sunday"), icon: "calendar_view_week", value: "6" }
                    ]
                    onSelected: newValue => Config.options.time.firstDayOfWeek = Number(newValue)
                }
            }
        }
    }
}
