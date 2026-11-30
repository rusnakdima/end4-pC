pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

/**
 * Pure compositor detection shared by WM and its tests.
 *
 * detect() receives a getEnv(key) callback instead of reading the environment
 * itself, so the exact environment shape of a live session can be reproduced
 * in a unit test.
 *
 * XDG_CURRENT_DESKTOP / XDG_SESSION_DESKTOP are not set by every launcher. A
 * Hyprland session started from SDDM exports DESKTOP_SESSION=hyprland and
 * HYPRLAND_INSTANCE_SIGNATURE instead. The runtime markers are the last word:
 * they are the same values Quickshell.Hyprland uses to reach the compositor,
 * so a marked session is always a real one.
 */
Singleton {
    id: root

    function detect(getEnv): string {
        const env = typeof getEnv === "function" ? getEnv : (() => "");
        const value = key => String(env(key) ?? "").toLowerCase();

        const desktop = value("XDG_CURRENT_DESKTOP");
        const session = value("XDG_SESSION_DESKTOP");
        const desktopSession = value("DESKTOP_SESSION");
        const combined = `${desktop} ${session} ${desktopSession}`;

        if (combined.includes("hyprland")) return "hyprland";
        if (combined.includes("niri")) return "niri";
        if (combined.includes("sway")) return "sway";
        if (combined.includes("mango")) return "mango";

        if (value("HYPRLAND_INSTANCE_SIGNATURE") !== "") return "hyprland";
        if (value("NIRI_SOCKET") !== "") return "niri";
        if (value("SWAYSOCK") !== "") return "sway";
        if (value("MANGO_SOCKET") !== "" || value("MANGO_SWAY_SOCKET") !== "") return "mango";

        return "unknown";
    }
}
