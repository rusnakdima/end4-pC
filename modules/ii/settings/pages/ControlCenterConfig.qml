import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: page
    forceWidth: true

    // Utility buttons moved here from BarConfig; keep the visibility helper
    // local instead of reading BarConfig's `page` scope.
    readonly property var barOptions: Config.options.bar
    readonly property var usedWidgets: {
        const layouts = barOptions.layouts ?? {};
        return [...(layouts.leftLayout ?? []), ...(layouts.middleLayout ?? []), ...(layouts.rightLayout ?? [])];
    }
    function isUsed(id) { return page.usedWidgets.includes(id) }

    readonly property var sidebarToggleTypes: ["network", "bluetooth", "idleInhibitor", "mic", "audio", "nightLight", "liveWallpaper", "waydroid"]
    readonly property var actionToggleIds: ["network", "bluetooth", "easyEffects", "powerProfile", "idleInhibitor", "nightLight", "darkMode", "antiFlashbang", "cloudflareWarp", "mic", "musicRecognition", "notifications", "onScreenKeyboard", "gameMode", "screenSnip", "colorPicker"]

    function setSidebarToggleEnabled(type, enabled) {
        const toggles = Config.options.sidebar.quickToggles.android.toggles ?? [];
        const next = [];
        for (const entry of toggles) {
            if (entry.type !== type) next.push(entry);
        }
        if (enabled) next.push({ size: 1, type: type });
        Config.options.sidebar.quickToggles.android.toggles = next;
    }

    function sidebarToggleEnabled(type) {
        const toggles = Config.options.sidebar.quickToggles.android.toggles ?? [];
        return toggles.some(entry => entry.type === type);
    }

    function moveSidebarToggle(type, delta) {
        const toggles = Config.options.sidebar.quickToggles.android.toggles ?? [];
        const index = toggles.findIndex(entry => entry.type === type);
        const target = index + delta;
        if (index < 0 || target < 0 || target >= toggles.length) return;
        const next = toggles.slice();
        const moved = next.splice(index, 1)[0];
        next.splice(target, 0, moved);
        Config.options.sidebar.quickToggles.android.toggles = next;
    }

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
                ConfigSwitch {
                    id: sidebarTogglesEnabled
                    buttonIcon: "dashboard_customize"
                    text: Translation.tr("Android-style quick toggles")
                    checked: Config.options.sidebar.quickToggles.style === "android"
                    onCheckedChanged: Config.options.sidebar.quickToggles.style = checked ? "android" : "default"
                }
                ConfigSpinBox {
                    id: toggleColumns
                    text: Translation.tr("Toggle columns")
                    value: Config.options.sidebar.quickToggles.android.columns
                    from: 2
                    to: 8
                    onValueChanged: Config.options.sidebar.quickToggles.android.columns = value
                    ConfigBinding {
                        target: toggleColumns
                        property: "value"
                        value: Config.options.sidebar.quickToggles.android.columns
                    }
                }
            }
        }

        ContentSection {
            icon: "tune"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("Sidebar quick toggles")
            Layout.fillWidth: true
            GroupedList {
                Layout.fillWidth: true
                Repeater {
                    model: page.sidebarToggleTypes
                    delegate: ConfigRow {
                        required property string modelData
                        ConfigSwitch {
                            property bool isEnabled: page.sidebarToggleEnabled(modelData)
                            buttonIcon: "bolt"
                            text: modelData
                            checked: isEnabled
                            onUserToggled: value => {
                                isEnabled = value
                                page.setSidebarToggleEnabled(modelData, value)
                            }
                        }
                        RippleButton {
                            enabled: page.sidebarToggleEnabled(modelData)
                            buttonText: "↑"
                            onClicked: page.moveSidebarToggle(modelData, -1)
                        }
                        RippleButton {
                            enabled: page.sidebarToggleEnabled(modelData)
                            buttonText: "↓"
                            onClicked: page.moveSidebarToggle(modelData, 1)
                        }
                    }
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
                Repeater {
                    model: page.actionToggleIds
                    delegate: ConfigSwitch {
                        required property string modelData
                        property bool isEnabled: (Config.options.waffles.actionCenter.toggles ?? []).includes(modelData)
                        buttonIcon: "bolt"
                        text: modelData
                        checked: isEnabled
                        onUserToggled: value => {
                            isEnabled = value
                            page.toggleActionToggle(modelData)
                        }
                    }
                }
            }
        }

        ContentSection {
            icon: "view_column"
            shape: MaterialShape.Shape.None
            title: Translation.tr("Bar layout")
            Layout.fillWidth: true
            GroupedList {
                Layout.fillWidth: true
                ConfigSelectionArray {
                    text: Translation.tr("Layout")
                    icon: "view_column"
                    currentValue: Config.options.bar.layouts.current ?? ""
                    options: (Config.options.bar.layouts.available ?? []).map(name => ({ displayName: name, value: name }))
                    onSelected: newValue => Config.options.bar.layouts.current = newValue
                }
            }
        }

        ContentSection {
            icon: "buttons_alt"
            shape: MaterialShape.Shape.SoftBurst
            title: Translation.tr("Utility buttons")
            visible: page.isUsed("utilButtons")

            GroupedList {
                ConfigRow {
                    uniform: true
                    ConfigSwitch {
                        buttonIcon: "screenshot_region"
                        text: Translation.tr("Screen snip")
                        checked: barOptions.utilButtons.showScreenSnip
                        onCheckedChanged: { barOptions.utilButtons.showScreenSnip = checked }
                    }
                    ConfigSwitch {
                        buttonIcon: "colorize"
                        text: Translation.tr("Color picker")
                        checked: barOptions.utilButtons.showColorPicker
                        onCheckedChanged: { barOptions.utilButtons.showColorPicker = checked }
                    }
                }
                ConfigRow {
                    uniform: true
                    ConfigSwitch {
                        buttonIcon: "keyboard"
                        text: Translation.tr("Keyboard toggle")
                        checked: barOptions.utilButtons.showKeyboardToggle
                        onCheckedChanged: { barOptions.utilButtons.showKeyboardToggle = checked }
                    }
                    ConfigSwitch {
                        buttonIcon: "mic"
                        text: Translation.tr("Mic toggle")
                        checked: barOptions.utilButtons.showMicToggle
                        onCheckedChanged: { barOptions.utilButtons.showMicToggle = checked }
                    }
                }
                ConfigRow {
                    uniform: true
                    ConfigSwitch {
                        buttonIcon: "dark_mode"
                        text: Translation.tr("Dark/Light toggle")
                        checked: barOptions.utilButtons.showDarkModeToggle
                        onCheckedChanged: { barOptions.utilButtons.showDarkModeToggle = checked }
                    }
                    ConfigSwitch {
                        buttonIcon: "speed"
                        text: Translation.tr("Performance Profile")
                        checked: barOptions.utilButtons.showPerformanceProfileToggle
                        onCheckedChanged: { barOptions.utilButtons.showPerformanceProfileToggle = checked }
                    }
                }
                ConfigRow {
                    uniform: true
                    ConfigSwitch {
                        buttonIcon: "screen_record"
                        text: Translation.tr("Record Screen")
                        checked: barOptions.utilButtons.showScreenRecord
                        onCheckedChanged: { barOptions.utilButtons.showScreenRecord = checked }
                    }
                    ConfigSwitch {
                        buttonIcon: "speech_to_text"
                        text: Translation.tr("Speech to Text")
                        checked: barOptions.utilButtons.showSttToggle
                        onCheckedChanged: { barOptions.utilButtons.showSttToggle = checked }
                    }
                }
                ConfigRow {
                    uniform: true
                    ConfigSwitch {
                        buttonIcon: "imagesmode"
                        text: Translation.tr("Wallpapers Toggle")
                        checked: barOptions.utilButtons.showWallpaperToggle
                        onCheckedChanged: { barOptions.utilButtons.showWallpaperToggle = checked }
                    }
                    ConfigRowSpacer {}
                }
            }
        }
    }
}
