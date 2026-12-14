import QtQuick
import QtTest
import Quickshell
import qs.modules.common.functions
import qs.services

/**
 * Compositor detection must not depend on XDG_CURRENT_DESKTOP alone. A live
 * Hyprland session started from SDDM exports DESKTOP_SESSION=hyprland and
 * HYPRLAND_INSTANCE_SIGNATURE but no XDG desktop variables, which used to make
 * WM.compositor read "unknown" and disable every shell shortcut.
 */
TestCase {
    id: testCase
    name: "CompositorDetect"
    when: true

    function envOf(values) {
        return key => values[key] ?? "";
    }

    function test_xdg_current_desktop_hyprland() {
        compare(CompositorDetect.detect(envOf({ XDG_CURRENT_DESKTOP: "Hyprland" })), "hyprland");
    }

    function test_xdg_session_desktop_niri() {
        compare(CompositorDetect.detect(envOf({ XDG_SESSION_DESKTOP: "niri" })), "niri");
    }

    function test_desktop_session_is_honoured() {
        compare(CompositorDetect.detect(envOf({ DESKTOP_SESSION: "hyprland" })), "hyprland");
    }

    function test_desktop_session_is_case_insensitive() {
        compare(CompositorDetect.detect(envOf({ DESKTOP_SESSION: "HyPRlAND" })), "hyprland");
    }

    function test_live_sso_env_without_xdg_desktop_vars() {
        const env = envOf({
            DESKTOP_SESSION: "hyprland",
            XDG_SESSION_TYPE: "wayland",
            HYPRLAND_INSTANCE_SIGNATURE: "11cbc6c5_1796005878_412228165"
        });
        compare(CompositorDetect.detect(env), "hyprland");
    }

    function test_hyprland_signature_alone() {
        compare(CompositorDetect.detect(envOf({ HYPRLAND_INSTANCE_SIGNATURE: "abc" })), "hyprland");
    }

    function test_niri_socket_alone() {
        compare(CompositorDetect.detect(envOf({ NIRI_SOCKET: "/run/user/1000/niri.sock" })), "niri");
    }

    function test_sway_socket_alone() {
        compare(CompositorDetect.detect(envOf({ SWAYSOCK: "/run/user/1000/sway.sock" })), "sway");
    }

    function test_mango_socket_alone() {
        compare(CompositorDetect.detect(envOf({ MANGO_SOCKET: "/run/user/1000/mango.sock" })), "mango");
    }

    function test_hyprland_wins_when_several_markers_are_present() {
        const env = envOf({ NIRI_SOCKET: "/run/niri.sock", HYPRLAND_INSTANCE_SIGNATURE: "abc" });
        compare(CompositorDetect.detect(env), "hyprland");
    }

    function test_unknown_without_any_marker() {
        compare(CompositorDetect.detect(envOf({ XDG_SESSION_TYPE: "wayland" })), "unknown");
    }

    function test_wm_matches_the_detector_in_the_real_session() {
        // The hosted shell inherits the live session environment, which is
        // exactly the environment that used to make WM.compositor "unknown".
        // WM normalises a marker-less environment to "hyprland" because it
        // falls back to the Hyprland backend (see WM.qml Component.onCompleted),
        // and a hosted run may have no session markers at all.
        const detected = CompositorDetect.detect(key => Quickshell.env(key));
        const expected = detected === "unknown" ? "hyprland" : detected;
        compare(WM.compositor, expected);
        compare(WM.isHyprland, expected === "hyprland");
    }
}
