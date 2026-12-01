pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

// Drop target for avatar images. It installs the dropped file into the
// avatar folder and reports the installed path; each surface decides what
// to do with that path (normally select it as the current avatar).
DropArea {
    id: root

    property string folder: ""
    readonly property string homePath: FileUtils.trimFileProtocol(Directories.home)
    // The dialog command is a seam for test doubles and alternative pickers.
    property var pickerCommand: ["kdialog", "--getopenfilename", homePath + "/Pictures",
        "image/png image/jpg image/jpeg image/webp"]

    signal avatarInstalled(string path)
    signal installFailed(string reason)

    keys: ["text/uri-list"]

    onEntered: drag => { drag.accepted = root.acceptsUrls(drag.urls); }
    onDropped: drop => {
        if (!root.acceptsUrls(drop.urls)) return;
        root.installFromUrl(drop.urls[0]);
        drop.accept(Qt.CopyAction);
    }

    function acceptsUrls(urls) {
        if (urls.length !== 1) return false;
        const url = decodeURIComponent(String(urls[0]));
        return /^file:\/\//.test(url) && /\.(png|svg|jpe?g|webp)$/i.test(url);
    }

    function expandedFolder() {
        const raw = String(root.folder ?? "").trim();
        if (raw === "") return "";
        if (raw === "~") return root.homePath;
        if (raw.startsWith("~/")) return root.homePath + raw.slice(1);
        if (raw.startsWith("/")) return raw;
        return root.homePath + "/" + raw;
    }

    function installFromUrl(url) {
        root.installFromPath(decodeURIComponent(FileUtils.trimFileProtocol(String(url))));
    }

    function installFromPath(path) {
        installProc.command = [
            FileUtils.trimFileProtocol(Directories.scriptPath) + "/profile/install-avatar.sh",
            path,
            root.expandedFolder()
        ];
        installProc.running = true;
    }

    function pickFile() {
        pickerProc.command = root.pickerCommand;
        pickerProc.running = true;
    }

    Process {
        id: pickerProc
        stdout: StdioCollector { id: pickerOut }
        onExited: (code) => {
            if (code !== 0) return;
            const lines = pickerOut.text.trim().split("\n");
            const path = lines[lines.length - 1];
            if (path !== "") root.installFromPath(path);
        }
    }

    Process {
        id: installProc
        stdout: StdioCollector { id: installOut }
        stderr: StdioCollector { id: installErr }
        onExited: (code) => {
            if (code === 0 && installOut.text.trim() !== "") {
                const lines = installOut.text.trim().split("\n");
                root.avatarInstalled(lines[lines.length - 1]);
            } else {
                const lines = installErr.text.trim().split("\n");
                root.installFailed(lines[lines.length - 1] || "Could not install avatar");
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        z: 1
        visible: root.containsDrag
        radius: Appearance.rounding.normal
        color: Appearance.colors.colPrimaryContainer
        opacity: 0.16
        border.width: 2
        border.color: Appearance.colors.colPrimary
    }
}
