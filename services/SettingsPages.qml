pragma Singleton

import QtQuick
import Quickshell
import qs.services

Singleton {
    id: root

    readonly property string pagesDir: "modules/ii/settings/pages/"

    // Kept for the legacy shells and their tests. The new sidebar uses
    // `groups` / `group` instead, but every page still carries a category.
    readonly property var categories: [
        "Network & internet",
        "Connected devices",
        "Personalization",
        "System",
        "About"
    ]

    // Sidebar sections, in the order macOS shows them. A group can hold a
    // top-level pane plus drill-down children (`parentId`).
    // Group order is the nav order: each nav section owns one contiguous run
    // (Account, Connectivity, Display & Appearance, Desktop & Dock, System,
    // About). Keeping the runs contiguous lets the sidebar render one flat,
    // predictable list without relying on per-page ordering hacks.
    readonly property var groups: [
        "profile",
        "config-backups",
        "connectivity",
        "network",
        "appearance",
        "displays",
        "shell-dock",
        "spotlight",
        "desktop",
        "advanced",
        "general",
        "system",
        "keyboard",
        "about"
    ]

    readonly property var pages: {
        const list = [
            { id: "profile", category: "About",          group: "profile",         order: 1,  summary: "Account and presets", name: Translation.tr("Profile"),          icon: "person",              file: "Profile.qml" },
            { id: "network", category: "Network & internet", group: "network",      order: 2,  summary: "Connections and devices", name: Translation.tr("Network & internet"), icon: "router",              file: "NetworkConfig.qml" },
            { id: "sound", category: "System",            group: "general",         order: 3,  summary: "Output and input",     name: Translation.tr("Sound"),            icon: "volume_up",           file: "SoundConfig.qml" },
            { id: "notifications", category: "System",    group: "general",         order: 4,  summary: "Alerts and badges",    name: Translation.tr("Notifications"),   icon: "notifications",       file: "NotificationsConfig.qml" },
            { id: "menu-bar", category: "Personalization", group: "shell-dock",     order: 5,  summary: "Top bar and clock",    name: Translation.tr("Menu Bar"),        icon: "menu",                file: "MenuBarConfig.qml" },
            { id: "control-center", category: "Personalization", group: "shell-dock", order: 6, summary: "Quick toggles",       name: Translation.tr("Control Center"), icon: "dashboard_customize", file: "ControlCenterConfig.qml" },
            { id: "spotlight", category: "System",        group: "spotlight",       order: 7,  summary: "Search and clipboard", name: Translation.tr("Spotlight"),       icon: "search",              file: "SpotlightConfig.qml" },
            { id: "config-backups", category: "System",   group: "config-backups",  order: 8,  summary: "Backup and restore",  name: Translation.tr("Config & Backups"), icon: "settings_backup_restore", file: "ConfigBackupsConfig.qml" },

            { id: "quick", category: "Personalization",  group: "shell-dock",      order: 10, name: Translation.tr("Quick"),      icon: "instant_mix",    file: "QuickConfig.qml" },
            { id: "appearance", category: "Personalization", group: "appearance",   order: 11, name: Translation.tr("Appearance"), icon: "palette",        file: "AppearanceConfig.qml" },
            { id: "desktop", category: "Personalization", group: "desktop",         order: 12, name: Translation.tr("Desktop"),    icon: "texture",        file: "BackgroundConfig.qml" },
            { id: "bar", category: "Personalization",     group: "shell-dock",      order: 13, name: Translation.tr("Bar"),        icon: "toast",          iconRotation: 180, file: "BarConfig.qml" },
            { id: "interface", category: "Personalization", group: "appearance",    order: 14, name: Translation.tr("Interface"),  icon: "bottom_app_bar", file: "InterfaceConfig.qml" },
            { id: "dock", category: "Personalization",      group: "shell-dock",     order: 15, name: Translation.tr("Dock"), icon: "dock_to_bottom", file: "DockConfig.qml" },
            { id: "lock", category: "Personalization",      group: "shell-dock",     order: 16, name: Translation.tr("Lock"), icon: "lock", file: "LockConfig.qml" },
            { id: "tools", category: "System",            group: "advanced",        order: 16, name: Translation.tr("Tools"),      icon: "construction",   file: "ToolsConfig.qml" },
            { id: "advanced-paste", category: "System",   group: "spotlight",       order: 17, name: Translation.tr("Advanced Paste"), icon: "content_paste_go", file: "AdvancedPasteConfig.qml" },
            { id: "general", category: "System",          group: "general",         order: 18, name: Translation.tr("General"),    icon: "browse",         file: "GeneralConfig.qml" },
        { id: "language-region", category: "System", group: "general", order: 9, summary: "Language & region", name: Translation.tr("Language & region"), icon: "language", file: "LanguageRegionConfig.qml", keywords: "language region locale translation" },
        { id: "privacy-security", category: "System", group: "general", order: 9, summary: "Privacy & security", name: Translation.tr("Privacy & security"), icon: "shield", file: "PrivacySecurityConfig.qml", keywords: "privacy security policies permissions" },
        { id: "accessibility", category: "System", group: "general", order: 9, summary: "Accessibility", name: Translation.tr("Accessibility"), icon: "accessibility", file: "AccessibilityConfig.qml", keywords: "accessibility on screen display osd" },
        { id: "date-time", category: "System", group: "general", order: 7, summary: "Date, time and clock formats", name: Translation.tr("Date & time"), icon: "schedule", file: "DateTimeConfig.qml", keywords: "clock calendar timezone format hyprlock" },
        { id: "battery", category: "System", group: "general", order: 8, summary: "Charge, health and battery information", name: Translation.tr("Battery"), icon: "battery_android_full", file: "BatteryConfig.qml", keywords: "battery charge health cycles remaining rate upower" },
        { id: "power-battery", category: "System", group: "general", order: 8, summary: "Battery, power and suspend", name: Translation.tr("Power & battery"), icon: "power", file: "PowerBatteryConfig.qml", keywords: "battery charging suspend power profile earbang" },
            { id: "default-apps", category: "System",     group: "system",          order: 19, name: Translation.tr("Default apps"), icon: "apps",        file: "DefaultAppsConfig.qml" },
            { id: "keyboard", category: "System",         group: "keyboard",        order: 20, name: Translation.tr("Keyboard"),   icon: "keyboard",       file: "KeyboardConfig.qml" },
            { id: "wifi", category: "Network & internet", group: "connectivity",    order: 21, parentId: "network", primary: true, name: Translation.tr("Wi-Fi"),     icon: "wifi",           file: "WifiConfig.qml" },
            { id: "bluetooth", category: "Connected devices", group: "connectivity", order: 22, parentId: "network", name: Translation.tr("Bluetooth"), icon: "bluetooth",      file: "BluetoothConfig.qml" },
            { id: "hotspot", category: "Network & internet", group: "connectivity", order: 23, parentId: "network", name: Translation.tr("Hotspot (AP)"), icon: "wifi_tethering", file: "HotspotConfig.qml" },
            { id: "services", category: "System",         group: "system",          order: 23, name: Translation.tr("AI & services"),   icon: "smart_toy",     file: "ServicesConfig.qml" },
            { id: "tasks", category: "System",            group: "system",          order: 33, summary: "Task lists and cloud sync", name: Translation.tr("Tasks & Sync"), icon: "task_alt", file: "TasksConfig.qml", keywords: "tasks todo sync google mongodb" },
            { id: "vnc", category: "Connected devices",   group: "connectivity",    order: 24, parentId: "network", name: Translation.tr("VNC"),        icon: "screen_share",   file: "VncConfig.qml" },
            { id: "cast", category: "Connected devices",  group: "connectivity",    order: 25, parentId: "network", name: Translation.tr("Cast"),       icon: "cast",           file: "CastConfig.qml" },
        ];
        if (WM.compositor === "hyprland") {
            // The Hyprland pane used to be one scrolling page; it is split
            // by topic so the rail carries the groups as separate tabs.
            list.push({ id: "hyprland-displays", category: "System", group: "displays", order: 26, name: Translation.tr("Displays"), icon: "monitor", file: "HyprlandDisplays.qml" });
            list.push({ id: "projection", category: "Connected devices", group: "connectivity", order: 27, parentId: "network", name: Translation.tr("Projection"), icon: "desktop_windows", file: "ProjectionConfig.qml" });
            list.push({ id: "hyprland-layout", category: "System", group: "system", order: 28, name: Translation.tr("Layout"), icon: "auto_awesome_mosaic", file: "HyprlandLayout.qml" });
            list.push({ id: "hyprland-input", category: "System", group: "keyboard", order: 29, name: Translation.tr("Input"), icon: "trackpad_input", file: "HyprlandInput.qml" });
            list.push({ id: "hyprland-decoration", category: "System", group: "appearance", order: 30, name: Translation.tr("Decoration"), icon: "deblur", file: "HyprlandDecoration.qml" });
            list.push({ id: "hyprland-behaviour", category: "System", group: "system", order: 31, name: Translation.tr("Behaviour"), icon: "tune", file: "HyprlandBehaviour.qml" });
            list.push({ id: "hyprland-startup", category: "System", group: "general", order: 32, name: Translation.tr("Startup"), icon: "app_registration", file: "HyprlandStartup.qml" });
        }
        if (WM.compositor === "niri") {
            // Same split as Hyprland, minus the tabs niri does not have.
            list.push({ id: "niri-displays", category: "System", group: "displays", order: 26, name: Translation.tr("Displays"), icon: "monitor", file: "NiriDisplays.qml" });
            list.push({ id: "niri-layout", category: "System", group: "system", order: 28, name: Translation.tr("Layout"), icon: "auto_awesome_mosaic", file: "NiriLayout.qml" });
            list.push({ id: "niri-input", category: "System", group: "keyboard", order: 29, name: Translation.tr("Input"), icon: "trackpad_input", file: "NiriInput.qml" });
            list.push({ id: "niri-decoration", category: "System", group: "appearance", order: 30, name: Translation.tr("Decoration"), icon: "deblur", file: "NiriDecoration.qml" });
        }
        list.push({ id: "all-settings", category: "System", group: "general", order: 19, summary: "Advanced config options", name: Translation.tr("All settings"), icon: "tune", file: "AllSettingsConfig.qml" });
        list.push({ id: "about", category: "About", group: "about", order: 99, name: Translation.tr("About"), icon: "info", file: "About.qml" });
        return list.map(page => Object.assign({}, page, {
            summary: page.summary ?? "",
            parentId: page.parentId ?? "",
            component: Qt.resolvedUrl("../" + root.pagesDir + page.file),
            path: root.pagesDir + page.file
        }));
    }

    function byId(id) {
        return root.pages.find(page => page.id === id) ?? null;
    }

    // A page without a category is not an error: it belongs in System until
    // its own entry is updated. New-style rails must never crash on it.
    // A category declares one primary entry point (Wi-Fi for Network &
    // internet); the legacy landing page stays registered and deep-linkable
    // via byId() but is not duplicated in the categories rail.
    function pagesInCategory(name) {
        const pages = root.pages.filter(page => (page.category ?? "System") === name);
        const primary = pages.filter(page => page.primary === true);
        return primary.length > 0 ? primary : pages;
    }

    function pagesInGroup(group) {
        return root.pages.filter(page => (page.group ?? "system") === group)
            .sort((a, b) => (a.order ?? 999) - (b.order ?? 999));
    }

    function childrenOf(id) {
        return root.pages.filter(page => (page.parentId ?? "") === id)
            .sort((a, b) => (a.order ?? 999) - (b.order ?? 999));
    }
}
