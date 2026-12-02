import QtQuick
import QtTest
import "KeyboardLayoutCycle.js" as Cycle

TestCase {
    name: "KeyboardLayoutCycle"
    when: true

    function test_forward_steps_one_layout_and_wraps() {
        const codes = ["us", "ru", "de"];
        compare(Cycle.nextCode(codes, "us", 1), "ru");
        compare(Cycle.nextCode(codes, "ru", 1), "de");
        compare(Cycle.nextCode(codes, "de", 1), "us");
    }

    function test_backward_steps_one_layout_and_wraps() {
        const codes = ["us", "ru", "de"];
        compare(Cycle.nextCode(codes, "us", -1), "de");
        compare(Cycle.nextCode(codes, "ru", -1), "us");
        compare(Cycle.nextCode(codes, "de", -1), "ru");
    }

    function test_two_layouts_toggle_in_both_directions() {
        compare(Cycle.nextCode(["us", "ru"], "us", 1), "ru");
        compare(Cycle.nextCode(["us", "ru"], "ru", 1), "us");
        compare(Cycle.nextCode(["us", "ru"], "us", -1), "ru");
    }

    function test_active_code_match_ignores_case_and_spaces() {
        compare(Cycle.nextCode([" us ", "RU"], "us", 1), "RU");
        compare(Cycle.nextCode(["us", "ru"], " US ", -1), "ru");
    }

    function test_unknown_or_missing_active_starts_at_the_first_layout() {
        compare(Cycle.nextCode(["us", "ru"], "zz", 1), "us");
        compare(Cycle.nextCode(["us", "ru"], "", -1), "us");
    }

    function test_empty_and_single_layout_lists_have_no_step() {
        compare(Cycle.nextCode([], "us", 1), "");
        compare(Cycle.nextCode(["us"], "us", 1), "us");
        compare(Cycle.nextCode(null, "us", -1), "");
    }
}
