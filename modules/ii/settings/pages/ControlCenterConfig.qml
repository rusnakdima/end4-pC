import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: page
    forceWidth: true

    // Kept for the bar deep links; the toggles themselves live on the Quick,
    // Tools and Bar pages so this pane only owns Control Center settings.
    readonly property var barOptions: Config.options.bar
    readonly property var usedWidgets: {
        const layouts = barOptions.layouts ?? {};
        return [...(layouts.leftLayout ?? []), ...(layouts.middleLayout ?? []), ...(layouts.rightLayout ?? [])];
    }
    function isUsed(id) { return page.usedWidgets.includes(id) }

    readonly property var actionToggleIds: ["network", "bluetooth", "easyEffects", "powerProfile", "idleInhibitor", "nightLight", "darkMode", "antiFlashbang", "cloudflareWarp", "mic", "musicRecognition", "notifications", "onScreenKeyboard", "gameMode", "screenSnip", "colorPicker"]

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
        }

    }
}
