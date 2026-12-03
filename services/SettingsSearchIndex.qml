pragma Singleton

import QtQuick
import Quickshell
import qs.services
import qs.modules.common.functions
import "../modules/common/functions/KeybindLabels.js" as KeybindLabels

/*
 * Search over the authoritative SettingsOptionCatalog. Pages are ranked by
 * name, options by visible label/section words. Config paths stay available as
 * navigation metadata but are never searched.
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

    function search(query, limit, includeKeybinds, withControls = true) {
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
                const score = labelScore + (entry.kind === "section" ? 10 : 0);
                results.push({
                    pageId: page.id, pageName: page.name, icon: entry.icon ?? page.icon,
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
     * objects are attached to the leaves so both surfaces deep-link through
     * exactly the same result shape.
     */
    function searchTree(query, limit, includeKeybinds) {
        const hits = root.search(query, limit, includeKeybinds, false);

        const tokens = String(query ?? "").toLowerCase().trim().split(/\s+/).filter(t => t.length > 0);
        const pagesById = {};
        for (const page of SettingsPages.pages) pagesById[page.id] = page;

        // The sidebar used to find pages by summary/keywords as well as name.
        // Add those page hits here instead of changing search(), whose flat
        // output and ranking are shared with the launcher. This must run even
        // when search() has no hits: a query can match page metadata only.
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
