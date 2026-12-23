import QtQuick
import QtTest
import qs.services
import qs.modules.common

TestCase {
    id: testCase
    name: "SearchKeyboard"
    when: true

    // The widget is hosted under a parentless Item instead of the TestCase:
    // Item.visible reads effective visibility, and the harness' windowless
    // TestCase item is itself effectively invisible, which would make every
    // emptyState.visible assertion read false no matter what the widget
    // decides. The host is kept in a property because a parentless QML object
    // is garbage collected once no QObject property holds it - a local JS
    // variable does not survive the waits inside a test.
    Component {
        id: hostComponent
        Item {}
    }

    property var widgetHost: null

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
        if (testCase.widgetHost !== null) {
            testCase.widgetHost.destroy();
            testCase.widgetHost = null;
        }
        testCase.widgetHost = hostComponent.createObject(null);
        verify(testCase.widgetHost !== null);
        const widget = Qt.createQmlObject(
            'import QtQuick\nimport "' + dir + '"\nSearchWidget {}',
            testCase.widgetHost,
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
        // Results are rebuilt asynchronously; poll instead of a fixed wait.
        tryVerify(() => LauncherSearch.tabResults.some(
            entry => entry.clipboard && entry.name === "custom prefix note"), 2000,
            "engine ignored the configured clipboard prefix");
        Config.options.search.prefix.clipboard = savedPrefix;
        wait(200);
        Cliphist.entries = savedEntries;
        widget.destroy();
        reset();
    }

    function test_clipboard_prefix_shows_entries_in_results() {
        reset();
        const savedEntries = Cliphist.entries;
        Cliphist.entries = ["12\tkeyboard clipboard note"];
        const widget = createWidget();
        LauncherSearch.query = ";clipboard";
        tryCompare(LauncherSearch, "resultQuery", ";clipboard", 1000);
        // Results are rebuilt asynchronously; poll instead of a fixed wait.
        tryVerify(() => LauncherSearch.tabResults.some(
            entry => entry.clipboard && entry.name === "keyboard clipboard note"), 2000,
            "clipboard entries missing from the visible results");
        Cliphist.entries = savedEntries;
        widget.destroy();
        reset();
    }

    function test_activate_category_updates_field_text() {
        reset();
        const widget = createWidget();
        LauncherSearch.activateCategory("emojis");
        tryCompare(widget.searchBar.searchInput, "text", Config.options.search.prefix.emojis);
        widget.destroy();
        reset();
    }

    function test_reopen_restores_query_selected() {
        reset();
        const widget = createWidget();
        widget.setSearchingText("remmina");
        widget.restoreSearch();
        compare(widget.searchBar.searchInput.text, "remmina");
        // Selected, so the first keystroke replaces the request like in a
        // text editor instead of appending to it.
        compare(widget.searchBar.searchInput.selectedText, "remmina");
        widget.destroy();
        reset();
    }

    function test_empty_results_show_empty_state() {
        reset();
        const widget = createWidget();
        LauncherSearch.query = "zzzzzznotfound";
        // No flash while the query debounce is still pending.
        compare(widget.emptyState.visible, false);
        tryCompare(LauncherSearch, "resultQuery", "zzzzzznotfound", 1000);
        tryVerify(() => widget.emptyState.visible, 3000, "empty state never appeared");
        compare(widget.resultsView.count, 0);
        widget.destroy();
        reset();
    }

    function test_results_hide_empty_state() {
        reset();
        const widget = createWidget();
        LauncherSearch.query = "idea";
        tryCompare(LauncherSearch, "resultQuery", "idea", 1000);
        tryVerify(() => widget.resultsView.count > 0, 3000);
        compare(widget.emptyState.visible, false);
        widget.destroy();
        reset();
    }
}
