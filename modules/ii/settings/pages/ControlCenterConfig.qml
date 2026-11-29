import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: page
    forceWidth: true

    // This pane owns only Control Center settings. The sidebar quick toggles
    // live on Quick, Utility buttons on Tools and the bar layout on Bar.
    readonly property var actionToggleIds: ["network", "bluetooth", "easyEffects", "powerProfile", "idleInhibitor", "nightLight", "darkMode", "antiFlashbang", "cloudflareWarp", "mic", "musicRecognition", "notifications", "onScreenKeyboard", "gameMode", "screenSnip", "colorPicker"]

    readonly property var actionToggleIcons: ({
        network: "wifi",
        bluetooth: "bluetooth",
        easyEffects: "graphic_eq",
        powerProfile: "speed",
        idleInhibitor: "coffee",
        nightLight: "bedtime",
        darkMode: "dark_mode",
        antiFlashbang: "brightness_7",
        cloudflareWarp: "cloud",
        mic: "mic",
        musicRecognition: "music_note",
        notifications: "notifications",
        onScreenKeyboard: "keyboard",
        gameMode: "sports_esports",
        screenSnip: "screenshot_region",
        colorPicker: "colorize"
    })

    readonly property var actionToggleLabels: ({
        network: Translation.tr("Network"),
        bluetooth: Translation.tr("Bluetooth"),
        easyEffects: Translation.tr("Equalizer"),
        powerProfile: Translation.tr("Performance profile"),
        idleInhibitor: Translation.tr("Keep awake"),
        nightLight: Translation.tr("Night light"),
        darkMode: Translation.tr("Dark mode"),
        antiFlashbang: Translation.tr("Flashbang protection"),
        cloudflareWarp: Translation.tr("Cloudflare WARP"),
        mic: Translation.tr("Microphone"),
        musicRecognition: Translation.tr("Music recognition"),
        notifications: Translation.tr("Notifications"),
        onScreenKeyboard: Translation.tr("On-screen keyboard"),
        gameMode: Translation.tr("Game mode"),
        screenSnip: Translation.tr("Screen snip"),
        colorPicker: Translation.tr("Color picker")
    })

    function actionToggleIcon(id) { return page.actionToggleIcons[id] ?? "tune" }

    function toggleActionToggle(id) {
        const current = Config.options.waffles.actionCenter.toggles ?? [];
        Config.options.waffles.actionCenter.toggles = current.includes(id)
            ? current.filter(entry => entry !== id)
            : current.concat([id]);
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 20

        ContentSection {
            icon: "dashboard_customize"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("Control Center")
            Layout.fillWidth: true
            GroupedList {
                Layout.fillWidth: true
                // The style and column controls now live in Quick's
                // "Sidebar quick toggles" section. Link there instead of
                // keeping a second copy of the same option bindings.
                RippleButton {
                    Layout.fillWidth: true
                    buttonIcon: "tune"
                    buttonText: Translation.tr("Sidebar quick toggles are configured in Quick settings")
                    onClicked: GlobalStates.openSettingsAt("quick", "", Translation.tr("Sidebar quick toggles"), "")
                }
            }
        }

        ContentSection {
            icon: "notifications"
            shape: MaterialShape.Shape.Circle
            title: Translation.tr("Action Center toggles")
            Layout.fillWidth: true
            GroupedList {
                Layout.fillWidth: true
                // Keep the repeated rows in one measurable group so the card
                // grows with them instead of stacking them at the top.
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Repeater {
                        model: page.actionToggleIds
                        delegate: ConfigSwitch {
                            required property string modelData
                            property bool isEnabled: (Config.options.waffles.actionCenter.toggles ?? []).includes(modelData)
                            buttonIcon: page.actionToggleIcon(modelData)
                            text: page.actionToggleLabels[modelData] ?? modelData
                            checked: isEnabled
                            onUserToggled: value => {
                                isEnabled = value
                                page.toggleActionToggle(modelData)
                            }
                        }
                    }
                }
            }
        }

    }
}
