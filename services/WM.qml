pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common.functions

Singleton {
    id: root

    // Assignable: if no marker is present but the Hyprland backend fallback is
    // used below, the string is normalised so every compositor gate agrees
    // with the backend that is actually running.
    property string compositor: detectCompositor()
    readonly property bool isHyprland: root.compositor === "hyprland"
    property QtObject backend: null

    function switchWorkspaceRelative(direction) { backend?.switchWorkspaceRelative(direction) }

    function detectCompositor() {
        return CompositorDetect.detect(key => Quickshell.env(key));
    }

    Component { id: hyprlandComp; HyprlandBackend {} }
    Component { id: niriComp; NiriBackend {} }
    // Component { id: swayComp; SwayBackend {} }
    // Component { id: mangoComp; MangoBackend {} }

    Component.onCompleted: {
        switch (root.compositor) {
        case "hyprland": backend = hyprlandComp.createObject(root); break;
        case "niri":     backend = niriComp.createObject(root); break;
        // case "sway":  backend = swayComp.createObject(root); break;
        // case "mango": backend = mangoComp.createObject(root); break;
        default:
            console.warn("[WM] Unknown compositor, falling back to the Hyprland backend");
            // Keep the gate string in sync with the backend we just chose.
            // Without this, GlobalShortcut and HyprlandData stay disabled even
            // though the Hyprland backend is alive and working.
            root.compositor = "hyprland";
            backend = hyprlandComp.createObject(root);
        }
    }

    // Proxies
    readonly property var windowList: backend?.windowList ?? []
    readonly property var workspaces: backend?.workspaces ?? []
    readonly property var workspaceById: backend?.workspaceById ?? ({})
    readonly property var activeWorkspace: backend?.activeWorkspace ?? null
    readonly property var monitors: backend?.monitors ?? []
    readonly property var focusedMonitor: backend?.focusedMonitor ?? null

    // Single compositor-aware entry point for screen zones. Both backends
    // expose focusedMonitor.name (Hyprland: Hyprland.focusedMonitor, Niri:
    // resolved from the focused workspace output). Falls back to the first
    // screen when no monitor is focused or the name has no ShellScreen yet.
    readonly property var focusedScreen: {
        const name = root.focusedMonitor?.name ?? null;
        return Quickshell.screens.find(s => s.name === name)
            ?? Quickshell.screens[0]
            ?? null;
    }

    function focusWindow(id) { backend?.focusWindow(id) }
    function focusMonitor(name) { backend?.focusMonitor(name) }
    function closeWindow(id) { backend?.closeWindow(id) }
    function switchWorkspace(id) { backend?.switchWorkspace(id) }
    function moveWindowToWorkspace(id, wsId) { backend?.moveWindowToWorkspace(id, wsId) }
    function monitorFor(screen) { return backend?.monitorFor(screen) ?? null }
    function activeWorkspaceForMonitor(monitorName) { return backend?.activeWorkspaceForMonitor(monitorName) ?? null }
    function biggestWindowForWorkspace(wsId) { return backend?.biggestWindowForWorkspace(wsId) ?? null }
    function fullscreenOnMonitor(monitorName) { return backend?.fullscreenOnMonitor(monitorName) ?? false }
    function monitorGeometry(screen) { return backend?.monitorGeometry(screen) ?? { x: 0, y: 0, scale: 1 } }
}
