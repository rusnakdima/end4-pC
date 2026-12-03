import QtQuick
import QtTest
import qs.services
import qs.modules.common

TestCase {
    id: testCase
    name: "SearchKeyboard"
    when: true

    function reset() {
        GlobalStates.overviewOpen = true;
        LauncherSearch.query = "";
        LauncherSearch.activeCategory = "all";
        LauncherSearch.tabbedSearchActive = true;
    }

    function createWidget() {
        // A local import gives SearchWidget its sibling types (SearchBar,
        // ClipboardPopover, ...); a bare file path does not.
        const dir = Qt.resolvedUrl("modules/ii/overview").toString();
        const widget = Qt.createQmlObject(
            'import QtQuick\nimport "' + dir + '"\nSearchWidget {}',
            testCase,
            "searchwidget.qml"
        );
        verify(widget !== null);
        return widget;
    }

    function test_tab_applies_highlighted_option_to_input() {
        reset();
        const widget = createWidget();
        LauncherSearch.query = "idea";
        tryCompare(LauncherSearch, "resultQuery", "idea", 1000);
        wait(150);
        const expected = widget.resultsView.currentItem.itemName;
        verify(expected.length > 0, "no highlighted result to apply");
        widget.handleTab(false, false);
        compare(widget.searchBar.searchInput.text, expected);
        widget.destroy();
        reset();
    }

    function test_arrows_switch_tabs_and_move_result_cursor() {
        reset();
        const widget = createWidget();
        LauncherSearch.query = "idea";
        tryCompare(LauncherSearch, "resultQuery", "idea", 1000);
        wait(150);
        compare(LauncherSearch.activeCategory, "all");
        widget.handleArrowKey(Qt.Key_Right);
        compare(LauncherSearch.activeCategory, "apps");
        widget.handleArrowKey(Qt.Key_Down);
        compare(widget.resultsView.currentIndex, 1);
        widget.handleArrowKey(Qt.Key_Up);
        compare(widget.resultsView.currentIndex, 0);
        widget.handleArrowKey(Qt.Key_Left);
        compare(LauncherSearch.activeCategory, "all");
        widget.destroy();
        reset();
    }

    function test_changed_clipboard_prefix_is_used_by_the_engine() {
        reset();
        const savedPrefix = Config.options.search.prefix.clipboard;
        const savedEntries = Cliphist.entries;
        Config.options.search.prefix.clipboard = "!";
        Cliphist.entries = ["12\tcustom prefix note"];
        const widget = createWidget();
        LauncherSearch.query = "!custom";
        tryCompare(LauncherSearch, "resultQuery", "!custom", 1000);
        wait(200);
        let found = false;
        for (const entry of LauncherSearch.tabResults) {
            if (entry.clipboard && entry.name === "custom prefix note")
                found = true;
        }
        Config.options.search.prefix.clipboard = savedPrefix;
        wait(200);
        Cliphist.entries = savedEntries;
        widget.destroy();
        reset();
        verify(found, "engine ignored the configured clipboard prefix");
    }

    function test_clipboard_prefix_shows_entries_in_results() {
        reset();
        const savedEntries = Cliphist.entries;
        Cliphist.entries = ["12\tkeyboard clipboard note"];
        const widget = createWidget();
        LauncherSearch.query = ";clipboard";
        tryCompare(LauncherSearch, "resultQuery", ";clipboard", 1000);
        wait(200);
        let found = false;
        for (const entry of LauncherSearch.tabResults) {
            if (entry.clipboard && entry.name === "keyboard clipboard note")
                found = true;
        }
        Cliphist.entries = savedEntries;
        widget.destroy();
        reset();
        verify(found, "clipboard entries missing from the visible results");
    }
}
