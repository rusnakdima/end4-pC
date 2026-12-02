import QtQuick
import QtTest
import Quickshell.Io
import qs.modules.common

// The right sidebar's bottom card hosts a Loader with three tabs. Collapsing
// the card must only hide the content row, never reload the widget: the
// calendar keeps its `monthShift` (the month the user navigated to), so an
// accidental Loader.source reassignment on collapse/expand loses that state.
TestCase {
    id: testCase
    name: "BottomWidgetGroup"
    when: true

    readonly property string sandboxPath: "/tmp/end4pc-shell-tests/bottom-widget-group/states.json"

    property var group: null
    property string savedPath: ""
    property bool savedCollapsed: false
    property int savedTab: 0

    Process {
        id: seedProc
    }

    // Persistent reloads its file every 500 ms, so writing the real store in
    // a test would be reverted mid-test. Point it at a sandbox with a known
    // bottomGroup state, the same technique tst_persistent.qml uses.
    function enterSandbox() {
        testCase.savedPath = Persistent.filePath;
        testCase.savedCollapsed = Persistent.states.sidebar.bottomGroup.collapsed;
        testCase.savedTab = Persistent.states.sidebar.bottomGroup.tab;

        seedProc.command = ["bash", "-c",
            `mkdir -p "$(dirname "$1")" && printf '%s' '{"sidebar":{"bottomGroup":{"collapsed":false,"tab":0}}}' > "$1"`,
            "seed", testCase.sandboxPath];
        seedProc.running = true;
        tryCompare(seedProc, "running", false, 5000);

        Persistent.filePath = testCase.sandboxPath;
        for (let i = 0; i < 50; ++i) {
            if (Persistent.states.sidebar.bottomGroup.tab === 0
                && Persistent.states.sidebar.bottomGroup.collapsed === false) break;
            wait(100);
        }
        compare(Persistent.states.sidebar.bottomGroup.tab, 0, "sandbox tab must load");
        compare(Persistent.states.sidebar.bottomGroup.collapsed, false, "sandbox collapse state must load");
    }

    function leaveSandbox() {
        Persistent.filePath = testCase.savedPath;
        for (let i = 0; i < 50; ++i) {
            if (Persistent.states.sidebar.bottomGroup.tab === testCase.savedTab
                && Persistent.states.sidebar.bottomGroup.collapsed === testCase.savedCollapsed) break;
            wait(100);
        }
    }

    // The calendar widget is the only item in the tree carrying both the
    // `monthShift` and `calendarLayout` properties. Walking the visual tree
    // keeps the test black-box: it needs no test-only alias in production.
    function findCalendar(obj) {
        if (obj === null || obj === undefined) return null;
        if (obj.monthShift !== undefined && obj.calendarLayout !== undefined) return obj;
        const kids = obj.children || [];
        for (let i = 0; i < kids.length; ++i) {
            const found = findCalendar(kids[i]);
            if (found !== null) return found;
        }
        return null;
    }

    // Loader.source is assigned through a Behavior/TabSwitchAnim, so the
    // widget appears a few event-loop turns after the component is created.
    function waitForCalendar() {
        for (let i = 0; i < 40; ++i) {
            const item = findCalendar(testCase.group);
            if (item !== null) return item;
            wait(50);
        }
        return null;
    }

    function init() {
        enterSandbox();
        const component = Qt.createComponent("modules/ii/sidebarRight/BottomWidgetGroup.qml");
        compare(component.status, Component.Ready,
            "BottomWidgetGroup failed to load: " + component.errorString());
        testCase.group = component.createObject(null);
        verify(testCase.group !== null, "BottomWidgetGroup must be created");
    }

    function cleanup() {
        if (testCase.group !== null) testCase.group.destroy();
        testCase.group = null;
        leaveSandbox();
    }

    // The card must report its height immediately in both states. The only
    // collapse animation lives in ReorderableColumn's slot; a card-level
    // `Behavior on implicitHeight` would make the slot chase a moving target
    // and leave the card tall (empty on collapse, overlapping the header on
    // expand) for an extra animation step.
    function test_collapsed_height_is_reported_immediately() {
        verify(testCase.group.implicitHeight >= 350,
            "the card must start at its expanded height");
        Persistent.states.sidebar.bottomGroup.collapsed = true;
        compare(testCase.group.collapsed, true, "the card must reflect the collapsed state");
        verify(testCase.group.implicitHeight <= 60,
            "collapsed height must be reported at once, without a nested card animation");
        Persistent.states.sidebar.bottomGroup.collapsed = false;
        verify(testCase.group.implicitHeight >= 350,
            "expanded height must be reported at once, without a nested card animation");
    }

    // While the slot height animates, the content row can be smaller than the
    // calendar grid it holds. The row is anchored below the header, so it must
    // clip its children or the centred grid paints over the header text.
    function test_content_row_clips_under_header() {
        compare(testCase.group.contentRow?.clip, true,
            "the content row must clip while the card height animates");
    }

    function test_calendar_widget_survives_collapse_and_expand() {
        const first = waitForCalendar();
        verify(first !== null, "the calendar widget must load initially");
        if (first === null) return;
        first.objectName = "calendarInstanceProbe";

        // A collapse must only hide the row; the Loader item stays alive.
        Persistent.states.sidebar.bottomGroup.collapsed = true;
        compare(testCase.group.collapsed, true, "the card must reflect the collapsed state");
        wait(250);

        const whileCollapsed = findCalendar(testCase.group);
        verify(whileCollapsed !== null, "the calendar widget must be retained while collapsed");
        if (whileCollapsed === null) return;
        verify(whileCollapsed === first, "collapse must not replace the loaded calendar widget");

        Persistent.states.sidebar.bottomGroup.collapsed = false;
        compare(testCase.group.collapsed, false, "the card must reflect the expanded state");
        wait(250);

        const after = findCalendar(testCase.group);
        verify(after !== null, "the calendar widget must still be loaded after expand");
        if (after === null) return;

        compare(String(after.objectName), "calendarInstanceProbe",
            "collapse/expand must not recreate the calendar widget");
        verify(after === first, "the loaded item must be the same object after collapse/expand");

        // State held by the widget survives the round trip too.
        first.monthShift = 2;
        Persistent.states.sidebar.bottomGroup.collapsed = true;
        wait(150);
        Persistent.states.sidebar.bottomGroup.collapsed = false;
        wait(150);
        const again = findCalendar(testCase.group);
        verify(again !== null, "the calendar widget must still be loaded after a second round trip");
        if (again === null) return;
        compare(again.monthShift, 2, "the calendar's navigation state must survive collapse/expand");
    }
}
