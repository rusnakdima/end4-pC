import QtQuick
import QtTest
import qs.services

/**
 * The native-only blur keeps the compositor blur on the shell's windows and
 * takes it away from every other toplevel. Hyprland has no negative rule
 * matching, so the decision is made here, per window, from the client list.
 * Only the pure helpers are asserted: the dispatches need a live compositor.
 */
TestCase {
    id: testCase
    name: "NativeBlur"
    when: true

    function client(address, winClass) {
        return { "address": address, "class": winClass };
    }

    function test_a_shell_window_is_recognised_by_its_class() {
        compare(NativeBlur.isShellWindow(client("0x1", "org.quickshell")), true);
        compare(NativeBlur.isShellWindow(client("0x2", "kitty")), false);
        compare(NativeBlur.isShellWindow(null), false);
    }

    function test_enabling_disables_blur_for_every_app_window() {
        const plan = NativeBlur.blurPlan(
            [client("0x1", "kitty"), client("0x2", "org.quickshell"), client("0x3", "zen")],
            true, []);
        compare(plan.enable.join(","), "0x2");
        compare(plan.disable.join(","), "0x1,0x3");
        compare(plan.restore.length, 0);
        compare(plan.owned.join(","), "0x1,0x3");
    }

    function test_the_shell_windows_are_never_owned() {
        // A shell window that was switched off before (an older shell build
        // or a stale address list) gets the blur back, not another disable.
        const plan = NativeBlur.blurPlan([client("0x2", "org.quickshell")], true, ["0x2"]);
        compare(plan.enable.join(","), "0x2");
        compare(plan.disable.length, 0);
        compare(plan.restore.length, 0);
        compare(plan.owned.length, 0);
    }

    function test_the_shell_window_keeps_its_blur_with_the_option_off() {
        // The compositor no_blurs every toplevel whether the option is on or
        // off; the shell's own glass windows are always the exception.
        const plan = NativeBlur.blurPlan([client("0x2", "org.quickshell")], false, []);
        compare(plan.enable.join(","), "0x2");
        compare(plan.disable.length, 0);
        compare(plan.restore.length, 0);
    }

    function test_disabling_hands_every_owned_window_back() {
        const plan = NativeBlur.blurPlan(
            [client("0x1", "kitty"), client("0x3", "zen")], false, ["0x1", "0x3"]);
        compare(plan.enable.length, 0);
        compare(plan.disable.length, 0);
        compare(plan.restore.join(","), "0x1,0x3");
        compare(plan.owned.length, 0);
    }

    function test_a_closed_window_is_dropped_from_the_owned_list() {
        const plan = NativeBlur.blurPlan([client("0x1", "kitty")], false, ["0x1", "0xdead"]);
        compare(plan.enable.length, 0);
        compare(plan.restore.join(","), "0x1");
        compare(plan.owned.length, 0);
    }

    function test_the_plan_does_not_mutate_the_caller_list() {
        const owned = ["0x1"];
        NativeBlur.blurPlan([client("0x1", "kitty"), client("0x2", "zen")], true, owned);
        compare(owned.join(","), "0x1");
    }
}
