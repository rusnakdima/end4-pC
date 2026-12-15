pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.modules.common
import qs.services

/**
 * Keeps the compositor blur on the shell's own windows and off everywhere
 * else, for the "Blur native windows only" option.
 *
 * Hyprland can only add blur globally and take it away per window: there is
 * no positive per-window blur rule, and its rule regex has no negative
 * matching (verified on 0.57.2 - a lookahead pattern never matches). A rule
 * therefore cannot say "every window except quickshell". This service says
 * it instead: it reads the client list and dispatches `set_prop no_blur` on
 * each window, which the compositor applies immediately (a window rule only
 * runs when a window is created). The addresses it switched off are kept in
 * Persistent, so the blur is handed back when the option goes away or the
 * shell restarts.
 *
 * Layer surfaces (bar, panels, Alt-Tab, popups) are not toplevels: window
 * properties never touch them, and their blur comes from the layer rules of
 * the Hyprland config. The shell's own toplevel windows (Settings, Dashboard,
 * detached sidebar) are handed their blur back explicitly: the end4 Hyprland
 * config no_blurs every toplevel at creation, and only the shell knows which
 * ones are its glass windows.
 */
Singleton {
    id: root

    readonly property bool supported: WM.compositor === "hyprland"
    readonly property bool enabled: Config.ready
        && (Config.options?.hyprland?.decoration?.blur?.nativeOnly ?? false)

    // The shell's own toplevel windows all run under Quickshell's app id.
    readonly property string shellWindowClass: "org.quickshell"

    // Coalesces the dispatches: one client list read per burst of events.
    Timer {
        id: applyTimer
        interval: 250
        onTriggered: root.fetchClients()
    }

    function scheduleApply() {
        if (!root.supported) return;
        // The shell's own windows always need their blur asserted, so a
        // window event always warrants one client list read.
        applyTimer.restart();
    }

    Process {
        id: clientsProc
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.applyPlan(JSON.parse(text));
                } catch (error) {
                    console.error("[NativeBlur] could not read the client list:", error);
                }
            }
        }
    }

    function fetchClients() {
        if (!root.supported) return;
        clientsProc.running = false;
        clientsProc.running = true;
    }

    // ------------------------------------------------------------------
    // Decision logic. Pure, so tst_NativeBlur.qml can assert it.
    // ------------------------------------------------------------------

    // Whether this client is one of the shell's own windows.
    function isShellWindow(win) {
        return String(win?.class ?? "") === root.shellWindowClass;
    }

    // What one client list read means. `enable` lists the shell windows that
    // have to keep their blur, `disable` the windows that have to lose it,
    // `restore` the ones that get it back, and `owned` is the address set
    // afterwards. A window that closed is dropped from `owned`, and a shell
    // window is never in it.
    function blurPlan(clients, enabled, owned) {
        const alive = new Set((clients ?? []).map(win => win.address));
        const ownedSet = new Set((owned ?? []).filter(address => alive.has(address)));
        const enable = [];
        const disable = [];
        const restore = [];
        for (const win of clients ?? []) {
            if (root.isShellWindow(win)) {
                // The compositor no_blurs every toplevel at creation: hand
                // the blur back, and drop a stale owned entry for it.
                enable.push(win.address);
                ownedSet.delete(win.address);
            } else if (enabled) {
                disable.push(win.address);
                ownedSet.add(win.address);
            } else if (ownedSet.has(win.address)) {
                restore.push(win.address);
                ownedSet.delete(win.address);
            }
        }
        return { "enable": enable, "disable": disable, "restore": restore, "owned": Array.from(ownedSet) };
    }

    function applyPlan(clients) {
        if (!root.supported) return;
        const plan = root.blurPlan(clients, root.enabled, root.owned());
        for (const address of plan.enable) root.setNoBlur(address, false);
        for (const address of plan.disable) root.setNoBlur(address, true);
        for (const address of plan.restore) root.setNoBlur(address, false);
        if (plan.owned.join("\n") !== root.owned().join("\n")) root.setOwned(plan.owned);
    }

    // The dispatch takes an explicit value, so a repeated reconcile never
    // flips a window that is already in the wanted state.
    function setNoBlur(address, disabled) {
        if (!address) return;
        Hyprland.dispatch(`hl.dsp.window.set_prop({ window = "address:${address}", prop = "no_blur", value = "${disabled ? "1" : "0"}" })`);
    }

    // The windows this service switched the blur off for. They live in the
    // session state so a shell that restarts still knows which windows to
    // hand back to the global blur.
    function owned() {
        return Array.from(Persistent.states.nativeBlur.owned ?? []);
    }

    function setOwned(list) {
        Persistent.states.nativeBlur.owned = list;
    }

    onEnabledChanged: root.scheduleApply()

    Connections {
        target: Hyprland
        enabled: root.supported
        function onRawEvent(event) {
            if (event.name === "openwindow" || event.name === "closewindow") root.scheduleApply();
        }
    }
}
