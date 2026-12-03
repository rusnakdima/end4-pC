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

    /**
     * The sidebar's tree view of the same hits search() gives the launcher.
     * Hits are grouped topic -> page -> child page -> section -> subsection ->
     * option/keybind. The original hit objects are attached to the leaves so
     * both surfaces deep-link through exactly the same result shape.
     */
    function searchTree(query, limit, includeKeybinds) {
        const hits = root.search(query, limit, includeKeybinds);
        if (hits.length === 0) return [];

        const tokens = String(query ?? "").toLowerCase().trim().split(/\s+/).filter(t => t.length > 0);
        const pagesById = {};
        for (const page of SettingsPages.pages) pagesById[page.id] = page;

        // The sidebar used to find pages by summary/keywords as well as name.
        // Add those page hits here instead of changing search(), whose flat
        // output and ranking are shared with the launcher.
        const allHits = hits.slice();
        for (const page of SettingsPages.pages) {
            if (allHits.some(hit => hit.kind === "page" && hit.pageId === page.id)) continue;
            const metadata = [page.summary ?? "", page.keywords ?? "", page.category ?? ""]
                .join(" ").toLowerCase();
            const score = root.scoreText(metadata, tokens);
            if (score === 0) continue;
            allHits.push({
                pageId: page.id, pageName: page.name, icon: page.icon,
                kind: "page", section: "", label: page.name, score: score,
                path: "", control: null
            });
        }

        // Group -> nav topic. Kept in the shared service so the tree and the
        // sidebar use one hierarchy; test_settings_audit_fixes.py pins the
        // sidebar's navSections against these groups.
        const topicByGroup = {
            profile: "account", "config-backups": "account",
            connectivity: "connectivity", network: "connectivity",
            appearance: "appearance", displays: "appearance",
            "shell-dock": "shell-dock", spotlight: "shell-dock",
            desktop: "desktop", advanced: "system", general: "system",
            system: "system", keyboard: "system", about: "about"
        };
        const topicTitles = {
            account: "Account", connectivity: "Connectivity",
            appearance: "Display & Appearance", "shell-dock": "Shell & Dock",
            desktop: "Wallpaper", system: "System", about: "About"
        };
        const makeNode = (nodeId, kind, label, pageId, depth, section, result) => ({
            nodeId: nodeId, kind: kind, label: label, pageId: pageId,
            depth: depth, section: section ?? "", result: result ?? null, children: []
        });

        const roots = [];
        const topics = {};
        for (const hit of allHits) {
            const page = pagesById[hit.pageId] ?? { id: hit.pageId, group: "system" };
            const parent = page.parentId ? pagesById[page.parentId] : null;
            const topicId = topicByGroup[(parent ?? page).group ?? ""] ?? "system";
            let topic = topics[topicId];
            if (!topic) {
                topic = makeNode("topic:" + topicId, "topic",
                    Translation.tr(topicTitles[topicId] ?? topicId), "", 0, "", null);
                topics[topicId] = topic;
                roots.push(topic);
            }

            const topId = parent ? parent.id : page.id;
            let pageNode = topic.children.find(node => node.nodeId === "page:" + topId);
            if (!pageNode) {
                pageNode = makeNode("page:" + topId, "page", (parent ?? page).name ?? topId,
                    topId, 1, "", null);
                topic.children.push(pageNode);
            }
            let owner = pageNode;
            if (parent) {
                let childNode = pageNode.children.find(node => node.kind === "page" && node.pageId === page.id);
                if (!childNode) {
                    childNode = makeNode("child:" + page.id, "page", page.name ?? page.id,
                        page.id, 2, "", null);
                    pageNode.children.push(childNode);
                }
                owner = childNode;
            }

            if (hit.kind === "page") {
                owner.result = hit;
                continue;
            }

            const rawSection = hit.rawSection ?? "";
            let sectionNode = owner.children.find(node => node.kind === "section" && node.section === rawSection);
            if (!sectionNode) {
                sectionNode = makeNode("section:" + hit.pageId + ":" + rawSection, "section",
                    hit.section ?? rawSection, hit.pageId, owner.depth + 1, rawSection, null);
                owner.children.push(sectionNode);
            }
            let parentNode = sectionNode;
            const rawSubsection = hit.rawSubsection ?? "";
            if (rawSubsection) {
                parentNode = sectionNode.children.find(node => node.kind === "subsection" && node.section === rawSubsection);
                if (!parentNode) {
                    parentNode = makeNode("subsection:" + hit.pageId + ":" + rawSubsection,
                        "subsection", hit.subsection ?? rawSubsection, hit.pageId,
                        sectionNode.depth + 1, rawSubsection, null);
                    sectionNode.children.push(parentNode);
                }
            }
            parentNode.children.push(makeNode(
                hit.kind + ":" + hit.pageId + ":" + (hit.rawLabel ?? hit.label),
                hit.kind, hit.label, hit.pageId, parentNode.depth + 1, rawSection, hit));
        }
        return roots;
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
