import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

import Quickshell.Hyprland

ContentPage {
    id: page
    readonly property var barOptions: Config.options.bar
readonly property var notificationOptions: Config.options.notifications
    readonly property bool defaultWorkspacesDesign: (barOptions.workspaces.style ?? "default") === "default"
    readonly property string barLayoutTitle: Translation.tr("Bar layout")
    forceWidth: true

    readonly property color leftIconColor: {
        const name = Config.options.custom.iconColor || "onLayer0"
        return Appearance.colors[`col${name.charAt(0).toUpperCase()}${name.slice(1)}`] ?? Appearance.colors.colOnLayer0
    }

    property var allWidgets: [
        { id: "leftSidebarButton", name: Translation.tr("Left Sidebar Button"),  icon: "left_panel_open",      lane: "left" },
        { id: "workspaces",        name: Translation.tr("Workspaces"),           icon: "steppers",              lane: "left" },
        { id: "weatherBar",        name: Translation.tr("Weather"),              icon: "flare",                 lane: "right" },
        { id: "liveWallpaper",     name: Translation.tr("Live wallpaper"),        icon: "play_pause",            lane: "middle" },
        { id: "media",             name: Translation.tr("Media"),                icon: "music_note",            lane: "middle" },
        { id: "resources",         name: Translation.tr("Resources"),            icon: "empty_dashboard",       lane: "left" },
        { id: "systemIcons",       name: Translation.tr("System Icons"),         icon: "info",                  lane: "right" },
        { id: "networkSpeed",      name: Translation.tr("Network Speed"),        icon: "network_check",         lane: "left" },
        { id: "clockWidget",       name: Translation.tr("Clock"),                icon: "schedule",              lane: "middle" },
        { id: "utilButtons",       name: Translation.tr("Util Buttons"),         icon: "toggle_on",             lane: "right" },
        { id: "sysTray",           name: Translation.tr("Tray"),                 icon: "inbox",                 lane: "right" },
        { id: "batteryIndicator",  name: Translation.tr("Battery"),              icon: "battery_android_frame_full", lane: "right" },
        { id: "bluetooth",         name: Translation.tr("Bluetooth"),            icon: "bluetooth",             lane: "right" },
        { id: "activeWindow",      name: Translation.tr("Active Window"),        icon: "subtitles",             lane: "left" },
        { id: "powerButton",       name: Translation.tr("Power Button"),         icon: "power_settings_new",    lane: "right" },
        { id: "updatesCount",      name: Translation.tr("Updates"),              icon: "deployed_code_update",  lane: "right" },
        { id: "docktoPanel",       name: Translation.tr("Dock to Panel"),        icon: "apps",                  lane: "left" },
        { id: "visualizer",        name: Translation.tr("Visualizer"),           icon: "graphic_eq",            lane: "middle" },
        { id: "hyprlandXkbIndicator", name: Translation.tr("Keyboard Layout"),   icon: "keyboard",              lane: "right" },
        { id: "divisor",           name: Translation.tr("Divider"),              icon: "horizontal_distribute", lane: "middle" },
        { id: "launcherButton",    name: Translation.tr("Launcher Button"),     icon: "search",                lane: "left" },
        { id: "aiUsage",           name: Translation.tr("AI Usage"),            icon: "neurology",             lane: "left" },
        { id: "avatar",            name: Translation.tr("Avatar"),              icon: "account_circle",        lane: "right" },
    ]

    function availableFor(section) {
        let used = [
            ...barOptions.layouts.leftLayout,
            ...barOptions.layouts.middleLayout,
            ...barOptions.layouts.rightLayout
        ]
        if (section === "middle" && barOptions.layouts.middleLayout.length > 0) {
            return allWidgets.filter(w => {
                if (w.id === "divisor" && barOptions.borderless !== "transparent") return false
                const multipleAllowed = ["visualizer", "divisor"]
                return !used.includes(w.id) || multipleAllowed.includes(w.id)
            })
        }
        const multipleAllowed = ["visualizer", "divisor"]
        return allWidgets.filter(w => {
            if (w.id === "divisor" && barOptions.borderless !== "transparent") return false
            return !used.includes(w.id) || multipleAllowed.includes(w.id)
        })
    }

    readonly property var usedWidgets: {
        const layouts = barOptions.layouts
        const used = [...layouts.leftLayout, ...layouts.middleLayout, ...layouts.rightLayout]
        return used
    }

    function isUsed(id) {
        return page.usedWidgets.includes(id)
    }

    // Add or remove a single element without disturbing the other lanes.
    function toggleWidget(widgetId, enabled) {
        const widget = page.allWidgets.find(w => w.id === widgetId)
        const lane = widget?.lane ?? "right"
        let lists = {
            left: barOptions.layouts.leftLayout.slice(),
            middle: barOptions.layouts.middleLayout.slice(),
            right: barOptions.layouts.rightLayout.slice()
        }
        if (enabled) {
            if (!lists[lane].includes(widgetId)) lists[lane].push(widgetId)
        } else {
            for (const key of ["left", "middle", "right"])
                lists[key] = lists[key].filter(id => id !== widgetId)
        }
        barOptions.layouts.leftLayout = lists.left
        barOptions.layouts.middleLayout = lists.middle
        barOptions.layouts.rightLayout = lists.right
    }

    readonly property var widgetSections: ({
        sysTray: Translation.tr("Tray"),
        leftSidebarButton: Translation.tr("Left sidebar button"),
        divisor: Translation.tr("Divider"),
        utilButtons: Translation.tr("Utility buttons"),
        workspaces: Translation.tr("Workspaces"),
        resources: Translation.tr("Resources"),
        media: Translation.tr("Media"),
        aiUsage: Translation.tr("AI Usage")
    })

    function openWidgetSettings(id) {
        const title = page.widgetSections[id]
        if (!title) return;
        // These two sections now live in their own panes; goTo() on this page
        // can no longer reach them.
        if (id === "leftSidebarButton") {
            GlobalStates.openSettingsAt("quick", "", title, "");
            return;
        }
        if (id === "utilButtons") {
            GlobalStates.openSettingsAt("tools", "", title, "");
            return;
        }
        page.goTo(title, title)
    }

    function getWidgetName(id) {
        const w = allWidgets.find(w => w.id === id)
        return w ? w.name : id
    }

    // Config.options.bar.layouts has only leftLayout/middleLayout/rightLayout.
    // The old layout selector read .current/.available, which never existed;
    // these presets write the three real lists instead.
    readonly property var barLayoutPresets: [
        {
            value: "default", displayName: Translation.tr("Default"), icon: "view_column",
            left: ["launcherButton", "workspaces", "activeWindow", "windowControls"],
            middle: ["clockWidget"],
            right: ["sysTray", "utilButtons", "systemIcons", "powerButton"]
        },
        {
            value: "center", displayName: Translation.tr("Center only"), icon: "align_horizontal_center",
            left: [], middle: ["clockWidget"], right: []
        },
        {
            value: "compact", displayName: Translation.tr("Compact"), icon: "dashboard_customize",
            left: ["launcherButton", "workspaces"], middle: ["clockWidget"],
            right: ["sysTray", "powerButton"]
        }
    ]

    function currentBarLayoutPreset() {
        const layouts = barOptions.layouts
        const preset = page.barLayoutPresets.find(p =>
            JSON.stringify(p.left) === JSON.stringify(layouts.leftLayout)
            && JSON.stringify(p.middle) === JSON.stringify(layouts.middleLayout)
            && JSON.stringify(p.right) === JSON.stringify(layouts.rightLayout))
        return preset ? preset.value : "custom"
    }

    function applyBarLayoutPreset(value) {
        const preset = page.barLayoutPresets.find(p => p.value === value)
        if (!preset) return
        barOptions.layouts.leftLayout = Array.from(preset.left)
        barOptions.layouts.middleLayout = Array.from(preset.middle)
        barOptions.layouts.rightLayout = Array.from(preset.right)
    }

    ColumnLayout {
        id: mainLayout 
        Layout.fillWidth: true   
        Layout.fillHeight: true
        spacing: 20

        ContentSection {
            icon: "monitor"
            shape: MaterialShape.Shape.ClamShell
            visible: Hyprland.monitors.values.length > 1
            title: Translation.tr("Screens")
            ContentSubsection {
                title: Translation.tr("Show bar on")

                ColumnLayout {
                    id: monitorsCol
                    Layout.fillWidth: true
                    spacing: 2

                    Rectangle {
                        id: allRow
                        Layout.fillWidth: true
                        implicitHeight: allSwitchItem.implicitHeight + 16 + 8
                        color: Appearance.colors.colLayer1
                        topLeftRadius: Appearance.rounding.normal
                        topRightRadius: Appearance.rounding.normal
                        bottomLeftRadius: Appearance.rounding.unsharpenmore
                        bottomRightRadius: Appearance.rounding.unsharpenmore

                        ConfigSwitch {
                            id: allSwitchItem
                            anchors { fill: parent; margins: 8 }
                            buttonIcon: "tv_displays"
                            text: Translation.tr("All")
                            onCheckedChanged: {
                                if (checked) barOptions.screenList = []
                            }

                            Binding {
                                target: allSwitchItem
                                property: "checked"
                                value: barOptions.screenList.length === 0
                                restoreMode: Binding.RestoreBinding
                            }
                        }
                    }

                    Repeater {
                        model: Hyprland.monitors
                        delegate: Rectangle {
                            id: monitorRow
                            required property var modelData
                            required property int index
                            readonly property bool isLast: index === Hyprland.monitors.values.length - 1

                            Layout.fillWidth: true
                            implicitHeight: switchItem.implicitHeight + 16 + 8
                            color: Appearance.colors.colLayer1
                            topLeftRadius:     Appearance.rounding.unsharpenmore
                            topRightRadius:    Appearance.rounding.unsharpenmore
                            bottomLeftRadius:  isLast ? Appearance.rounding.normal : Appearance.rounding.unsharpenmore
                            bottomRightRadius: isLast ? Appearance.rounding.normal : Appearance.rounding.unsharpenmore

                            ConfigSwitch {
                                id: switchItem
                                anchors { fill: parent; margins: 8 }
                                buttonIcon: "monitor"
                                text: monitorRow.modelData.name
                                onCheckedChanged: {
                                    const allNames = Hyprland.monitors.values.map(m => m.name)
                                    let list = barOptions.screenList.length === 0 ? allNames.slice() : barOptions.screenList.slice()
                                    if (checked) {
                                        if (!list.includes(monitorRow.modelData.name)) list.push(monitorRow.modelData.name)
                                    } else {
                                        list = list.filter(s => s !== monitorRow.modelData.name)
                                    }
                                    barOptions.screenList = list.length === allNames.length ? [] : list
                                }

                                Binding {
                                    target: switchItem
                                    property: "checked"
                                    value: barOptions.screenList.length === 0 || barOptions.screenList.includes(monitorRow.modelData.name)
                                    restoreMode: Binding.RestoreBinding
                                }
                            }
                        }
                    }
                }
            }
        }
        ContentSection {
            icon: "dashboard_customize"
            shape: MaterialShape.Shape.Cookie6Sided
            title: Translation.tr("Bar elements")
            hint: Translation.tr("Enable an element to add it to the bar; turn it off to remove it")
            hintIcon: "info"
            Layout.fillWidth: true
            GroupedList {
                Layout.fillWidth: true
                Repeater {
                    model: page.allWidgets
                    ConfigSwitch {
                        required property var modelData
                        buttonIcon: modelData.icon ?? ""
                        text: modelData.name
                        checked: page.isUsed(modelData.id)
                        onCheckedChanged: {
                            if (checked === page.isUsed(modelData.id)) return
                            page.toggleWidget(modelData.id, checked)
                        }
                    }
                }
                RippleButton {
                    Layout.fillWidth: true
                    buttonIcon: "tune"
                    buttonText: Translation.tr("Open layout editor")
                    onClicked: page.goTo(page.barLayoutTitle, page.barLayoutTitle)
                }
            }
        }
        ContentSection {
            icon: "pivot_table_chart"
            shape: MaterialShape.Shape.Gem
            title: Translation.tr("Positioning & Styles")
            GroupedList {
                ConfigSelectionArray {
                    text: Translation.tr("Bar position")
                    icon: "swap_vert"
                    currentValue: (barOptions.bottom ? 1 : 0) | (barOptions.vertical ? 2 : 0)
                    onSelected: newValue => {
                        barOptions.bottom = (newValue & 1) !== 0;
                        barOptions.vertical = (newValue & 2) !== 0;
                    }
                    options: [
                        { displayName: Translation.tr("Top"),    icon: "arrow_upward",   value: 0 },
                        { displayName: Translation.tr("Left"),   icon: "arrow_back",     value: 2 },
                        { displayName: Translation.tr("Bottom"), icon: "arrow_downward", value: 1 },
                        { displayName: Translation.tr("Right"),  icon: "arrow_forward",  value: 3 }
                    ]
                }
                ConfigSelectionArray {
                    text: Translation.tr("Bar style")
                    icon: "style"
                    textOnlyWhenActive: true
                    currentValue: barOptions.cornerStyle
                    onSelected: newValue => { barOptions.cornerStyle = newValue; }
                    options: [
                        { displayName: Translation.tr("Hug"),     icon: "line_curve", value: 0 },
                        { displayName: Translation.tr("Split Hug"), icon: "splitscreen", value: 6 },
                        { displayName: Translation.tr("Float"),   icon: "view_day",   value: 1 },
                        { displayName: Translation.tr("Islands"), icon: "crop_3_2",   value: 2 },
                        { displayName: Translation.tr("M3"), icon: "interests",   value: 3 },
                        { displayName: Translation.tr("M3 Hug"), icon: "category", value: 4 },
                        { displayName: Translation.tr("Panel"), icon: "toolbar",   value: 5 }
                    ]
                }
                ConfigSelectionArray {
                    text: Translation.tr("Group style")
                    icon: "tab_group"
                    currentValue: barOptions.borderless
                    onSelected: newValue => { barOptions.borderless = newValue; }
                    options: [
                        { displayName: Translation.tr(""),          icon: "block",          value: "transparent" },
                        { displayName: Translation.tr("Pills"),     icon: "pill",           value: "pills" },
                        { displayName: Translation.tr("Separated"), icon: "view_column_2",  value: "separated" },
                        { displayName: Translation.tr("Segmented"), icon: "tablet",           value: "segmented" },
                    ]
                }
                ColorSelectionArray {
                    icon: "brush"
                    text: Translation.tr("Group Color")
                    options: ["primaryContainer", "secondaryContainer", "tertiaryContainer", "layer1", "layer0"]
                    currentValue: barOptions.groupColor
                    onSelected: newValue => {
                        barOptions.groupColor = newValue
                    }
                }
                ConfigRow {
                    uniform: true
                    ConfigSwitch {
                        buttonIcon: "variable_insert"
                        text: Translation.tr("Show Background")
                        enabled: barOptions.cornerStyle === 0 || barOptions.cornerStyle === 1
                        checked: barOptions.showBackground
                        onCheckedChanged: { barOptions.showBackground = checked; }
                    }
                    ConfigSelectionArray {
                        text: Translation.tr("Autohide")
                        icon: "preview_off"
                        currentValue: barOptions.autoHide.enable
                        onSelected: newValue => { barOptions.autoHide.enable = newValue; }
                        options: [
                            { displayName: Translation.tr("No"),  icon: "close", value: false },
                            { displayName: Translation.tr("Yes"), icon: "check", value: true }
                        ]
                    }
                }
                ConfigSwitch {
                    buttonIcon: "expand"
                    enabled: barOptions.showFrame
                    text: Translation.tr("Overlap windows when center-only")
                    checked: barOptions.centerOnlyReserveFrame
                    onCheckedChanged: { barOptions.centerOnlyReserveFrame = checked; }
                }
                ConfigRow {
                    uniform: true
                    ConfigSwitch {
                        id: showFrameSwitch
                        buttonIcon: "panorama_wide_angle"
                        text: Translation.tr("Show Frame")
                        checked: barOptions.showFrame

                        property bool switchReady: false
                        Component.onCompleted: Qt.callLater(() => switchReady = true)

                        onCheckedChanged: {
                            if (switchReady && checked) {
                                GlobalStates.refreshBar();
                            }
                            if (checked === barOptions.showFrame) return;
                            barOptions.showFrame = checked;
                        }
                        ConfigBinding {
                            target: showFrameSwitch
                            property: "checked"
                            value: barOptions.showFrame
                        }
                    }
                    ConfigSwitch {
                        buttonIcon: "colors"
                        enabled: barOptions.showFrame
                        text: Translation.tr("Follow Frame Color")
                        checked: barOptions.followFrameColor
                        onCheckedChanged: { barOptions.followFrameColor = checked; }
                    }
                }
                ConfigSpinBox {
                    icon: "eraser_size_1"
                    text: Translation.tr("Frame thickness")
                    value: barOptions.frameThickness
                    from: 2
                    to: 10
                    stepSize: 1
                    onValueChanged: {
                        barOptions.frameThickness = value;
                    }
                }
                ColorSelectionArray {
                    icon: "imagesearch_roller"
                    text: Translation.tr("Frame Color")
                    options: ["primaryContainer", "secondaryContainer", "tertiaryContainer", "layer0", "black"] // sorry only solid colors transparency looks bad
                    currentValue: barOptions.frameColor
                    onSelected: newValue => {
                        barOptions.frameColor = newValue
                    }
                }
            }
        }
        ContentSection {
            icon: "notifications"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("Notification badge")
            
            GroupedList {
                ConfigComboBox { // too much items for configselectionarray - I know it's not the best place to put this but I can change it later
                    text: Translation.tr("Popup position")
                    buttonIcon: "my_location" 
                    currentValue: notificationOptions.position
                    fieldWidth: 50
                    onSelected: newValue => {
                        notificationOptions.position = newValue;
                    }
                    model: [
                        {
                            displayName: Translation.tr("Top left"),
                            value: "top_left"
                        },
                        {
                            displayName: Translation.tr("Top center"),
                            value: "top_center"
                        },
                        {
                            displayName: Translation.tr("Top right"),
                            value: "top_right"
                        },
                        {
                            displayName: Translation.tr("Bottom left"),
                            value: "bottom_left"
                        },
                        {
                            displayName: Translation.tr("Bottom center"),
                            value: "bottom_center"
                        },
                        {
                            displayName: Translation.tr("Bottom right"),
                            value: "bottom_right"
                        }
                    ]
                }
                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Open notification settings")
                    buttonIcon: "notifications"
                    onClicked: GlobalStates.openSettingsAt("notifications", "", "", "")
                }
            }
        }
        ContentSection {
            shape: MaterialShape.Shape.Square
            icon: "inbox_customize"
            title: Translation.tr("Tray")
            visible: page.isUsed("sysTray")
            GroupedList {
                ConfigSwitch {
                    buttonIcon: "keep"; text: Translation.tr("Make icons pinned by default")
                    checked: Config.options.tray.invertPinnedItems
                    onCheckedChanged: { Config.options.tray.invertPinnedItems = checked; }
                }
                ConfigSwitch {
                    buttonIcon: "colors"; text: Translation.tr("Tint icons")
                    checked: Config.options.tray.monochromeIcons
                    onCheckedChanged: { Config.options.tray.monochromeIcons = checked; }
                }
            }
        }
        ContentSection {
            icon: "vertical_align_center"
            shape: MaterialShape.Shape.Diamond
            title: Translation.tr("Divider")
            visible: page.isUsed("divisor")

            GroupedList {
                ConfigSelectionArray {
                    text: Translation.tr("Style")
                    icon: "style"
                    currentValue: barOptions.divider.style
                    onSelected: newValue => { barOptions.divider.style = newValue; }
                    options: [
                        { displayName: Translation.tr("Line"),  icon: "more_vert",       value: "rect" },
                        { displayName: Translation.tr("Dot"),   icon: "fiber_manual_record", value: "dot" },
                        { displayName: Translation.tr("Space"), icon: "space_bar",       value: "space" }
                    ]
                }
                ConfigSpinBox {
                    icon: "width"
                    enabled: barOptions.divider.style === "space"
                    text: Translation.tr("Space width (px)")
                    value: barOptions.divider.spacing
                    from: 4
                    to: 400
                    stepSize: 2
                    onValueChanged: {
                        barOptions.divider.spacing = value;
                    }
                }
            }
        }
        ContentSection {
            shape: MaterialShape.Shape.Cookie12Sided
            icon: "steppers"; title: Translation.tr("Workspaces")
            visible: page.isUsed("workspaces")
            GroupedList {
                ConfigSelectionArray {
                    text: Translation.tr("Style")
                    icon: "style"
                    currentValue: barOptions.workspaces.style ?? "default"
                    onSelected: newValue => {
                        barOptions.workspaces.style = newValue
                    }
                    options: [
                        { displayName: Translation.tr("Default"), icon: "view_carousel",         value: "default" },
                        { displayName: Translation.tr("GNOME"),   icon: "more_horiz",            value: "gnome" },
                        { displayName: Translation.tr("Dots"),    icon: "hdr_weak",               value: "dots" },
                        { displayName: Translation.tr("Ticks"),   icon: "more_vert",             value: "ticks" }
                    ]
                }
                ConfigSpinBox {
                    icon: "view_column"; text: Translation.tr("Workspaces shown")
                    value: barOptions.workspaces.shown
                    from: 1; to: 30
                    onValueChanged: { barOptions.workspaces.shown = value; }
                }
                ConfigSwitch {
                    enabled: page.defaultWorkspacesDesign
                    buttonIcon: "counter_1"; text: Translation.tr("Always show numbers")
                    checked: barOptions.workspaces.alwaysShowNumbers
                    onCheckedChanged: { barOptions.workspaces.alwaysShowNumbers = checked; }
                }
                ConfigSwitch {
                    buttonIcon: "colors"; text: Translation.tr("Monochrome")
                    checked: barOptions.workspaces.monochromeIcons
                    onCheckedChanged: { barOptions.workspaces.monochromeIcons = checked; }
                }
                ConfigSelectionArray {
                    enabled: page.defaultWorkspacesDesign
                    opacity: page.defaultWorkspacesDesign ? 1 : 0.5
                    text: Translation.tr("Numbers style")
                    icon: "looks_3"
                    currentValue: JSON.stringify(barOptions.workspaces.numberMap)
                    onSelected: newValue => {
                        barOptions.workspaces.numberMap = JSON.parse(newValue)
                    }
                    options: [
                        { displayName: Translation.tr("Normal"),    icon: "timer_10",        value: '[]' },
                        { displayName: Translation.tr("Han chars"), icon: "glyphs",          value: '["一","二","三","四","五","六","七","八","九","十","十一","十二","十三","十四","十五","十六","十七","十八","十九","二十"]' },
                        { displayName: Translation.tr("Roman"),     icon: "account_balance", value: '["I","II","III","IV","V","VI","VII","VIII","IX","X","XI","XII","XIII","XIV","XV","XVI","XVII","XVIII","XIX","XX"]' }
                    ]
                }
                ConfigSwitch {
                    enabled: page.defaultWorkspacesDesign
                    buttonIcon: "award_star"; text: Translation.tr("Show app icons")
                    checked: barOptions.workspaces.showAppIcons
                    onCheckedChanged: { barOptions.workspaces.showAppIcons = checked; }
                }
                ConfigSelectionArray {
                    enabled: page.defaultWorkspacesDesign
                    opacity: page.defaultWorkspacesDesign ? 1 : 0.5
                    text: Translation.tr("Indicator style")
                    icon: "page_control"
                    currentValue: barOptions.workspaces.indicatorStyle ?? "icon"
                    onSelected: newValue => {
                        barOptions.workspaces.indicatorStyle = newValue
                    }
                    options: [
                        { displayName: Translation.tr("Dots"),  icon: "radio_button_checked",   value: "dot" },
                        { displayName: Translation.tr("Icons"), icon: "interests",              value: "icon" },
                    ]
                }
            }
        }
        ContentSection {
            icon: "battery_android_full"
            title: Translation.tr("Battery indicator")
            visible: page.isUsed("batteryIndicator")

            GroupedList {
                ConfigComboBox {
                    Layout.fillWidth: true
                    buttonIcon: "style"
                    text: Translation.tr("Battery style")
                    fieldWidth: 220
                    fixedWidth: true
                    currentValue: barOptions.battery.style
                    onSelected: newValue => { barOptions.battery.style = newValue }
                    model: [
                        { displayName: "Android", value: "bar" },
                        { displayName: "iOS", value: "ios" },
                        { displayName: "macOS", value: "macos" },
                        { displayName: "Windows", value: "windows" },
                        { displayName: Translation.tr("Ring"), value: "ring" },
                        { displayName: Translation.tr("Icon"), value: "icon" },
                        { displayName: Translation.tr("Number"), value: "number" }
                    ]
                }
                ConfigSwitch {
                    buttonIcon: "percent"
                    text: Translation.tr("Show percentage")
                    checked: barOptions.battery.showPercentage
                    onCheckedChanged: { barOptions.battery.showPercentage = checked }
                }
                ConfigSwitch {
                    buttonIcon: "bolt"
                    text: Translation.tr("Charging bolt")
                    checked: barOptions.battery.showCharging
                    onCheckedChanged: { barOptions.battery.showCharging = checked }
                }
            }
        }
        ContentSection {
            icon: "empty_dashboard"
            shape: MaterialShape.Shape.Burst
            title: Translation.tr("Resources")
            visible: page.isUsed("resources")

            GroupedList {
                ConfigRow {
                    uniform: true
                    ConfigSwitch {
                        buttonIcon: "planner_review"
                        text: Translation.tr("CPU")
                        checked: barOptions.resources.alwaysShowCpu
                        onCheckedChanged: { barOptions.resources.alwaysShowCpu = checked }
                    }
                    ConfigSwitch {
                        buttonIcon: "thermostat"
                        text: Translation.tr("CPU Temperature")
                        checked: barOptions.resources.alwaysShowCpuTemp
                        onCheckedChanged: { barOptions.resources.alwaysShowCpuTemp = checked }
                    }
                }
                ConfigRow {
                    uniform: true
                    ConfigSwitch {
                        buttonIcon: "memory"
                        text: Translation.tr("RAM")
                        checked: barOptions.resources.alwaysShowRam
                        onCheckedChanged: { barOptions.resources.alwaysShowRam = checked }
                    }
                    ConfigSwitch {
                        buttonIcon: "storage"
                        text: Translation.tr("Disk")
                        checked: barOptions.resources.alwaysShowDisk
                        onCheckedChanged: { barOptions.resources.alwaysShowDisk = checked }
                    }
                }
                ConfigSwitch {
                    buttonIcon: "swap_horiz"
                    text: Translation.tr("Swap")
                    checked: barOptions.resources.alwaysShowSwap
                    onCheckedChanged: { barOptions.resources.alwaysShowSwap = checked }
                }
                ConfigSwitch {
                    buttonIcon: "compress"
                    text: Translation.tr("Zram")
                    checked: barOptions.resources.alwaysShowZram
                    onCheckedChanged: { barOptions.resources.alwaysShowZram = checked }
                }
                ConfigSelectionArray {
                    text: Translation.tr("Style")
                    icon: "style"
                    currentValue: barOptions.resources.style
                    onSelected: newValue => { barOptions.resources.style = newValue; }
                    options: [
                        { displayName: Translation.tr("Filled"),    icon: "incomplete_circle",  value: "filled" },
                        { displayName: Translation.tr("Outline"),   icon: "circles",            value: "outline" },
                        { displayName: Translation.tr("Text"),      icon: "text_fields",        value: "text" }
                    ]
                }
                ConfigSwitch {
                    buttonIcon: "decimal_increase"; text: Translation.tr("Show Percentage")
                    checked: barOptions.resources.showValue
                    onCheckedChanged: { barOptions.resources.showValue = checked; }
                }
                ConfigSpinBox {
                    icon: "av_timer"
                    text: Translation.tr("Polling interval (ms)")
                    value: Config.options.resources.updateInterval
                    from: 100
                    to: 10000
                    stepSize: 100
                    onValueChanged: {
                        Config.options.resources.updateInterval = value;
                    }
                }
            }
        }
        ContentSection {
            icon: "neurology"
            title: Translation.tr("AI Usage")

            GroupedList {
                ConfigSwitch {
                    buttonIcon: "terminal"
                    text: Translation.tr("Claude Code")
                    checked: barOptions.aiUsage.claudeEnabled
                    onCheckedChanged: barOptions.aiUsage.claudeEnabled = checked
                }
                ConfigSwitch {
                    buttonIcon: "code"
                    text: Translation.tr("Codex")
                    checked: barOptions.aiUsage.codexEnabled
                    onCheckedChanged: barOptions.aiUsage.codexEnabled = checked
                }
            }
        }
        ContentSection {
            icon: "music_note"
            shape: MaterialShape.Shape.Sunny
            title: Translation.tr("Media")
            visible: page.isUsed("media")

            GroupedList {
                ConfigTextArea {
                    id: preferredPlayerField
                    Layout.fillWidth: true
                    buttonIcon: "play_circle"
                    text: Translation.tr("Preferred Player")
                    placeholderText: Translation.tr("e.g. spotify, firefox")
                    value: barOptions.media.preferredPlayer
                    onValueChanged: {
                        mediaDebounceTimer.restart();
                    }
                    ConfigBinding {
                        target: preferredPlayerField
                        property: "value"
                        value: barOptions.media.preferredPlayer
                    }

                    Timer {
                        id: mediaDebounceTimer
                        interval: 600
                        repeat: false
                        onTriggered: {
                            barOptions.media.preferredPlayer = preferredPlayerField.value;
                        }
                    }
                }
                ConfigSwitch {
                    buttonIcon: "keep"; text: Translation.tr("Pin media controls")
                    checked: barOptions.media.alwaysVisible
                    onCheckedChanged: { barOptions.media.alwaysVisible = checked; }
                }
                ConfigSwitch {
                    buttonIcon: "titlecase"; text: Translation.tr("Show only title")
                    checked: barOptions.media.onlyTitle
                    onCheckedChanged: { barOptions.media.onlyTitle = checked; }
                }
                ConfigSpinBox {
                    icon: "width"
                    text: Translation.tr("Max media width")
                    value: barOptions.media.maxWidth
                    from: 100
                    to: 500
                    stepSize: 10
                    onValueChanged: {
                        barOptions.media.maxWidth = value;
                    }
                }
            }
        }
        ContentSection {
            shape: MaterialShape.Shape.Clover8Leaf
            icon: "keyboard"
            title: Translation.tr("Waffle Bar Keyboard")
            visible: Config.options.panelFamily === "waffle"
            GroupedList {
                ConfigSwitch {
                    buttonIcon: "keyboard"
                    text: Translation.tr("Show keyboard layout button in the bar")
                    checked: Config.options.waffles.bar.keyboardLayoutButton
                    onCheckedChanged: { Config.options.waffles.bar.keyboardLayoutButton = checked; }
                }
                ConfigTextArea {
                    id: waffleKeyboardLayoutsField
                    Layout.fillWidth: true
                    buttonIcon: "keyboard"
                    text: Translation.tr("Keyboard layout codes")
                    description: Translation.tr("Comma-separated list of XKB layout codes offered by the bar button")
                    placeholderText: Translation.tr("e.g., us,ru")
                    Component.onCompleted: value = Config.options.waffles.bar.keyboardLayouts
                    onValueChanged: waffleKeyboardLayoutsDebounce.restart()
                    ConfigBinding {
                        target: waffleKeyboardLayoutsField
                        property: "value"
                        value: Config.options.waffles.bar.keyboardLayouts
                    }

                    Timer {
                        id: waffleKeyboardLayoutsDebounce
                        interval: 1000
                        repeat: false
                        onTriggered: {
                            const list = waffleKeyboardLayoutsField.value;
                            // Opening the page seeds the field from the config, so
                            // an unchanged value must not be written back: the
                            // bar button may have reordered the layout since.
                            if (list === Config.options.waffles.bar.keyboardLayouts) return;
                            Config.options.waffles.bar.keyboardLayouts = list;
                            Config.options.hyprland.input.kbLayout = list;
                            if (WM.compositor === "hyprland") {
                                HyprlandConfig.set("input:kb_layout", list);
                            }
                        }
                    }
                }
            }
        }
        ContentSection {
            shape: MaterialShape.Shape.Puffy
            icon: "tooltip"; title: Translation.tr("Tooltips")
            GroupedList {
                ConfigSwitch {
                    buttonIcon: "visibility"; text: Translation.tr("Enable")
                    checked: barOptions.tooltips.enable
                    onCheckedChanged: { barOptions.tooltips.enable = checked; }
                }
                ConfigSwitch {
                    buttonIcon: "ads_click"; text: Translation.tr("Click to show")
                    checked: barOptions.tooltips.clickToShow
                    onCheckedChanged: { barOptions.tooltips.clickToShow = checked; }
                    enabled: barOptions.tooltips.enable
                }
                ConfigSelectionArray {
                    text: Translation.tr("Style")
                    icon: "tooltip"
                    enabled: barOptions.tooltips.enable
                    currentValue: barOptions.tooltips.style
                    onSelected: newValue => { barOptions.tooltips.style = newValue }
                    options: [
                        { displayName: Translation.tr("Default"), icon: "tooltip", value: "default" },
                        { displayName: Translation.tr("Morph"), icon: "join_inner", value: "morph" }
                    ]
                }
            }
        }

        ContentSection {
            icon: "splitscreen_add"
            shape: MaterialShape.Shape.Cookie6Sided
            title: Translation.tr("Bar layout")
            hint: Translation.tr("Right-click a widget to open its settings (not every widget has settings here)")
            hintIcon: "info"
            Layout.fillWidth: true

            GroupedList {
                Layout.fillWidth: true
                ConfigSelectionArray {
                    text: Translation.tr("Layout")
                    icon: "view_column"
                    currentValue: page.currentBarLayoutPreset()
                    options: page.barLayoutPresets.map(p => ({
                        displayName: p.displayName, icon: p.icon, value: p.value
                    }))
                    onSelected: newValue => page.applyBarLayoutPreset(newValue)
                }
            }

            GroupedList {
                LayoutSection {
                    sectionTitle: barOptions.vertical ? Translation.tr("Top") : Translation.tr("Left")
                    layout: barOptions.layouts.leftLayout
                    availableWidgets: page.availableFor("left")
                    getWidgetName: page.getWidgetName
                    onUpdate: list => barOptions.layouts.leftLayout = list
                    onWidgetContextRequested: id => page.openWidgetSettings(id)
                }

                LayoutSection {
                    sectionTitle: Translation.tr("Center")
                    layout: barOptions.layouts.middleLayout
                    availableWidgets: page.availableFor("middle")
                    getWidgetName: page.getWidgetName
                    onUpdate: list => barOptions.layouts.middleLayout = list
                    onWidgetContextRequested: id => page.openWidgetSettings(id)
                }

                LayoutSection {
                    sectionTitle: barOptions.vertical ? Translation.tr("Bottom") : Translation.tr("Right")
                    layout: barOptions.layouts.rightLayout
                    availableWidgets: page.availableFor("right")
                    getWidgetName: page.getWidgetName
                    onUpdate: list => barOptions.layouts.rightLayout = list
                    onWidgetContextRequested: id => page.openWidgetSettings(id)
                }
            }
        }
    }
}
