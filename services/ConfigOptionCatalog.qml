pragma Singleton

import QtQuick
import Quickshell

/*
 * Metadata for the advanced "All settings" pane. Every path here is a live
 * Config option that has no control in one of the canonical panes. Paths are
 * also the deduplication contract: a key must exist in exactly one pane.
 */
Singleton {
    id: root

    // Internal/derived options are never rendered as user controls.
    readonly property var hiddenPaths: [
        "blockWrites",
        "readWriteDelay",
        "nextId"
    ]

    readonly property var sections: [
        {
            title: "Window switching",
            options: [
                { path: "windowSwitcher.enable", label: "Enable window switcher", type: "switch", icon: "swap_horiz" },
                { path: "windowSwitcher.cardWidth", label: "Card width", type: "spin", icon: "dashboard_customize", from: 200, to: 800 },
                { path: "windowSwitcher.scope", label: "Window scope", type: "select", icon: "apps", options: ["all", "monitor", "workspace"] },
                { path: "windowSwitcher.viewMode", label: "View mode", type: "select", icon: "grid_view", options: ["list", "grid"] },
                { path: "windowSwitcher.gridColumns", label: "Grid columns", type: "spin", icon: "grid_view", from: 0, to: 8 },
                { path: "windowSwitcher.workspaceScope", label: "Workspace scope", type: "select", icon: "steppers", options: ["monitor", "all"] },
                { path: "windowSwitcher.workspacesPerMonitor", label: "Workspaces per monitor", type: "spin", icon: "steppers", from: 1, to: 20 },
                { path: "overviewWindows.enable", label: "Overview Windows", type: "switch", icon: "open_in_full" }
            ]
        },
        {
            title: "On-screen keyboard",
            options: [
                { path: "osk.layout", label: "Keyboard layout", type: "text", icon: "keyboard" },
                { path: "osk.pinnedOnStartup", label: "Pin on startup", type: "switch", icon: "keyboard_alt" }
            ]
        },
        {
            title: "Bar auto-hide",
            options: [
                { path: "bar.autoHide.hoverRegionWidth", label: "Hover region width", type: "spin", icon: "mouse", from: 1, to: 40 },
                { path: "bar.autoHide.showWhenPressingSuper.enable", label: "Show while Super is held", type: "switch", icon: "toggle_on" },
                { path: "bar.autoHide.showWhenPressingSuper.delay", label: "Show delay (ms)", type: "spin", icon: "speed", from: 0, to: 1000 }
            ]
        },
        {
            title: "Overlay settings",
            options: [
                { path: "overlay.clickthroughOpacity", label: "Click-through opacity", type: "slider", icon: "opacity", from: 0, to: 1, stepSize: 0.05 }
            ]
        },
        {
            title: "Night light",
            options: [
                { path: "light.night.automatic", label: "Automatic schedule", type: "switch", icon: "schedule" },
                { path: "light.night.from", label: "From (HH:mm)", type: "text", icon: "schedule" },
                { path: "light.night.to", label: "To (HH:mm)", type: "text", icon: "schedule" },
                { path: "light.night.colorTemperature", label: "Colour temperature", type: "spin", icon: "widgets", from: 1000, to: 12000 }
            ]
        }
    ]

    // Declared defaults from Config.qml, used only for the explicit bulk
    // reset in the advanced pane.
    readonly property var defaults: ({
        "windowSwitcher.enable": true,
        "windowSwitcher.cardWidth": 400,
        "windowSwitcher.scope": "all",
        "windowSwitcher.viewMode": "list",
        "windowSwitcher.gridColumns": 0,
        "windowSwitcher.workspaceScope": "monitor",
        "windowSwitcher.workspacesPerMonitor": 10,
        "overviewWindows.enable": true,
        "osk.layout": "qwerty_full",
        "osk.pinnedOnStartup": false,
        "bar.autoHide.hoverRegionWidth": 2,
        "bar.autoHide.showWhenPressingSuper.enable": true,
        "bar.autoHide.showWhenPressingSuper.delay": 140,
        "overlay.clickthroughOpacity": 0.8,
        "light.night.automatic": true,
        "light.night.from": "19:00",
        "light.night.to": "06:30",
        "light.night.colorTemperature": 5000
    })

    readonly property var paths: {
        const all = [];
        for (const section of root.sections) {
            for (const option of section.options) all.push(option.path);
        }
        return all;
    }
}
