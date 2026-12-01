import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/*
 * Advanced options that exist in Config.qml and are used by the shell but had
 * no GUI after the Settings redesign. Ownership is pinned by
 * ConfigOptionCatalog: none of these keys appears in another settings pane.
 */
ContentPage {
    id: page
    forceWidth: true
    property bool resetArmed: false

    function resetAdvanced() {
        ConfigBackups.exportBackupThen("before-all-settings-reset", () => {
            const defaults = ConfigOptionCatalog.defaults;
            for (const path of ConfigOptionCatalog.paths) {
                if (path in defaults) Config.setNestedValue(path, defaults[path]);
            }
        });
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 20

        ContentSection {
            icon: "swap_horiz"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("Window switching")
            Layout.fillWidth: true
            GroupedList {
                Layout.fillWidth: true
                ConfigSwitch {
                    buttonIcon: "swap_horiz"
                    text: Translation.tr("Enable window switcher")
                    checked: Config.options.windowSwitcher.enable
                    onCheckedChanged: Config.options.windowSwitcher.enable = checked
                }
                ConfigSpinBox {
                    icon: "dashboard_customize"
                    text: Translation.tr("Card width")
                    value: Config.options.windowSwitcher.cardWidth
                    from: 200; to: 800
                    onValueChanged: Config.options.windowSwitcher.cardWidth = value
                }
                ConfigSelectionArray {
                    text: Translation.tr("Window scope")
                    icon: "apps"
                    currentValue: Config.options.windowSwitcher.scope
                    options: [
                        { displayName: Translation.tr("All monitors"), icon: "apps", value: "all" },
                        { displayName: Translation.tr("Focused monitor"), icon: "monitor", value: "monitor" },
                        { displayName: Translation.tr("Current workspace"), icon: "steppers", value: "workspace" }
                    ]
                    onSelected: newValue => Config.options.windowSwitcher.scope = newValue
                }
                ConfigSelectionArray {
                    text: Translation.tr("View mode")
                    icon: "grid_view"
                    currentValue: Config.options.windowSwitcher.viewMode
                    options: [
                        { displayName: Translation.tr("List"), icon: "view_carousel", value: "list" },
                        { displayName: Translation.tr("Grid"), icon: "grid_view", value: "grid" }
                    ]
                    onSelected: newValue => Config.options.windowSwitcher.viewMode = newValue
                }
                ConfigSpinBox {
                    icon: "grid_view"
                    text: Translation.tr("Grid columns")
                    value: Config.options.windowSwitcher.gridColumns
                    from: 0; to: 8
                    onValueChanged: Config.options.windowSwitcher.gridColumns = value
                }
                ConfigSelectionArray {
                    text: Translation.tr("Workspace scope")
                    icon: "steppers"
                    currentValue: Config.options.windowSwitcher.workspaceScope
                    options: [
                        { displayName: Translation.tr("Monitor"), icon: "monitor", value: "monitor" },
                        { displayName: Translation.tr("All monitors"), icon: "apps", value: "all" }
                    ]
                    onSelected: newValue => Config.options.windowSwitcher.workspaceScope = newValue
                }
                ConfigSpinBox {
                    icon: "steppers"
                    text: Translation.tr("Workspaces per monitor")
                    value: Config.options.windowSwitcher.workspacesPerMonitor
                    from: 1; to: 20
                    onValueChanged: Config.options.windowSwitcher.workspacesPerMonitor = value
                }
                ConfigSwitch {
                    buttonIcon: "open_in_full"
                    text: Translation.tr("Overview Windows")
                    checked: Config.options.overviewWindows.enable
                    onCheckedChanged: Config.options.overviewWindows.enable = checked
                }
            }
        }

        ContentSection {
            icon: "keyboard"
            shape: MaterialShape.Shape.Circle
            title: Translation.tr("On-screen keyboard")
            Layout.fillWidth: true
            GroupedList {
                Layout.fillWidth: true
                ConfigTextArea {
                    Layout.fillWidth: true
                    buttonIcon: "keyboard"
                    text: Translation.tr("Keyboard layout")
                    value: Config.options.osk.layout
                    onValueChanged: Config.options.osk.layout = value
                }
                ConfigSwitch {
                    buttonIcon: "keyboard_alt"
                    text: Translation.tr("Pin on startup")
                    checked: Config.options.osk.pinnedOnStartup
                    onCheckedChanged: Config.options.osk.pinnedOnStartup = checked
                }
            }
        }

        ContentSection {
            icon: "mouse"
            shape: MaterialShape.Shape.Gem
            title: Translation.tr("Bar auto-hide")
            Layout.fillWidth: true
            GroupedList {
                Layout.fillWidth: true
                ConfigSpinBox {
                    icon: "mouse"
                    text: Translation.tr("Hover region width")
                    value: Config.options.bar.autoHide.hoverRegionWidth
                    from: 1; to: 40
                    onValueChanged: Config.options.bar.autoHide.hoverRegionWidth = value
                }
                ConfigSwitch {
                    buttonIcon: "toggle_on"
                    text: Translation.tr("Show while Super is held")
                    checked: Config.options.bar.autoHide.showWhenPressingSuper.enable
                    onCheckedChanged: Config.options.bar.autoHide.showWhenPressingSuper.enable = checked
                }
                ConfigSpinBox {
                    icon: "speed"
                    text: Translation.tr("Show delay (ms)")
                    value: Config.options.bar.autoHide.showWhenPressingSuper.delay
                    from: 0; to: 1000
                    onValueChanged: Config.options.bar.autoHide.showWhenPressingSuper.delay = value
                }
            }
        }

        ContentSection {
            icon: "opacity"
            shape: MaterialShape.Shape.Square
            title: Translation.tr("Overlay settings")
            Layout.fillWidth: true
            GroupedList {
                Layout.fillWidth: true
                ConfigSlider {
                    buttonIcon: "opacity"
                    text: Translation.tr("Click-through opacity")
                    value: Config.options.overlay.clickthroughOpacity
                    from: 0; to: 1
                    stepSize: 0.05
                    onMoved: Config.options.overlay.clickthroughOpacity = value
                }
            }
        }

        ContentSection {
            icon: "schedule"
            shape: MaterialShape.Shape.Sunny
            title: Translation.tr("Night light")
            Layout.fillWidth: true
            GroupedList {
                Layout.fillWidth: true
                ConfigSwitch {
                    buttonIcon: "schedule"
                    text: Translation.tr("Automatic schedule")
                    checked: Config.options.light.night.automatic
                    onCheckedChanged: Config.options.light.night.automatic = checked
                }
                ConfigTextArea {
                    Layout.fillWidth: true
                    buttonIcon: "schedule"
                    text: Translation.tr("From (HH:mm)")
                    value: Config.options.light.night.from
                    onValueChanged: Config.options.light.night.from = value
                }
                ConfigTextArea {
                    Layout.fillWidth: true
                    buttonIcon: "schedule"
                    text: Translation.tr("To (HH:mm)")
                    value: Config.options.light.night.to
                    onValueChanged: Config.options.light.night.to = value
                }
                ConfigSpinBox {
                    icon: "widgets"
                    text: Translation.tr("Colour temperature")
                    value: Config.options.light.night.colorTemperature
                    from: 1000; to: 12000
                    onValueChanged: Config.options.light.night.colorTemperature = value
                }
            }
        }

        ContentSection {
            icon: "settings_backup_restore"
            shape: MaterialShape.Shape.Square
            title: Translation.tr("Advanced reset")
            Layout.fillWidth: true
            GroupedList {
                Layout.fillWidth: true
                RippleButton {
                    Layout.fillWidth: true
                    buttonIcon: "restart_alt"
                    buttonText: page.resetArmed
                        ? Translation.tr("Confirm reset of advanced options")
                        : Translation.tr("Reset advanced options")
                    onClicked: {
                        if (!page.resetArmed) {
                            page.resetArmed = true;
                            return;
                        }
                        page.resetAdvanced();
                        page.resetArmed = false;
                    }
                }
            }
        }
    }
}
