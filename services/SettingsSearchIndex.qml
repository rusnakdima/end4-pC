pragma Singleton

import QtQuick
import Quickshell
import qs.services
import qs.modules.common.functions
import "../modules/common/functions/KeybindLabels.js" as KeybindLabels

/*
 * Search over the authoritative SettingsOptionCatalog. Pages are ranked by
 * name, options by label and config path. The result shape is shared by the
 * launcher and the in-Settings search pane.
 */
Singleton {
    id: root

    // Extra search words for pages whose visible title does not contain the
    // terms people actually type ("wireless", "pair", ...).
    readonly property var pageKeywords: ({
        wifi: ["network", "wireless", "wifi"],
        bluetooth: ["bluetooth", "pair"]
    })

    property var entriesByPage: SettingsOptionCatalog.entries.reduce((acc, entry) => {
        const id = String(entry.pageId ?? "");
        if (!acc[id]) acc[id] = [];
        acc[id].push(entry);
        return acc;
    }, {})

    // Keybinds are not Config options, so they are indexed from the live
    // services the Keyboard page renders. `includeKeybinds` is opt-in: only
    // the Settings pane asks for them; the shell-wide launcher does not.
    function keybindEntries() {
        const entries = [];
        for (const item of (ManagedKeybinds.editableEntries ?? [])) {
            entries.push({ label: KeybindLabels.managed(item), combo: item?.combo ?? "" });
        }
        for (const item of (HyprlandKeybinds.shellActions ?? [])) {
            entries.push({ label: KeybindLabels.shell(item), combo: (item?.combos ?? []).join(" ") });
        }
        for (const group of (HyprlandKeybinds.otherSections ?? [])) {
            for (const bind of (group?.binds ?? [])) {
                const combo = HyprlandKeybinds.comboOf(bind);
                entries.push({ label: KeybindLabels.other(bind, combo), combo: combo });
            }
        }
        return entries;
    }

    function search(query, limit, includeKeybinds) {
        const tokens = String(query ?? "").toLowerCase().trim().split(/\s+/).filter(t => t.length > 0);
        if (tokens.length === 0) return [];

        const results = [];
        for (const page of SettingsPages.pages) {
            const pageName = page.name.toLowerCase();
            const pageScore = root.scoreText(pageName, tokens);
            if (pageScore > 0) {
                results.push({
                    pageId: page.id, pageName: page.name, icon: page.icon,
                    kind: "page", section: "", label: page.name, score: pageScore + 50,
                    path: "", control: null
                });
            }
            for (const entry of (root.entriesByPage[page.id] ?? [])) {
                const label = Translation.tr(entry.label);
                const rawLabel = String(entry.label ?? "");
                const section = Translation.tr(entry.section);
                const path = String(entry.path ?? "");
                const keywords = (root.pageKeywords[page.id] ?? []).join(" ");
                const haystack = (label + " " + rawLabel + " " + section + " "
                    + pageName + " " + keywords + " " + path + " "
                    + path.replace(/\./g, " ")).toLowerCase();
                if (!tokens.every(t => haystack.includes(t))) continue;

                const labelScore = Math.max(
                    root.scoreText(label.toLowerCase(), tokens),
                    root.scoreText(rawLabel.toLowerCase(), tokens)
                );
                let score = labelScore + (entry.kind === "section" ? 10 : 0);
                const queryText = tokens.join(" ");
                if (path) {
                    if (path.toLowerCase() === queryText)
                        score = Math.max(score, 200);
                    else if (path.toLowerCase().endsWith(queryText)) score += 15;
                }
                results.push({
                    pageId: page.id, pageName: page.name, icon: entry.icon ?? page.icon,
                    kind: entry.kind ?? "option", section: section, label: label,
                    rawLabel: rawLabel, rawSection: entry.section ?? "",
                    subsection: Translation.tr(entry.subsection ?? ""),
                    rawSubsection: entry.subsection ?? "",
                    path: path, control: SettingsOptionCatalog.controlFor(entry),
                    score: score
                });
            }
        }

        if (includeKeybinds === true) {
            const keyboardPage = SettingsPages.byId("keyboard");
            const pageName = keyboardPage?.name ?? "Keyboard";
            const section = Translation.tr("Keybinds");
            const haystackPageName = pageName.toLowerCase();
            for (const entry of root.keybindEntries()) {
                const label = entry.label;
                const combo = entry.combo ?? "";
                const haystack = (label + " " + combo + " " + section + " " + haystackPageName).toLowerCase();
                if (!tokens.every(t => haystack.includes(t))) continue;
                const score = Math.max(
                    root.scoreText(label.toLowerCase(), tokens),
                    root.scoreText(combo.toLowerCase(), tokens)
                );
                results.push({
                    pageId: "keyboard", pageName: pageName, icon: "keyboard",
                    kind: "keybind", section: section, label: label, rawLabel: label,
                    subsection: "", rawSubsection: "", path: "", control: null, score: score
                });
            }
        }

        results.sort((a, b) => b.score - a.score);
        return results.slice(0, limit);
    }

    function scoreText(text, tokens) {
        let score = 0;
        for (const token of tokens) {
            const at = text.indexOf(token);
            if (at < 0) continue;
            if (text === token) score += 100;
            else if (at === 0) score += 60;
            else if (text[at - 1] === " ") score += 40;
            else score += 20;
        }
        return score;
    }
}
