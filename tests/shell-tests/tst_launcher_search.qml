import QtQuick
import QtTest
import qs.services
import qs.modules.common

TestCase {
    id: testCase
    name: "LauncherSearch"
    when: true

    function test_result_query_is_debounced() {
        LauncherSearch.query = "";
        tryCompare(LauncherSearch, "resultQuery", "");
        LauncherSearch.query = "r";
        compare(LauncherSearch.resultQuery, "");
        tryCompare(LauncherSearch, "resultQuery", "r", 1000);
    }

    function test_results_are_capped() {
        LauncherSearch.query = "a";
        tryCompare(LauncherSearch, "resultQuery", "a", 1000);
        verify(LauncherSearch.results.length <= LauncherSearch.resultsLimit);
    }

    function test_result_object_creation_is_capped() {
        LauncherSearch.query = "";
        tryCompare(LauncherSearch, "resultQuery", "", 1000);
        LauncherSearch.query = "a";
        tryCompare(LauncherSearch, "resultQuery", "a", 1000);
        verify(LauncherSearch.resultStats.objectsCreated <= LauncherSearch.resultsLimit,
            "created " + LauncherSearch.resultStats.objectsCreated + " result objects");
    }

    function test_double_change_within_debounce_computes_once() {
        LauncherSearch.query = "";
        tryCompare(LauncherSearch, "resultQuery", "", 1000);
        // Let the debounce timer for the empty query finish before counting.
        wait(300);
        LauncherSearch.resultStats.computations = 0;
        LauncherSearch.query = "r";
        LauncherSearch.query = "re";
        tryCompare(LauncherSearch, "resultQuery", "re", 1000);
        compare(LauncherSearch.resultStats.computations, 1);
    }

    function test_math_result_change_does_not_recompute_results() {
        LauncherSearch.query = "";
        tryCompare(LauncherSearch, "resultQuery", "", 1000);
        // Let the pending math calculation finish before counting.
        wait(300);
        LauncherSearch.resultStats.computations = 0;
        LauncherSearch.mathResult = "42";
        wait(300);
        // A mathResult update must not be counted as a new query search.
        compare(LauncherSearch.resultStats.computations, 0);
    }

    property var completionFixture: [
        { start: 0, end: 3, prefix: "", text: "nvim", display: "nvim", kind: "command" },
        { start: 0, end: 3, prefix: "", text: "nano", display: "nano", kind: "command" }
    ]

    function test_accept_completion_replaces_whole_query() {
        LauncherSearch.query = "nvi";
        LauncherSearch.setCompletions(testCase.completionFixture);
        compare(LauncherSearch.acceptCompletion(), "nvim");
        compare(LauncherSearch.query, "nvim");
        LauncherSearch.query = "";
    }

    // Chip clicks still use the explicit-index overload; cycling remains part
    // of the engine API even though Tab now applies the highlighted result.
    function test_repeated_accept_completion_cycles_from_base_query() {
        LauncherSearch.query = "nvi";
        LauncherSearch.setCompletions(testCase.completionFixture);
        compare(LauncherSearch.acceptCompletion(), "nvim");
        compare(LauncherSearch.acceptCompletion(), "nano");
        compare(LauncherSearch.acceptCompletion(), "nvim");
        LauncherSearch.query = "";
    }

    function test_accept_result_option_replaces_query() {
        LauncherSearch.query = "/mnt";
        compare(LauncherSearch.acceptResultOption("/mnt/data", false), "/mnt/data");
        compare(LauncherSearch.query, "/mnt/data");
        LauncherSearch.query = "";
    }

    function test_accept_result_option_appends_slash_for_folders() {
        LauncherSearch.query = "/mnt";
        compare(LauncherSearch.acceptResultOption("/mnt/data", true), "/mnt/data/");
        compare(LauncherSearch.query, "/mnt/data/");
        LauncherSearch.query = "";
    }

    function test_accept_result_option_is_stable_and_resets_cycle() {
        LauncherSearch.query = "nvi";
        LauncherSearch.setCompletions(testCase.completionFixture);
        compare(LauncherSearch.acceptCompletion(), "nvim");
        verify(LauncherSearch.completionActive);
        // Applying the highlighted option twice must not cycle away from it.
        compare(LauncherSearch.acceptResultOption("/mnt", true), "/mnt/");
        verify(!LauncherSearch.completionActive);
        compare(LauncherSearch.acceptResultOption("/mnt", true), "/mnt/");
        LauncherSearch.query = "";
    }

    function test_typed_query_resets_cycle() {
        LauncherSearch.query = "nvi";
        LauncherSearch.setCompletions(testCase.completionFixture);
        compare(LauncherSearch.acceptCompletion(), "nvim");
        // A user edit ends the cycle; the next Tab starts again at index 0.
        LauncherSearch.query = "nv";
        LauncherSearch.setCompletions(testCase.completionFixture);
        compare(LauncherSearch.acceptCompletion(), "nvim");
        LauncherSearch.query = "";
    }

    function test_no_completions_is_noop() {
        LauncherSearch.setCompletions([]);
        LauncherSearch.query = "xyz";
        compare(LauncherSearch.acceptCompletion(), "xyz");
        LauncherSearch.query = "";
    }

    function test_completion_limit_is_five() {
        const many = [];
        for (let i = 0; i < 10; i++)
            many.push({ start: 0, end: 1, prefix: "", text: "x", display: "x", kind: "command" });
        LauncherSearch.setCompletions(many);
        compare(LauncherSearch.completions.length, 5);
        compare(LauncherSearch.completionLimit, 5);
        LauncherSearch.setCompletions([]);
        LauncherSearch.query = "";
    }

    // The helper returns an object whose suggestions carry their own offsets.
    // setCompletions must accept that exact CLI payload, not just a bare array.
    function test_helper_payload_completes_whole_query() {
        LauncherSearch.query = "nvi";
        LauncherSearch.setCompletions({
            token: "nvi", start: 0, end: 3, prefix: "",
            suggestions: [{ text: "nvim", display: "nvim", kind: "command", start: 0, end: 3, prefix: "" }]
        });
        compare(LauncherSearch.completions.length, 1);
        compare(LauncherSearch.completions[0].start, 0);
        compare(LauncherSearch.acceptCompletion(), "nvim");
        LauncherSearch.setCompletions([]);
        LauncherSearch.query = "";
    }

    function test_helper_payload_completes_last_token() {
        LauncherSearch.query = "nvim ~/Do";
        LauncherSearch.setCompletions({
            token: "~/Do", start: 5, end: 9, prefix: "",
            suggestions: [{ text: "~/Documents/", display: "~/Documents/", kind: "path", start: 5, end: 9, prefix: "" }]
        });
        compare(LauncherSearch.acceptCompletion(), "nvim ~/Documents/");
        LauncherSearch.setCompletions([]);
        LauncherSearch.query = "";
    }

    function test_helper_payload_preserves_shell_prefix() {
        LauncherSearch.query = "$nvi";
        LauncherSearch.setCompletions({
            token: "nvi", start: 1, end: 4, prefix: "$",
            suggestions: [{ text: "nvim", display: "nvim", kind: "command", start: 1, end: 4, prefix: "$" }]
        });
        compare(LauncherSearch.acceptCompletion(), "$nvim");
        LauncherSearch.setCompletions([]);
        LauncherSearch.query = "";
    }

    function test_clipboard_context_action_needs_verified_classification() {
        LauncherSearch.clipboardClassification = ({});
        compare(LauncherSearch.clipboardContextAction("12\thello world"), null);
        compare(LauncherSearch.clipboardContextAction("12\t/maybe/a/path"), null);
    }

    function test_clipboard_context_action_uses_classified_path() {
        LauncherSearch.clipboardClassification = {
            "/tmp": { kind: "path", isDir: true },
            "/tmp/pic.png": { kind: "path", isDir: false }
        };
        const folder = LauncherSearch.clipboardContextAction("12\t/tmp");
        verify(folder !== null);
        compare(folder.iconName, "folder_open");
        const image = LauncherSearch.clipboardContextAction("12\t/tmp/pic.png");
        verify(image !== null);
        compare(image.iconName, "image");
        LauncherSearch.clipboardClassification = ({});
    }

    // End-to-end: the real Process runs the real helper; no injected fixtures.
    function test_real_process_completes_shortest_command_first() {
        LauncherSearch.query = "pyth";
        tryVerify(() => LauncherSearch.completions.length > 0, 3000);
        compare(LauncherSearch.completions[0].text, "python");
        compare(LauncherSearch.completions[0].start, 0);
        compare(LauncherSearch.acceptCompletion(), "python");
        LauncherSearch.query = "";
    }

    function test_real_process_completes_path_token() {
        LauncherSearch.query = "~/Do";
        tryVerify(() => LauncherSearch.completions.length > 0, 3000);
        compare(LauncherSearch.completions[0].text, "~/Documents/");
        compare(LauncherSearch.acceptCompletion(), "~/Documents/");
        LauncherSearch.query = "";
    }

    function test_real_process_preserves_shell_prefix() {
        LauncherSearch.query = "$whi";
        tryVerify(() => LauncherSearch.completions.length > 0, 3000);
        compare(LauncherSearch.completions[0].text, "which");
        compare(LauncherSearch.completions[0].start, 1);
        compare(LauncherSearch.acceptCompletion(), "$which");
        LauncherSearch.query = "";
    }

    property string lastPrefix: ""

    Connections {
        target: LauncherSearch
        function onPrefixConsumed(text) {
            testCase.lastPrefix = text;
        }
    }

    function resetTabs() {
        LauncherSearch.query = "";
        LauncherSearch.tabbedSearchActive = false;
        LauncherSearch.activeCategory = "all";
        testCase.lastPrefix = "";
    }

    function test_prefix_is_consumed_and_emits() {
        resetTabs();
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.query = "apps:fire";
        compare(LauncherSearch.activeCategory, "apps");
        compare(LauncherSearch.query, "fire");
        compare(testCase.lastPrefix, "fire");
        resetTabs();
    }

    function test_prefix_ignored_when_tabbed_search_inactive() {
        resetTabs();
        LauncherSearch.query = "apps:fire";
        compare(LauncherSearch.activeCategory, "all");
        compare(LauncherSearch.query, "apps:fire");
        resetTabs();
    }

    function test_prefix_ignored_for_disabled_category() {
        resetTabs();
        LauncherSearch.tabbedSearchActive = true;
        const defaults = Array.from(Config.options.search.tabs.enabledCategories);
        Config.options.search.tabs.enabledCategories = ["apps"];
        LauncherSearch.query = "media:cat";
        compare(LauncherSearch.query, "media:cat");
        compare(LauncherSearch.activeCategory, "all");
        Config.options.search.tabs.enabledCategories = defaults;
        resetTabs();
    }

    function test_reset_category_returns_to_default() {
        resetTabs();
        LauncherSearch.activeCategory = "media";
        LauncherSearch.resetCategory();
        compare(LauncherSearch.activeCategory, Config.options.search.tabs.defaultCategory);
        resetTabs();
    }

    function test_tab_results_are_category_filtered() {
        resetTabs();
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.query = "fire";
        tryCompare(LauncherSearch, "resultQuery", "fire", 1000);
        LauncherSearch.activeCategory = "apps";
        verify(LauncherSearch.tabResults.length > 0);
        verify(LauncherSearch.tabResults.length <= LauncherSearch.resultsLimit);
        for (const entry of LauncherSearch.tabResults)
            compare(entry.category, "apps");
        resetTabs();
    }

    function test_tab_results_carry_stable_category_ids() {
        resetTabs();
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.query = "idea";
        tryCompare(LauncherSearch, "resultQuery", "idea", 1000);
        wait(100);
        verify(LauncherSearch.tabResults.length > 0);
        for (const entry of LauncherSearch.tabResults)
            verify(["apps", "links", "commands", "settings", "folders", "media", "math"].includes(entry.category),
                "unexpected category on instantiated result: " + entry.category);
        resetTabs();
    }

    function test_math_appears_in_all_tab() {
        resetTabs();
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.query = "2+2";
        tryCompare(LauncherSearch, "resultQuery", "2+2", 1000);
        wait(300);
        let found = false;
        for (const entry of LauncherSearch.tabResults) {
            if (entry.type === Translation.tr("Math result"))
                found = true;
        }
        verify(found, "math result missing from All tab");
        resetTabs();
    }

    function test_results_list_stays_unfiltered() {
        resetTabs();
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.query = "idea";
        tryCompare(LauncherSearch, "resultQuery", "idea", 1000);
        verify(LauncherSearch.results.length > 0);
        verify(LauncherSearch.tabResults.length > 0);
        verify(LauncherSearch.tabResults.length <= LauncherSearch.results.length);
        resetTabs();
    }

    function test_clipboard_prefix_results_visible_in_all_tab() {
        resetTabs();
        const savedEntries = Cliphist.entries;
        Cliphist.entries = ["12\texplicit clipboard text"];
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.activeCategory = "all";
        LauncherSearch.query = ";clipboard";
        tryCompare(LauncherSearch, "resultQuery", ";clipboard", 1000);
        // The search engine rebuilds its results asynchronously: poll instead
        // of a fixed wait, which loses the race on a loaded machine.
        tryVerify(() => LauncherSearch.tabResults.some(
            entry => entry.clipboard && entry.name === "explicit clipboard text"), 2000,
            "clipboard result missing from All tab for explicit ; prefix");
        Cliphist.entries = savedEntries;
        resetTabs();
    }

    function test_plain_query_has_no_math_or_web_search_fallback() {
        resetTabs();
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.query = "idea";
        tryCompare(LauncherSearch, "resultQuery", "idea", 1000);
        wait(150);
        const results = LauncherSearch.tabResults.slice();
        resetTabs();
        for (const entry of results) {
            verify(entry.type !== Translation.tr("Math result"), "math result shown for a plain word");
            verify(entry.type !== Translation.tr("Web search"), "web search shown for a plain word");
        }
    }

    function test_all_tab_fills_the_result_list() {
        resetTabs();
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.query = "q";
        tryCompare(LauncherSearch, "resultQuery", "q", 1000);
        wait(150);
        const count = LauncherSearch.tabResults.length;
        resetTabs();
        verify(count >= 10 && count <= 15, "All tab should show 10-15 results, got " + count);
    }

    function test_all_tab_includes_settings_hits() {
        resetTabs();
        const enabled = Array.from(Config.options.search.tabs.enabledCategories);
        if (!enabled.includes("settings"))
            Config.options.search.tabs.enabledCategories = enabled.concat(["settings"]);
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.query = "transparency";
        tryCompare(LauncherSearch, "resultQuery", "transparency", 1000);
        wait(150);
        const hits = LauncherSearch.tabResults.filter(
            entry => String(entry.type).startsWith(Translation.tr("Settings")));
        verify(hits.length > 0,
            "All tab must include settings hits: " + JSON.stringify(LauncherSearch.tabResults.map(e => e.type)));
        verify(hits.some(entry => entry.control !== null),
            "settings hits must keep at least one inline control");
        Config.options.search.tabs.enabledCategories = enabled;
        resetTabs();
    }

    function test_clipboard_tab_works_without_prefix() {
        resetTabs();
        const saved = Cliphist.entries;
        // The hosted suite reads the user's layered config: force the
        // category on, then restore it.
        const enabled = Array.from(Config.options.search.tabs.enabledCategories);
        if (!enabled.includes("clipboard"))
            Config.options.search.tabs.enabledCategories = enabled.concat(["clipboard"]);
        Cliphist.entries = ["12\ttab clipboard note"];
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.activeCategory = "clipboard";
        LauncherSearch.query = "tab clipboard";
        tryCompare(LauncherSearch, "resultQuery", "tab clipboard", 1000);
        tryVerify(() => LauncherSearch.tabResults.some(
            entry => entry.clipboard && entry.name === "tab clipboard note"), 2000,
            "clipboard tab must show entries without the ; prefix");
        Cliphist.entries = saved;
        Config.options.search.tabs.enabledCategories = enabled;
        resetTabs();
    }

    function test_typing_char_prefix_switches_tab() {
        resetTabs();
        const enabled = Array.from(Config.options.search.tabs.enabledCategories);
        const wanted = enabled.concat(["clipboard", "emojis"].filter(id => !enabled.includes(id)));
        Config.options.search.tabs.enabledCategories = wanted;
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.activeCategory = "apps";
        LauncherSearch.query = ";anything";
        compare(LauncherSearch.activeCategory, "clipboard");
        LauncherSearch.query = ":face";
        compare(LauncherSearch.activeCategory, "emojis");
        // The text is not consumed, unlike the word prefixes.
        compare(LauncherSearch.query, ":face");
        Config.options.search.tabs.enabledCategories = enabled;
        resetTabs();
    }

    function test_activate_category_ensures_prefix() {
        resetTabs();
        LauncherSearch.activateCategory("emojis");
        verify(LauncherSearch.query.startsWith(Config.options.search.prefix.emojis));
        LauncherSearch.activateCategory("clipboard");
        verify(LauncherSearch.query.startsWith(Config.options.search.prefix.clipboard));
        verify(!LauncherSearch.query.startsWith(Config.options.search.prefix.emojis));
        resetTabs();
    }

    function test_commands_tab_offers_run_row() {
        resetTabs();
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.activeCategory = "commands";
        LauncherSearch.query = "echo hello";
        tryCompare(LauncherSearch, "resultQuery", "echo hello", 1000);
        tryVerify(() => LauncherSearch.tabResults.some(
            entry => entry.type === Translation.tr("Command") && entry.name === "echo hello"), 2000,
            "commands tab must offer to run the typed text");
        resetTabs();
    }

    function test_commands_tab_offers_run_for_numeric_query() {
        resetTabs();
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.activeCategory = "commands";
        LauncherSearch.query = "42";
        tryCompare(LauncherSearch, "resultQuery", "42", 1000);
        // A number normally wins the Run row for the math result, but math is
        // filtered out of the Commands tab, so the tab must still offer Run.
        tryVerify(() => LauncherSearch.tabResults.some(
            entry => entry.type === Translation.tr("Command") && entry.name === "42"), 2000,
            "commands tab must offer Run for a numeric query");
        resetTabs();
    }

    function test_activate_category_rejects_disabled_tab_without_rewriting() {
        resetTabs();
        const enabled = Array.from(Config.options.search.tabs.enabledCategories);
        Config.options.search.tabs.enabledCategories = ["apps"];
        LauncherSearch.query = "fire";
        compare(LauncherSearch.activateCategory("emojis"), false);
        compare(LauncherSearch.query, "fire");
        compare(testCase.lastPrefix, "");
        Config.options.search.tabs.enabledCategories = enabled;
        resetTabs();
    }

    function test_commands_tab_does_not_list_settings() {
        resetTabs();
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.activeCategory = "commands";
        LauncherSearch.query = "transparency";
        tryCompare(LauncherSearch, "resultQuery", "transparency", 1000);
        wait(150);
        for (const entry of LauncherSearch.tabResults)
            verify(!String(entry.type).startsWith(Translation.tr("Settings")),
                "settings belong to their own tab now: " + entry.type);
        resetTabs();
    }

    function test_run_row_is_not_offered_for_empty_query() {
        resetTabs();
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.activeCategory = "commands";
        LauncherSearch.query = "";
        tryCompare(LauncherSearch, "resultQuery", "", 1000);
        wait(150);
        for (const entry of LauncherSearch.tabResults)
            verify(entry.type !== Translation.tr("Command"), "empty Run row must not appear");
        resetTabs();
    }

    function test_empty_clipboard_prefix_does_not_capture_every_query() {
        resetTabs();
        const savedPrefix = Config.options.search.prefix.clipboard;
        const savedEntries = Cliphist.entries;
        Config.options.search.prefix.clipboard = "";
        Cliphist.entries = ["12\tfirefox clipboard entry"];
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.query = "fire";
        tryCompare(LauncherSearch, "resultQuery", "fire", 1000);
        wait(150);
        const results = LauncherSearch.tabResults.slice();
        Config.options.search.prefix.clipboard = savedPrefix;
        wait(200);
        Cliphist.entries = savedEntries;
        resetTabs();
        for (const entry of results)
            verify(!entry.clipboard, "empty clipboard prefix captured an ordinary query");
    }
}
