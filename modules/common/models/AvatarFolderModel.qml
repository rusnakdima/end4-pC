import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import qs.modules.common.functions

// The images of an avatar folder, minus the avatars the user removed.
//
// Removal is a record: `hiddenAvatars` holds absolute paths and the files
// stay on disk, so clearing the record brings the avatars back. Surfaces
// bind both properties to Config.options.profile and render `avatars`.
Item {
    id: root

    property string folder: ""
    property var hiddenAvatars: []

    // [{ fileName, filePath }] in the folder model's order. Assigning a
    // plain array rebuilds the model for every view bound to it.
    property var avatars: []
    readonly property int count: avatars.length

    readonly property string expandedFolder: root.expandFolder(root.folder)

    // Same ~ and relative spelling as AvatarDropArea, so the list shows the
    // folder an installed avatar actually lands in.
    function expandFolder(path) {
        const raw = String(path ?? "").trim();
        if (raw === "") return "";
        const home = String(Quickshell.env("HOME") ?? "");
        if (raw === "~") return home;
        if (raw.startsWith("~/")) return home + raw.slice(1);
        if (raw.startsWith("/")) return raw;
        return home + "/" + raw;
    }

    function cleanPath(url) {
        return FileUtils.trimFileProtocol(String(url ?? ""));
    }

    function isHidden(path) {
        return (root.hiddenAvatars ?? []).some(hidden => String(hidden) === path);
    }

    // The hidden list after removing `path`; the caller persists it.
    function withoutAvatar(path) {
        const list = (root.hiddenAvatars ?? []).filter(hidden => String(hidden) !== path);
        list.push(path);
        return list;
    }

    function rebuild() {
        const entries = [];
        for (let i = 0; i < folderModel.count; ++i) {
            const filePath = root.cleanPath(folderModel.get(i, "filePath"));
            if (root.isHidden(filePath)) continue;
            entries.push({ fileName: String(folderModel.get(i, "fileName")), filePath: filePath });
        }
        root.avatars = entries;
    }

    onFolderChanged: root.rebuild()
    onHiddenAvatarsChanged: root.rebuild()

    FolderListModel {
        id: folderModel
        folder: root.expandedFolder !== "" ? Qt.resolvedUrl(root.expandedFolder) : ""
        showDirs: false
        nameFilters: ["*.png", "*.PNG", "*.svg", "*.SVG", "*.jpg", "*.JPG",
            "*.jpeg", "*.JPEG", "*.webp", "*.WEBP"]
        onCountChanged: root.rebuild()
    }
}
