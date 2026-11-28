import QtQuick
import QtQuick.Layouts
import Quickshell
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
                        to: 154
                        onValueChanged: Config.options.audio.protection.maxAllowed = value
                    }
                }
            }
        }

        ContentSection {
            icon: "volume_up"
            shape: MaterialShape.Shape.Circle
            title: Translation.tr("Sound")
            GroupedList {
                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Open Sound settings")
                    icon.name: "volume_up"
                    onClicked: GlobalStates.openSettingsAt("sound", "", "", "")
                }
            }
        }
        ContentSection {
            icon: "notification_sound"
            shape: MaterialShape.Shape.Clover8Leaf
            title: Translation.tr("Sounds")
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
