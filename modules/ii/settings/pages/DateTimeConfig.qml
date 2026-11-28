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
            icon: "nest_clock_farsight_analog"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("Time")

            Rectangle {
                id: previewCard
                Layout.fillWidth: true
                implicitHeight: 180
                radius: Appearance.rounding.normal
                clip: true

                gradient: Gradient { // I didn't like how it turned out but in case I regret it 
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: Appearance.colors.colLayer1  }
                    GradientStop { position: 0.6; color: Appearance.colors.colLayer1  }
                    GradientStop { position: 1.0; color: Appearance.colors.colLayer1  }
                }

                property date now: new Date()

                Timer {
                    interval: StringUtils.formatHasSeconds(DateTime.timeFormat) ? 1000 : 15000
                    running: true
                    repeat: true
                    triggeredOnStart: true
                    onTriggered: previewCard.now = new Date()
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 24
                    spacing: 16

                    ColumnLayout {
                        StyledText {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            font.family: Appearance.font.family.expressive
                            font.pixelSize: 42
                            font.letterSpacing: 1
                            font.features: { "tnum": 1 }
                            font.weight: Font.Medium
                            color: Appearance.colors.colPrimary
                            text: Qt.formatTime(previewCard.now, DateTime.timeFormat)
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: DateTime.longDate
                            horizontalAlignment: Text.AlignHCenter
                            font.pixelSize: 32
                            font.weight: Font.Normal
                            opacity: 0.6
                            color: Appearance.colors.colPrimary
                        }
                    }

                    AndroidClock {
                        Layout.rightMargin: 6
                        width: 130
                        height: 130
                        backgroundColor: Appearance.colors.colPrimaryContainer
                        handColor:       Appearance.colors.colPrimary
                        centerDotColor:  Appearance.colors.colPrimary
                    }
                }
            }

            GroupedList {
                Layout.topMargin: -2
                ConfigSelectionArray {
                    text: Translation.tr("Format")
                    icon: "schedule"
                    currentValue: StringUtils.removeSecondsFromFormat(DateTime.timeFormat)
                    onSelected: newValue => {
                        const is24Hour = !/ap/i.test(newValue);
                        const expression = is24Hour ? "s/\\TIME12\\b/TIME/" : "s/\\TIME\\b/TIME12/";
                        Quickshell.execDetached(["bash", "-c", `sed -i '${expression}' '${FileUtils.trimFileProtocol(Directories.config)}/hypr/hyprlock.conf'`]);
                        timeOptions.format = StringUtils.setFormatSeconds(newValue, timeOptions.secondPrecision);
                    }
                    options: [
                        { displayName: Translation.tr("24h"), value: "hh:mm" },
                        { displayName: Translation.tr("12h am/pm"), value: "h:mm ap" },
                        { displayName: Translation.tr("12h AM/PM"), value: "h:mm AP" }
                    ]
                }
                ConfigSwitch {
                    buttonIcon: "pace"
                    text: Translation.tr("Second precision")
                    checked: timeOptions.secondPrecision
                    onCheckedChanged: {
                        timeOptions.format = StringUtils.setFormatSeconds(DateTime.timeFormat, checked);
                        timeOptions.secondPrecision = checked;
                    }
                }
                ConfigSwitch {
                    buttonIcon: "date_range"
                    text: Translation.tr("Show date")
                    checked: timeOptions.showDate
                    onCheckedChanged: {
                        timeOptions.showDate = checked;
                    }
                }
                ConfigTextArea {
                    Layout.fillWidth: true
                    buttonIcon: "scoreboard"
                    text: Translation.tr("Clock String Format")
                    placeholderText: Translation.tr("Clock String Format")
                    value: DateTime.timeFormat
                    onValueChanged: {
                        timeOptions.format = value;
                    }
                }

                ConfigComboBox {
                    Layout.fillWidth: true
                    buttonIcon: "date_range"
                    text: Translation.tr("Presets")
                    fieldWidth: 240
                    currentValue: timeOptions.dateFormat
                    onSelected: newValue => {
                        timeOptions.dateFormat = newValue;
                    }
                    model: {
                        const current = timeOptions.dateFormat;
                        const presets = page.dateFormatPresets;
                        const choices = current !== "" && presets.indexOf(current) === -1
                            ? [current, ...presets]
                            : presets;
                        return choices.map(pattern => ({ displayName: pattern, value: pattern }));
                    }
                }

                ConfigTextArea {
                    Layout.fillWidth: true
                    buttonIcon: "calendar_month"
                    text: Translation.tr("Date String Format")
                    placeholderText: Translation.tr("Date String Format")
                    value: timeOptions.dateFormat
                    onValueChanged: {
                        timeOptions.dateFormat = value;
                    }
                }

                ConfigSelectionArray {
                    text: Translation.tr("First day of week")
                    icon: "calendar_view_week"
                    currentValue: String(timeOptions.firstDayOfWeek)
                    onSelected: newValue => {
                        timeOptions.firstDayOfWeek = Number(newValue);
                    }
                    options: [
                        { displayName: Translation.tr("Monday"), icon: "calendar_view_week", value: "0" },
                        { displayName: Translation.tr("Sunday"), icon: "wb_sunny", value: "6" }
                    ]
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
