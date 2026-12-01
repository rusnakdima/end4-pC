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
        hotspot: "wifi_tethering",
        liveWallpaper: "wallpaper",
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
        hotspot: Translation.tr("Hotspot"),
        liveWallpaper: Translation.tr("Live wallpaper"),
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

    readonly property bool iiPanel: (Config.options.panelFamily ?? "ii") === "ii"
    readonly property bool iiAndroid: page.iiPanel && Config.options.sidebar.quickToggles.style === "android"
    readonly property bool iiClassic: page.iiPanel && Config.options.sidebar.quickToggles.style === "classic"

    // The classic quick panel can only render these toggles. Switches outside
    // this list belong to the android grid or the Waffle action center.
    readonly property var classicToggleIds: ["network", "bluetooth", "hotspot", "nightLight", "liveWallpaper", "gameMode", "idleInhibitor", "easyEffects", "cloudflareWarp"]
    readonly property var visibleToggleIds: page.iiClassic
        ? page.classicToggleIds.slice()
        : page.actionToggleIds

    function actionToggleIcon(id) { return page.actionToggleIcons[id] ?? "tune" }

    // Resolve the toggle list the quick panel that is actually on screen reads.
    function activeToggleTarget() {
        if (page.iiAndroid) return Config.options.sidebar.quickToggles.android;
        if (page.iiClassic) return Config.options.sidebar.quickToggles.classic;
        return Config.options.waffles.actionCenter;
    }

    function isToggleEnabled(id) {
        const list = page.activeToggleTarget().toggles ?? [];
        return list.some(entry => entry === id || (entry && entry.type === id));
    }

    function toggleActionToggle(id) {
        const target = page.activeToggleTarget();
        const current = (target.toggles ?? []).slice();
        const index = current.findIndex(entry => entry === id || (entry && entry.type === id));
        if (index !== -1) current.splice(index, 1);
        else current.push(page.iiAndroid ? { type: id, size: 1 } : id);
        target.toggles = current;
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 20


        ContentSection {
            icon: "notifications"
            shape: MaterialShape.Shape.Circle
            title: Translation.tr("Control Center toggles")
            Layout.fillWidth: true
            GroupedList {
                Layout.fillWidth: true
                // Keep the repeated rows in one measurable group so the card
                // grows with them instead of stacking them at the top.
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Repeater {
                        model: page.visibleToggleIds
                        delegate: ConfigSwitch {
                            required property string modelData
                            property bool isEnabled: page.isToggleEnabled(modelData)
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


        ContentSection {
            icon: "link"
            shape: MaterialShape.Shape.Circle
            title: Translation.tr("Related settings")
            Layout.fillWidth: true
            GroupedList {
                Layout.fillWidth: true
                RippleButton {
                    buttonIcon: "tune"
                    buttonText: Translation.tr("Sidebar quick toggles (Quick settings)")
                    onClicked: GlobalStates.openSettingsAt("quick", "", Translation.tr("Sidebar quick toggles"), "")
                }
            }
        }
    }

}
