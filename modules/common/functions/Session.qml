pragma Singleton
import Quickshell
import qs.services
import qs.modules.common

Singleton {
    id: root

    function closeAllWindows() {
        HyprlandData.windowList.map(w => w.pid).forEach(pid => {
            Quickshell.execDetached(["kill", pid]);
        });
    }

    function changePassword() {
        Quickshell.execDetached(["bash", "-c", `${Config.options.apps.changePassword}`]);
    }

    function lock() {
        Quickshell.execDetached(["qs", "-c", "end4-pC", "ipc", "call", "lock", "activate"]);
    }

    function suspend() {
        Quickshell.execDetached(["bash", "-c", "systemctl suspend || loginctl suspend"]);
    }

    // Snapshot first when the user asked to reopen windows, then close them.
    // Sleep/hibernate keep the session alive and never come through here.
    function prepareExit(callback: var): void {
        if (WM.compositor === "hyprland")
            SessionRestore.prepareExit(SessionRestore.restoreOnStart, callback);
        else
            callback();
    }

    function logout() {
        prepareExit(() => {
            closeAllWindows();
            if (WM.compositor === "niri") {
                Quickshell.execDetached(["niri", "msg", "action", "quit"]);
            } else {
                Quickshell.execDetached(["pkill", "-i", "Hyprland"]);
            }
        });
    }

    function launchTaskManager() {
        Quickshell.execDetached(["bash", "-c", `${Config.options.apps.taskManager}`]);
    }

    function hibernate() {
        Quickshell.execDetached(["bash", "-c", `systemctl hibernate || loginctl hibernate`]);
    }

    function poweroff() {
        prepareExit(() => {
            closeAllWindows();
            Quickshell.execDetached(["bash", "-c", `systemctl poweroff || loginctl poweroff`]);
        });
    }

    function reboot() {
        prepareExit(() => {
            closeAllWindows();
            Quickshell.execDetached(["bash", "-c", `reboot || loginctl reboot`]);
        });
    }

    function rebootToFirmware() {
        prepareExit(() => {
            closeAllWindows();
            Quickshell.execDetached(["bash", "-c", `systemctl reboot --firmware-setup || loginctl reboot --firmware-setup`]);
        });
    }
}
