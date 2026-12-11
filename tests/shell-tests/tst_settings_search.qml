import QtQuick
import QtTest
import qs.services
import qs.modules.common

/**
 * Tests for the settings search index.
 *
 * The index reads the authoritative SettingsOptionCatalog and answers a query
 * with matching pages, sections and options, ranked by visible label words.
 */
TestCase {
    id: testCase
    name: "SettingsSearch"
    when: true

    // Synthetic catalog entries with the same shape as the generated data.
    readonly property var fixtureEntries: [
        { kind: "section", section: "Zqsection", subsection: "", label: "Zqsection", path: "", controlKey: "", searchTerms: "zqsection" },
        { kind: "option", section: "Zqsection", subsection: "", label: "Zqalpha", path: "zq.section.alpha", controlKey: "", searchTerms: "zqalpha zqsection" },
        { kind: "option", section: "Zqsection", subsection: "", label: "Zqalpha extra", path: "zq.section.alphaExtra", controlKey: "", searchTerms: "zqalpha extra zqsection" }
    ]

    // Keybinds are indexed from the live services, so the tests install their
    // own small tree the same way tst_keybinds.qml does and put it back after.
    property var savedDefault: null
    property var savedUser: null
    property var savedManaged: null

    function init() {
        testCase.savedDefault = HyprlandKeybinds.defaultKeybinds;
        testCase.savedUser = HyprlandKeybinds.userKeybinds;
        testCase.savedManaged = ManagedKeybinds.entries;

        HyprlandKeybinds.defaultKeybinds = {
            "name": "", "children": [], "keybinds": [
                { "mods": ["SUPER"], "key": "F6", "dispatcher": "hl.dsp.exec_cmd", "params": "", "comment": "Zqterminal plain", "action": "" },
                { "mods": ["SUPER"], "key": "Z", "dispatcher": "hl.dsp.global", "params": "", "comment": "Zqoverview", "action": "zq.action" },
                { "mods": ["SUPER"], "key": "A", "dispatcher": "hl.dsp.global", "params": "", "comment": "Zqoverview", "action": "zq.action" }
            ]
        };
        HyprlandKeybinds.userKeybinds = { "name": "", "children": [], "keybinds": [] };
        ManagedKeybinds.entries = [
            { id: "zqmanaged", name: "Zqmanaged", category: "Zqcat", command: "kitty", combo: "SUPER + T" }
        ];
    }

    function cleanup() {
        HyprlandKeybinds.defaultKeybinds = testCase.savedDefault;
        HyprlandKeybinds.userKeybinds = testCase.savedUser;
        ManagedKeybinds.entries = testCase.savedManaged;
    }

    function test_config_path_is_metadata_not_search_text() {
        const saved = SettingsSearchIndex.entriesByPage;
        const patched = Object.assign({}, saved);
        patched["about"] = [
            { kind: "option", section: "Zqsection", subsection: "", label: "Zqalpha",
              path: "zq.hidden.path", searchTerms: "zqalpha zqsection", controlKey: "" }
        ];
        SettingsSearchIndex.entriesByPage = patched;
        compare(SettingsSearchIndex.search("zq.hidden.path", 10).length, 0);
        compare(SettingsSearchIndex.search("zqalpha", 10).length, 1);
        SettingsSearchIndex.entriesByPage = saved;
    }

    function test_visible_words_find_the_option_and_its_control() {
        const results = SettingsSearchIndex.search("card width", 10);
        const hit = results.find(result => result.path === "windowSwitcher.cardWidth");
        verify(hit !== undefined, "visible label words must find the option");
        compare(hit.label, "Card width");
        compare(hit.pageId, "all-settings");
        verify(hit.control !== null, "the result must still carry a live control");
        compare(hit.control.type, "spin");
    }

    function test_translated_label_words_still_match() {
        const saved = Translation.translations;
        Translation.isLoading = false;
        Translation.translations = Object.assign({}, saved, {
            "Card width": "Zqtranslated width",
            "Transparency": "Zqtransparenz"
        });
        const results = SettingsSearchIndex.search("zqtranslated", 10);
        verify(results.some(result => result.path === "windowSwitcher.cardWidth"),
            "translated labels must match even though searchTerms is English");
        const sections = SettingsSearchIndex.search("zqtransparenz", 10);
        verify(sections.some(result => result.rawSection === "Transparency"),
            "translated sections must match even though searchTerms is English");
        Translation.translations = saved;
    }

    function test_catalog_entries_keep_paths_for_navigation() {
        const bar = SettingsSearchIndex.entriesByPage["bar"] ?? [];
        verify(bar.length > 0, "Bar options must come from the catalog");
        verify(bar.some(entry => entry.path && entry.path.length > 0),
            "catalog options carry config paths for navigation and controls");
    }

    function test_score_text_prefers_an_exact_match() {
        const tokens = ["zqalpha"];
        compare(SettingsSearchIndex.scoreText("zqalpha", tokens), 100);
        compare(SettingsSearchIndex.scoreText("zqalpha extra", tokens), 60);
        compare(SettingsSearchIndex.scoreText("the zqalpha", tokens), 40);
        compare(SettingsSearchIndex.scoreText("unrelated", tokens), 0);
    }

    function test_the_exact_label_ranks_above_the_longer_one() {
        const saved = SettingsSearchIndex.entriesByPage;
        const patched = Object.assign({}, saved);
        patched["about"] = testCase.fixtureEntries;
        SettingsSearchIndex.entriesByPage = patched;

        const results = SettingsSearchIndex.search("zqalpha", 10);
        verify(results.length >= 2);
        compare(results[0].label, "Zqalpha");
        compare(results[0].kind, "option");
        verify(results[0].score > results[1].score);
        compare(results[1].label, "Zqalpha extra");

        SettingsSearchIndex.entriesByPage = saved;
    }

    function test_a_query_that_only_matches_a_section_falls_back_to_the_section() {
        const saved = SettingsSearchIndex.entriesByPage;
        const patched = Object.assign({}, saved);
        patched["about"] = testCase.fixtureEntries;
        SettingsSearchIndex.entriesByPage = patched;

        const results = SettingsSearchIndex.search("zqsection", 10);
        verify(results.length >= 1);
        compare(results[0].kind, "section");
        compare(results[0].label, "Zqsection");
        // The section outranks the options that only carry the section name
        // in their section field.
        verify(results[0].score > 100);

        SettingsSearchIndex.entriesByPage = saved;
    }

    function test_an_empty_query_returns_nothing() {
        compare(SettingsSearchIndex.search("", 10).length, 0);
        compare(SettingsSearchIndex.search("   ", 10).length, 0);
    }

    function test_the_limit_caps_the_number_of_results() {
        const saved = SettingsSearchIndex.entriesByPage;
        const patched = Object.assign({}, saved);
        patched["about"] = testCase.fixtureEntries;
        SettingsSearchIndex.entriesByPage = patched;

        compare(SettingsSearchIndex.search("zqalpha", 1).length, 1);
        compare(SettingsSearchIndex.search("e", 20, true).length, 20);

        SettingsSearchIndex.entriesByPage = saved;
    }

    function test_keybinds_are_indexed_only_when_requested() {
        const included = SettingsSearchIndex.search("zqterminal", 10, true);
        verify(included.some(result => result.kind === "keybind"
            && result.label === "Zqterminal plain (SUPER + F6)"));

        // The shell-wide launcher calls search() with two arguments; its
        // results must stay free of keybinds.
        const excluded = SettingsSearchIndex.search("zqterminal", 10);
        verify(!excluded.some(result => result.kind === "keybind"));
    }

    function test_keybind_search_matches_the_combo_and_carries_navigation_data() {
        const results = SettingsSearchIndex.search("SUPER F6", 10, true);
        const hit = results.find(result => result.kind === "keybind"
            && result.label === "Zqterminal plain (SUPER + F6)");
        verify(hit !== undefined);
        compare(hit.pageId, "keyboard");
        compare(hit.icon, "keyboard");
        verify(hit.section.length > 0);
        // The label is also the row's `title`, so ContentPage.goTo() can find
        // exactly this row once the page opens.
        compare(hit.label, "Zqterminal plain (SUPER + F6)");
    }

    function test_managed_and_shell_action_labels_are_searchable() {
        const managed = SettingsSearchIndex.search("zqmanaged", 10, true);
        verify(managed.some(result => result.kind === "keybind"
            && result.label === "Zqmanaged (SUPER + T)"));

        const shell = SettingsSearchIndex.search("zqoverview", 10, true);
        verify(shell.some(result => result.kind === "keybind"
            && result.label === "Zqoverview (SUPER + Z, SUPER + A)"));
    }

    function collectTreeHits(nodes, out) {
        for (const node of nodes) {
            if (node.result && node.result.score !== undefined) out.push(node.result);
            testCase.collectTreeHits(node.children ?? [], out);
        }
    }

    function test_controls_are_built_only_for_limited_hits() {
        SettingsOptionCatalog.controlBuildStats.builds = 0;
        const results = SettingsSearchIndex.search("card width", 2);
        verify(results.length > 0);
        compare(SettingsOptionCatalog.controlBuildStats.builds, results.length,
            "one control per limited option hit, not per discarded match");
        verify(results.every(result => result.control !== null), "limited hits keep their controls");
        for (const result of results)
            verify(!("entry" in result), "internal catalog entry leaked into a result");
    }

    function test_idle_block_is_findable_by_its_section_name() {
        const results = SettingsSearchIndex.search("idle", 10);
        const hit = results.find(result => result.kind === "section"
            && result.pageId === "hyprland-behaviour" && result.rawSection === "Idle");
        verify(hit !== undefined, "searching the block name Idle must find the Idle section");
        compare(hit.label, "Idle");
        compare(hit.rawLabel, "Idle");
        verify(hit.control === null, "a section hit carries no inline control");
        compare(results[0].kind, "section");
        compare(results[0].label, "Idle");
    }

    function test_category_name_finds_the_pages_in_that_category() {
        const results = SettingsSearchIndex.search("personalization", 20);
        const pages = results.filter(result => result.kind === "page").map(result => result.pageId);
        verify(pages.indexOf("appearance") !== -1, "Appearance lives in Personalization");
        verify(pages.indexOf("dock") !== -1, "Dock lives in Personalization");
        verify(pages.indexOf("wifi") === -1, "Wi-Fi is not in Personalization");
        verify(results.every(result => result.kind === "page"),
            "a pure category word must not flood the list with every option in the category");
    }

    function test_multiword_category_matches_without_the_ampersand() {
        const results = SettingsSearchIndex.search("network internet", 20);
        verify(results.some(result => result.kind === "page" && result.pageId === "network"),
            "Network & internet must match the words network internet");
        verify(results.some(result => result.kind === "page" && result.pageId === "wifi"),
            "child pages of the category must match too");
    }

    function test_sidebar_topic_name_finds_its_pages() {
        const results = SettingsSearchIndex.search("connectivity", 20);
        verify(results.some(result => result.kind === "page" && result.pageId === "wifi"),
            "the Connectivity topic must find Wi-Fi");
        verify(results.some(result => result.kind === "page" && result.pageId === "bluetooth"),
            "the Connectivity topic must find Bluetooth");
    }

    function test_search_tree_attaches_a_section_hit_to_its_section_node() {
        const tree = SettingsSearchIndex.searchTree("idle", 10, false);
        const page = tree.find(node => node.nodeId === "page:hyprland-behaviour");
        verify(page !== undefined, "Behaviour must be the page node for idle");
        const section = page.children.find(node => node.kind === "section" && node.section === "Idle");
        verify(section !== undefined, "Idle must be a section node");
        compare(section.depth, 1);
        verify(section.result !== null, "the section node must carry the section hit");
        compare(section.result.kind, "section");
        compare(section.children.length, 0,
            "a section hit must not also appear as a duplicate leaf under itself");
    }

    function test_search_tree_groups_hits_into_page_section_leaf() {
        const tree = SettingsSearchIndex.searchTree("codec", 10, false);
        verify(tree.length > 0, "no tree for codec");
        const page = tree.find(node => node.nodeId === "page:cast");
        verify(page !== undefined, "cast must be a top-level page node");
        compare(page.label, "Network & internet › Cast");
        compare(page.depth, 0);
        const section = page.children.find(node => node.kind === "section" && node.section === "Stream");
        verify(section !== undefined, "the Stream section must be present");
        compare(section.depth, 1);
        const codec = section.children.find(node => node.label === "Codec");
        verify(codec !== undefined, "the Codec option must be a leaf");
        compare(codec.depth, 2);
        compare(codec.nodeId, "option:cast:Codec");
        compare(codec.result.pageId, "cast");
    }

    function test_search_tree_leaves_match_the_flat_index() {
        const flat = SettingsSearchIndex.search("zqalpha", 10, true);
        const tree = SettingsSearchIndex.searchTree("zqalpha", 10, true);
        const leaves = [];
        testCase.collectTreeHits(tree, leaves);
        compare(leaves.length, flat.length, "the tree must not lose or duplicate hits");
        for (const hit of flat)
            verify(leaves.indexOf(hit) !== -1, "the tree leaf must be the original hit object");
    }

    function test_search_tree_finds_pages_by_summary_and_keywords() {
        for (const query of ["clock", "calendar", "timezone"]) {
            const tree = SettingsSearchIndex.searchTree(query, 20, false);
            const hits = [];
            testCase.collectTreeHits(tree, hits);
            verify(hits.some(hit => hit.kind === "page" && hit.pageId === "date-time"),
                "sidebar page discoverability by metadata must survive for: " + query);
            const page = tree.find(node => node.nodeId === "page:date-time");
            verify(page !== undefined && page.depth === 0, "metadata-only hit must be a page node");
        }
    }

    function test_search_tree_is_empty_for_an_empty_query() {
        compare(SettingsSearchIndex.searchTree("", 10, false).length, 0);
        compare(SettingsSearchIndex.searchTree("   ", 10, false).length, 0);
    }
}
