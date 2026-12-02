import QtQuick
import QtTest
import qs.modules.common.widgets

/**
 * The sidebar's reorderable column: layout math and the drag state the panel
 * uses to lock scrolling while a section is held. The drag-state assertion is
 * the point of this file: if `dragActive` is wrong, the surrounding Flickable
 * keeps scrolling under the pointer instead of moving only the section.
 */
TestCase {
    id: testCase
    name: "ReorderableColumn"
    when: true

    property var column: null

    Component {
        id: columnComponent
        ReorderableColumn {
            width: 400
            height: 900
            itemSpacing: 10
            order: ["banner", "quickToggles", "sliders", "media", "bottom"]
        }
    }

    function init() {
        testCase.column = null;
        if (columnComponent.status === Component.Ready)
            testCase.column = columnComponent.createObject(null);
        if (testCase.column !== null) {
            // Seed the heights the delegates would report. Set after creation
            // because each delegate reports its (zero, here) implicit height
            // on completion and would otherwise overwrite the seed.
            testCase.column.heightMap = ({
                "banner": 200,
                "quickToggles": 300,
                "sliders": 80,
                "media": 140,
                "bottom": 60
            });
        }
    }

    function cleanup() {
        if (testCase.column !== null) {
            testCase.column.destroy();
            testCase.column = null;
        }
    }

    function test_it_loads_in_the_engine() {
        compare(columnComponent.status, Component.Ready, columnComponent.errorString());
        verify(testCase.column !== null, "ReorderableColumn failed to create");
    }

    function test_layout_uses_the_reported_section_heights() {
        const c = testCase.column;
        verify(c !== null, "the column did not create");
        compare(c.shownKeys().join(","), "banner,quickToggles,sliders,media,bottom");
        compare(c.contentHeight, 200 + 300 + 80 + 140 + 60 + 4 * 10);
        compare(c.yForKey("media"), 200 + 10 + 300 + 10 + 80 + 10);
    }

    function test_center_lookup_finds_the_slot_under_the_pointer() {
        const c = testCase.column;
        verify(c !== null, "the column did not create");
        compare(c.indexAtCenter(100), 0);
        compare(c.indexAtCenter(350), 1);
        compare(c.indexAtCenter(550), 2);
        compare(c.indexAtCenter(670), 3);
    }

    function test_move_key_reorders_and_makes_room_for_the_gap() {
        const c = testCase.column;
        verify(c !== null, "the column did not create");
        c.moveKey("media", 0);
        compare(c.workingOrder.join(","), "media,banner,quickToggles,sliders,bottom");
        compare(c.yForKey("banner"), 140 + 10);
    }

    function test_drag_active_tracks_the_held_section() {
        const c = testCase.column;
        verify(c !== null, "the column did not create");

        // The sidebar binds its Flickable's interactive property to this:
        // scrolling must be locked for exactly as long as a section is held.
        c.editMode = true;
        compare(c.dragActive, false);

        c.draggingKey = "media";
        compare(c.dragActive, true);

        c.draggingKey = "";
        compare(c.dragActive, false);
    }
}
