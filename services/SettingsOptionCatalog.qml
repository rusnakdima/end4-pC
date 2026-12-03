pragma Singleton

import QtQuick
import Quickshell
import qs.services
import qs.modules.ii.settings

/*
 * Hand-written logic over the generated option inventory. This is the one
 * place that decides which control backs a search hit, so the launcher and the
 * in-Settings pane cannot drift apart.
 */
Singleton {
    id: root

    // Test-only diagnostic kept in a plain JS object. search() evaluates
    // inside QML bindings (searchTree/tabResults), so writing a QML property
    // here would re-invalidate those bindings and freeze both search surfaces.
    property var controlBuildStats: ({ builds: 0 })

    readonly property var entries: SettingsOptionCatalogData.entries
    readonly property var dashboardPageIds: SettingsOptionCatalogData.dashboardPageIds

    readonly property var dashboardCatalog: DashboardSettingsCatalog {}

    function byPage(pageId) {
        const id = String(pageId ?? "");
        return root.entries.filter(entry => entry.pageId === id);
    }

    function pageIdFor(name) {
        return root.dashboardPageIds[String(name ?? "")] ?? "all";
    }

    // Prefer the curated quick-controls lookup, then dashboard cards, then a
    // plain Config.options accessor for catalog entries that carry metadata.
    function controlFor(entry) {
        if (!entry) return null;
        root.controlBuildStats.builds++;
        const quick = SettingsQuickControls.find(
            entry.pageId, entry.section, entry.subsection, entry.label);
        if (quick) return quick;

        if (entry.controlKey) {
            const dashboard = root.dashboardCatalog.controlFor(entry.controlKey);
            if (dashboard) return dashboard;
        }

        const path = String(entry.path ?? "");
        if (!path || path.includes(":") || !entry.type) return null;
        const access = SettingsQuickControls.optionAccessors(path);
        const from = entry.from ?? 0;
        const to = entry.to ?? 100;
        switch (entry.type) {
        case "switch":
            return SettingsQuickControls.toggle(access.get, access.set);
        case "spin":
            return SettingsQuickControls.spin(access.get, access.set, from, to, 1);
        case "slider":
            return SettingsQuickControls.optionSlider(path, from, to);
        case "select":
            return {
                type: "select", get: access.get, set: access.set,
                options: (entry.options ?? []).map(value => ({
                    displayName: value, icon: "", value: value
                }))
            };
        case "text":
            return { type: "text", get: access.get, set: access.set };
        default:
            return null;
        }
    }
}
