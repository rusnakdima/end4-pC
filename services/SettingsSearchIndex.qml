pragma Singleton

import QtQuick
import Quickshell
import qs.services
import qs.modules.common.functions
import "../modules/common/functions/KeybindLabels.js" as KeybindLabels

/*
 * Search over the authoritative SettingsOptionCatalog. Pages are ranked by
 * name, then by category/topic/summary words, options by visible
 * label/section words, and collapsible blocks by their section title (the
 * catalog carries a kind:"section" entry per block). Config paths stay
 * available as navigation metadata but are never searched.
 */
Singleton {
    id: root

    // Extra search words for pages whose visible title does not contain the
    // terms people actually type ("wireless", "pair", ...).
    readonly property var pageKeywords: ({
        wifi: ["network", "wireless", "wifi"],
        bluetooth: ["bluetooth", "pair"]
    })

    // Sidebar topic titles by page group, mirroring navSections in
    // SettingsSidebarPane.qml — the one place the rail groups are named.
    // Searching a topic word ("Connectivity", "Wallpaper") finds its pages.
    readonly property var topicByGroup: ({
        profile: "Account", "config-backups": "Account",
        connectivity: "Connectivity", network: "Connectivity",
        appearance: "Display & Appearance", displays: "Display & Appearance",
        "shell-dock": "Shell & Dock", spotlight: "Shell & Dock",
        desktop: "Wallpaper",
        advanced: "System", general: "System", system: "System", keyboard: "System",
        about: "About"
    })

    // Every word that can name a page besides its title: its Categories-style
    // category, its sidebar topic, its group, summary and keywords. This is
    // page-level vocabulary only — it never makes every option of a page
    // match a category query.
    function pageSearchWords(page) {
        const parent = page.parentId ? SettingsPages.byId(page.parentId) : null;
        const topic = root.topicByGroup[page.group ?? ""]
            ?? (parent ? root.topicByGroup[parent.group ?? ""] : "");
        return [page.category ?? "", topic,
                page.group ?? "", (page.group ?? "").replace(/-/g, " "),
                page.summary ?? "", page.keywords ?? ""]
            .join(" ").toLowerCase();
    }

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

    function search(query, limit, includeKeybinds, withControls = true) {
        const tokens = String(query ?? "").toLowerCase().trim().split(/\s+/).filter(t => t.length > 0);
        if (tokens.length === 0) return [];

        const results = [];
        for (const page of SettingsPages.pages) {
            const pageName = page.name.toLowerCase();
            const nameScore = root.scoreText(pageName, tokens);
            const metaScore = root.scoreText(root.pageSearchWords(page), tokens);
            const pageScore = Math.max(nameScore > 0 ? nameScore + 50 : 0,
                                       metaScore > 0 ? metaScore + 30 : 0);
            if (pageScore > 0) {
                results.push({
                    pageId: page.id, pageName: page.name, icon: page.icon,
                    kind: "page", section: "", label: page.name, rawLabel: page.name,
                    score: pageScore,
                    path: "", control: null
                });
            }
            for (const entry of (root.entriesByPage[page.id] ?? [])) {
                const label = Translation.tr(entry.label);
                const rawLabel = String(entry.label ?? "");
                const section = Translation.tr(entry.section);
                const subsection = Translation.tr(entry.subsection ?? "");
                const path = String(entry.path ?? "");
                const keywords = (root.pageKeywords[page.id] ?? []).join(" ");
                const haystack = (String(entry.searchTerms ?? "") + " " + label + " "
                    + rawLabel + " " + section + " " + subsection + " "
                    + pageName + " " + keywords).toLowerCase();
                if (!tokens.every(t => haystack.includes(t))) continue;

                const labelScore = Math.max(
                    root.scoreText(label.toLowerCase(), tokens),
                    root.scoreText(rawLabel.toLowerCase(), tokens)
                );
                // A section hit is the block itself: its label is the section
                // title, so it outranks the options that only matched through
                // the section words in their haystack.
                const score = labelScore + (entry.kind === "section" ? 10 : 0);
                results.push({
                    pageId: page.id, pageName: page.name, icon: entry.icon ? entry.icon : page.icon,
                    kind: entry.kind ?? "option", section: section, label: label,
                    rawLabel: rawLabel, rawSection: entry.section ?? "",
                    subsection: subsection,
                    rawSubsection: entry.subsection ?? "",
                    path: path, entry: entry,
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
        // Controls create live widgets; build them only for the hits that
        // survive the limit instead of for every matching catalog entry.
        const limited = results.slice(0, limit);
        for (const result of limited) {
            const entry = result.entry;
            delete result.entry;
            result.control = entry && withControls !== false
                ? SettingsOptionCatalog.controlFor(entry) : null;
        }
        return limited;
    }

    /**
     * The sidebar's tree view of the same hits search() gives the launcher.
     * Hits are grouped page -> section -> option/keybind. The original hit
     * objects are attached to the page node (page hits), the section node
     * (section hits) or the leaves (option/keybind hits) so both surfaces
     * deep-link through exactly the same result shape. Page hits already
     * include category/topic/summary matches — search() owns that now, so
     * the tree adds no hits of its own.
     */
    function searchTree(query, limit, includeKeybinds) {
        const allHits = root.search(query, limit, includeKeybinds, false);

        const pagesById = {};
        for (const page of SettingsPages.pages) pagesById[page.id] = page;

        if (allHits.length === 0) return [];

        // Three levels only: page -> section -> option/keybind. Child pages
        // are their own page rows labelled "Parent › Child"; subsections are
        // folded into the section label instead of adding a fourth level.
        const makeNode = (nodeId, kind, label, pageId, depth, section, result) => ({
            nodeId: nodeId, kind: kind, label: label, pageId: pageId,
            depth: depth, section: section ?? "", result: result ?? null, children: []
        });

        const roots = [];
        for (const hit of allHits) {
            const page = pagesById[hit.pageId] ?? { id: hit.pageId, name: hit.pageName ?? hit.pageId };
            const parent = page.parentId ? pagesById[page.parentId] : null;
            const pageId = "page:" + page.id;
            let pageNode = roots.find(node => node.nodeId === pageId);
            if (!pageNode) {
                pageNode = makeNode(pageId, "page",
                    parent ? parent.name + " › " + page.name : page.name,
                    page.id, 0, "", null);
                roots.push(pageNode);
            }

            if (hit.kind === "page") {
                pageNode.result = hit;
                continue;
            }

            const rawSection = String(hit.rawSection ?? hit.section ?? "");
            const rawSubsection = String(hit.rawSubsection ?? "");
            const sectionId = "section:" + hit.pageId + ":" + rawSection
                + (rawSubsection ? ":" + rawSubsection : "");
            let sectionNode = pageNode.children.find(node => node.nodeId === sectionId);
            if (!sectionNode) {
                sectionNode = makeNode(sectionId, "section",
                    (hit.section ?? rawSection) + (hit.subsection ? " › " + hit.subsection : ""),
                    hit.pageId, 1, rawSection, null);
                pageNode.children.push(sectionNode);
            }
            if (hit.kind === "section") {
                // The section hit is the block itself, not an option inside
                // it: attach it to the section node (like a page hit on the
                // page node) instead of duplicating it as a leaf below.
                sectionNode.result = hit;
                continue;
            }
            sectionNode.children.push(makeNode(
                hit.kind + ":" + hit.pageId + ":" + (hit.rawLabel ?? hit.label),
                hit.kind, hit.label, hit.pageId, 2, rawSection, hit));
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
