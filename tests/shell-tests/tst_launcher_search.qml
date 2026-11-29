import QtQuick
import QtTest
import qs.services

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

    function test_repeated_tab_cycles_from_base_query() {
        LauncherSearch.query = "nvi";
        LauncherSearch.setCompletions(testCase.completionFixture);
        compare(LauncherSearch.acceptCompletion(), "nvim");
        compare(LauncherSearch.acceptCompletion(), "nano");
        compare(LauncherSearch.acceptCompletion(), "nvim");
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
}
