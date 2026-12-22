import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: page
    forceWidth: true

    // Output choices for the per-monitor wheel zones. "Follow default" is an
    // explicit empty value; if only one output exists every monitor uses it
    // regardless of this assignment.
    readonly property var wheelDeviceOptions: {
        const options = [{ displayName: Translation.tr("Follow default"), value: "" }];
        const seen = {};
        for (const sink of AudioDevices.sinks) {
            if (!AudioDevices.volumeCapable(sink)) continue;
            options.push({ displayName: sink.description || sink.name, value: sink.name });
            seen[sink.name] = true;
        }
        // An assignment to a device that is only temporarily gone (headset
        // switched off) stays visible and selectable as unavailable instead
        // of silently reading "Follow default" while the stored assignment
        // will re-apply when the device returns.
        for (const entry of (Persistent.states?.audio?.wheelDeviceByScreen ?? [])) {
            if (!entry?.device || seen[entry.device]) continue;
            seen[entry.device] = true;
            options.push({
                displayName: entry.device + ` (${Translation.tr("unavailable")})`,
                value: entry.device
            });
        }
        return options;
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 20

        ContentSection {
            icon: "volume_up"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("Sound")
            Layout.fillWidth: true

            GroupedList {
                Layout.fillWidth: true
                AudioDevicesPanel {
                    Layout.fillWidth: true
                }
            }
        }
        ContentSection {
            icon: "mouse"
            shape: MaterialShape.Shape.Cookie4Sided
            title: Translation.tr("Mouse wheel zones")
            visible: Quickshell.screens.length > 0

            GroupedList {
                ColumnLayout {
                    spacing: 4

                    Repeater {
                        model: Quickshell.screens
                        delegate: ConfigComboBox {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            text: modelData.name
                            description: Translation.tr("Wheel sound device")
                            buttonIcon: "monitor"
                            model: page.wheelDeviceOptions
                            textRole: "displayName"
                            currentValue: Audio.wheelDeviceAssignment(modelData.name)
                            enabled: AudioDevices.sinks.length > 1
                            onSelected: newValue => Audio.setWheelDevice(modelData.name, newValue)
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.leftMargin: 8
                        Layout.rightMargin: 8
                        visible: AudioDevices.sinks.length <= 1
                        text: Translation.tr("Only one output device: every monitor uses it.")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
        ContentSection {
            icon: "hearing"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("Sound safety")
            Layout.fillWidth: true

            GroupedList {
                Layout.fillWidth: true

                ConfigSwitch {
                    buttonIcon: "hearing"
                    text: Translation.tr("Earbang protection")
                    checked: Config.options.audio.protection.enable
                    onCheckedChanged: Config.options.audio.protection.enable = checked
                }

                ConfigRow {
                    uniform: true
                    enabled: Config.options.audio.protection.enable

                    ConfigSpinBox {
                        text: Translation.tr("Maximum volume increase")
                        value: Config.options.audio.protection.maxAllowedIncrease
                        from: 0
                        to: 100
                        onValueChanged: Config.options.audio.protection.maxAllowedIncrease = value
                    }
                    ConfigSpinBox {
                        text: Translation.tr("Maximum volume")
                        value: Config.options.audio.protection.maxAllowed
                        from: 0
                        to: 150
                        onValueChanged: Config.options.audio.protection.maxAllowed = value
                    }
                }
            }
        }
        ContentSection {
            icon: "notification_sound"
            shape: MaterialShape.Shape.Clover8Leaf
            title: Translation.tr("Sound effects")
            GroupedList {
                ConfigSwitch {
                    buttonIcon: "battery_android_full"
                    text: Translation.tr("Battery")
                    enabled: Battery.available
                    checked: Config.options.sounds.battery
                    onCheckedChanged: {
                        Config.options.sounds.battery = checked;
                    }
                }
                ConfigSwitch {
                    buttonIcon: "av_timer"
                    text: Translation.tr("Pomodoro")
                    checked: Config.options.sounds.pomodoro
                    onCheckedChanged: {
                        Config.options.sounds.pomodoro = checked;
                    }
                }
            }

            ContentSubsection {
                title: Translation.tr("Football")
                visible: Config.options.sidebar.football.enable

                GroupedList {
                    ConfigSwitch {
                        buttonIcon: "notifications_active"
                        text: Translation.tr("Live alerts")
                        checked: Config.options.sidebar.football.alerts
                        onCheckedChanged: { Config.options.sidebar.football.alerts = checked }
                    }
                    ConfigSelectionArray {
                        text: Translation.tr("Alerts for")
                        icon: "filter_alt"
                        currentValue: Config.options.sidebar.football.alertsScope
                        onSelected: newValue => { Config.options.sidebar.football.alertsScope = newValue }
                        options: [
                            { displayName: Translation.tr("My parlay"), icon: "layers", value: "parlay" },
                            { displayName: Translation.tr("All matches"), icon: "public", value: "all" }
                        ]
                    }
                    ConfigSwitch {
                        buttonIcon: "campaign"
                        text: Translation.tr("Goal sound")
                        checked: Config.options.sidebar.football.goalSound
                        onCheckedChanged: { Config.options.sidebar.football.goalSound = checked }
                    }
                    ConfigTextArea {
                        id: goalFileField
                        Layout.fillWidth: true
                        fieldWidth: 320
                        buttonIcon: "audio_file"
                        text: Translation.tr("Goal sound file (empty = default)")
                        placeholderText: "~/Music/goal.ogg"
                        value: Config.options.sidebar.football.goalSoundPath
                        onValueChanged: goalFileTimer.restart()

                        Timer {
                            id: goalFileTimer
                            interval: 600
                            onTriggered: Config.options.sidebar.football.goalSoundPath = goalFileField.value
                        }
                    }
                    ConfigSwitch {
                        buttonIcon: "flag"
                        text: Translation.tr("Corner sound")
                        checked: Config.options.sidebar.football.cornerSound
                        onCheckedChanged: { Config.options.sidebar.football.cornerSound = checked }
                    }
                    ConfigTextArea {
                        id: cornerFileField
                        Layout.fillWidth: true
                        fieldWidth: 320
                        buttonIcon: "audio_file"
                        text: Translation.tr("Corner sound file (empty = default)")
                        placeholderText: "~/Music/corner.ogg"
                        value: Config.options.sidebar.football.cornerSoundPath
                        onValueChanged: cornerFileTimer.restart()

                        Timer {
                            id: cornerFileTimer
                            interval: 600
                            onTriggered: Config.options.sidebar.football.cornerSoundPath = cornerFileField.value
                        }
                    }
                    ConfigSwitch {
                        buttonIcon: "notifications"
                        text: Translation.tr("Goal notifications")
                        checked: Config.options.sidebar.football.notify
                        onCheckedChanged: { Config.options.sidebar.football.notify = checked }
                    }
                    ConfigSpinBox {
                        icon: "volume_up"
                        text: Translation.tr("Sound volume")
                        value: Config.options.sidebar.football.soundVolume
                        from: 0
                        to: 100
                        stepSize: 5
                        onValueChanged: { Config.options.sidebar.football.soundVolume = value }
                    }
                }
            }
        }
    }
}
