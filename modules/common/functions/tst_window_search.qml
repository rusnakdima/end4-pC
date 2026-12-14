import QtQuick
import QtTest
import "WindowSearch.js" as WindowSearch

TestCase {
    name: "WindowSearch"

    function entry(app, title) {
        return { windowData: { class: app, title: title } };
    }

    function test_empty_query_keeps_every_entry_in_order() {
        const entries = [entry("Firefox", "Docs"), entry("Kitty", "Shell")];
        const result = WindowSearch.filterEntries(entries, "");
        compare(result.length, 2);
        compare(result[0].windowData.class, "Firefox");
        compare(result[1].windowData.class, "Kitty");
    }

    function test_whitespace_query_behaves_like_empty() {
        const entries = [entry("Firefox", "Docs")];
        compare(WindowSearch.filterEntries(entries, "   ").length, 1);
    }

    function test_app_name_match_is_case_insensitive() {
        const entries = [entry("Firefox", "Docs")];
        compare(WindowSearch.filterEntries(entries, "FIRE").length, 1);
    }

    function test_app_matches_rank_before_title_only_matches() {
        const titleOnly = entry("Kitty", "Firefox release notes");
        const appMatch = entry("Firefox", "Docs");
        const result = WindowSearch.filterEntries([titleOnly, appMatch], "firefox");
        compare(result.length, 2);
        compare(result[0].windowData.class, "Firefox");
        compare(result[1].windowData.class, "Kitty");
    }

    function test_mru_order_is_preserved_within_a_group() {
        const first = entry("Firefox", "A");
        const second = entry("Firefox", "B");
        const result = WindowSearch.filterEntries([first, second], "firefox");
        compare(result[0].windowData.title, "A");
        compare(result[1].windowData.title, "B");
    }

    function test_no_match_returns_empty() {
        compare(WindowSearch.filterEntries([entry("Firefox", "Docs")], "zzz").length, 0);
    }

    function test_missing_fields_do_not_throw() {
        compare(WindowSearch.filterEntries([{}], "x").length, 0);
        compare(WindowSearch.filterEntries([], "x").length, 0);
    }

    function windowEntry(address, app, title) {
        return { address: address, windowData: { class: app, title: title } };
    }

    function test_selection_index_keeps_the_address_in_filtered_space() {
        const entries = [windowEntry("0x1", "Firefox", "A"), windowEntry("0x2", "Kitty", "B")];
        compare(WindowSearch.selectionIndex(entries, "0x2", 0), 1);
    }

    function test_selection_index_clamps_when_the_address_was_filtered_out() {
        const entries = [windowEntry("0x1", "Firefox", "A"), windowEntry("0x2", "Kitty", "B")];
        compare(WindowSearch.selectionIndex(entries, "0x9", 5), 1);
        compare(WindowSearch.selectionIndex(entries, "0x9", -3), 0);
    }

    function test_selection_index_of_an_empty_list_is_zero() {
        compare(WindowSearch.selectionIndex([], "0x1", 4), 0);
    }
}
