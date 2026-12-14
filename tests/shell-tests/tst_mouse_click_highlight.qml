import QtQuick
import QtTest
import Quickshell
import qs.modules.common
import qs.services

TestCase {
    id: testCase
    name: "MouseClickHighlight"
    when: true

    // A real click in the live session would bump the shared sequence counter
    // mid-test. Arming capture unloads every global shortcut handler, so only
    // this test's direct activate() calls publish clicks.
    function init() {
        GlobalStates.keybindCaptureArmed = true;
    }

    function cleanup() {
        GlobalStates.keybindCaptureArmed = false;
    }

    function test_disabled_ignores_click() {
        Config.options.overlay.mouseClickRipple = false;
        const before = MouseClickHighlight.sequence;
        MouseClickHighlight.activate("left");
        wait(250);
        compare(MouseClickHighlight.sequence, before);
    }

    function test_enabled_emits_a_sequence_per_click() {
        Config.options.overlay.mouseClickRipple = true;
        const before = MouseClickHighlight.sequence;
        MouseClickHighlight.activate("left");
        wait(400);
        compare(MouseClickHighlight.sequence, before + 1);
        compare(MouseClickHighlight.button, "left");
        MouseClickHighlight.activate("right");
        wait(400);
        compare(MouseClickHighlight.sequence, before + 2);
        compare(MouseClickHighlight.button, "right");
        Config.options.overlay.mouseClickRipple = false;
    }

    function test_gesture_buttons_are_published_separately() {
        Config.options.overlay.mouseClickRipple = true;
        const before = MouseClickHighlight.sequence;
        for (const button of ["finger3", "finger4", "finger5"]) {
            MouseClickHighlight.activate(button);
            wait(400);
            compare(MouseClickHighlight.button, button);
        }
        compare(MouseClickHighlight.sequence, before + 3);
        Config.options.overlay.mouseClickRipple = false;
    }

    function test_toggle_flips_the_same_option() {
        Config.options.overlay.mouseClickRipple = false;
        MouseClickHighlight.toggle();
        compare(Config.options.overlay.mouseClickRipple, true);
        MouseClickHighlight.toggle();
        compare(Config.options.overlay.mouseClickRipple, false);
    }
}
