import qs
import qs.modules.common
import qs.modules.common.models
import qs.modules.common.functions
import qs.services
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
pragma Singleton
pragma ComponentBehavior: Bound

/**
 * Provides a list of wallpapers and an "apply" action that calls the existing
 * switchwall.sh script. Pretty much a limited file browsing service.
 */
Singleton {
    id: root

    property string thumbgenScriptPath: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/thumbnails/thumbgen-venv.sh`
    property string generateThumbnailsMagickScriptPath: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/thumbnails/generate-thumbnails-magick.sh`
    function getCleanDirPath(path) {
        if (!path) return "";
        return FileUtils.trimFileProtocol(path.toString()).replace(/\/+$/, "");
    }

    // A plain Image cannot decode a video, so every surface that shows the
    // wallpaper as an image resolves the path first. Videos are shown through
    // the thumbnail of the current wallpaper, every other video through the
    // freedesktop thumbnail cache. Both paths are derived at runtime, nothing
    // is hardcoded.
    function displayPathFor(path: string): string {
        if (!path) return "";
        if (!Images.isVideoPath(path)) return path;

        const trimmed = FileUtils.trimFileProtocol(path);
        const current = FileUtils.trimFileProtocol(Config.options?.background?.wallpaperPath ?? "");
        if (trimmed === current) {
            const thumb = FileUtils.trimFileProtocol(Config.options?.background?.thumbnailPath ?? "");
            if (thumb) return thumb;
        }
        return freedesktopThumbnailPath(trimmed);
    }

    // The freedesktop thumbnail cache is filled on demand by ThumbnailImage.
    function freedesktopThumbnailPath(path: string): string {
        const resolved = FileUtils.trimFileProtocol(`${Qt.resolvedUrl(path)}`);
        const encoded = resolved.split("/").map(part => encodeURIComponent(part)).join("/");
        const hash = Qt.md5(`file://${encoded}`);
        return `${Directories.genericCache}/thumbnails/large/${hash}.png`;
    }

    property alias directory: folderModel.folder
    readonly property string effectiveDirectory: getCleanDirPath(folderModel.folder)
    property url defaultFolder: Qt.resolvedUrl(`${Directories.pictures}/Wallpapers`)
    property alias folderModel: folderModel // Expose for direct binding when needed
    property alias wallpaperModel: wallpaperModel
    property string sortMode: Config.options.wallpaperSelector?.sortMode || "custom"
    onSortModeChanged: debounceFilterTimer.restart()
    property var orderMap: ({})
    property bool orderLoaded: false
    property string searchQuery: ""
    readonly property list<string> extensions: [
        "jpg", "jpeg", "png", "webp", "avif", "bmp", "svg",
        "mp4", "webm", "mkv", "avi", "mov", "gif", "m4v", "wmv", "flv", "ogv", "3gp", "qt"
    ]
    property list<string> wallpapers: [] // List of absolute file paths (without file://)
    readonly property bool thumbnailGenerationRunning: thumbgenProc.running
    property real thumbnailGenerationProgress: 0
    property string previewPath: ""  // Set during arrow navigation; empty by default
    // A previewed video is played by the wallpaper player itself, and its
    // still frame is generated for the case where no player runs. Every
    // writer of previewPath (click, keyboard, presets) passes this hook.
    onPreviewPathChanged: {
        if (root.previewPath.length > 0 && Images.isVideoPath(root.previewPath)) {
            LiveWallpaper.startVideoPreview(root.previewPath);
            // Generated for every previewed video regardless of the player
            // state: the still is what the desktop shows whenever the
            // preview's own query finds no player, and repeats are cached.
            root.ensureVideoStill(root.previewPath);
        } else {
            LiveWallpaper.stopVideoPreview();
            // Keep a frame that still describes what the desktop shows:
            // apply() records the new wallpaper in confirmedPath before it
            // drops the preview, so the adopted preview's frame survives and
            // the previous poster never flashes back for a frame.
            if (root.videoStillSource !== root.confirmedPath) {
                root.videoStillPath = "";
                root.videoStillSource = "";
            }
        }
    }
    property string confirmedPath: ""  // Holds confirmed path until config catches up

    signal changed()
    signal thumbnailGenerated(directory: string)
    signal thumbnailGeneratedFile(filePath: string)

    function load () {} // For forcing initialization

    function startPreview(path) {
        if (!path || path.length === 0) return;
        root.previewPath = path;
    }

    function stopPreview() {
        root.previewPath = "";
    }

    // ── Still frame of a previewed video ────────────────────────────────
    // Shown on the desktop while previewing a video when no wallpaper
    // player is running (the current wallpaper is an image). Same recipe
    // as switchwall's video poster: a frame a few seconds in, so the
    // preview never starts on a black first frame.
    property string videoStillPath: ""
    // Which clip videoStillPath belongs to. Without it a still left over
    // from an earlier preview could be served for a different clip.
    property string videoStillSource: ""

    // Directories.genericCache is an XDG URL ("file:///home/..."), not a
    // filesystem path. Handing that to ffmpeg and mkdir made them build a
    // literal "file:" directory tree in the shell's working directory and
    // write the frame there, while videoStillPath kept pointing at the URL
    // form — so the still never existed where the desktop looked for it and
    // the preview frame could never load.
    readonly property string cacheRootPath: FileUtils.trimFileProtocol(Directories.genericCache)

    function stillPathFor(path) {
        const resolved = FileUtils.trimFileProtocol(`${Qt.resolvedUrl(path)}`);
        const encoded = resolved.split("/").map(part => encodeURIComponent(part)).join("/");
        return `${root.cacheRootPath}/end4-pC/video-stills/${Qt.md5(`file://${encoded}`)}.jpg`;
    }

    // The still of `path`, or "" when it belongs to another clip or is not
    // generated yet. Surfaces use this instead of videoStillPath directly.
    function videoStillFor(path) {
        if (!path || path.length === 0) return "";
        return root.videoStillSource === path ? root.videoStillPath : "";
    }

    function ensureVideoStill(path) {
        const target = root.stillPathFor(path);
        root.videoStillSource = path;
        if (root.videoStillPath === target) return;
        // Already cutting this exact frame: adopting a preview that is still
        // being rendered must not restart ffmpeg for the same file.
        if (videoStillProc.running && videoStillProc.sourcePath === path) return;
        root.videoStillPath = "";
        videoStillProc.sourcePath = path;
        videoStillProc.running = false;
        videoStillProc.command = ["bash", "-c",
            `out="$1"; src="$2"; `
            + `if [ ! -s "$out" ]; then mkdir -p "$(dirname "$out")"; `
            + `for seek in 00:00:03 00:00:01 00:00:00; do `
            + `ffmpeg -y -ss "$seek" -i "$src" -frames:v 1 -vf "scale=1280:1280:force_original_aspect_ratio=decrease" "$out" >/dev/null 2>&1 && break; `
            + `done; fi; `
            + `[ -s "$out" ] && printf '%s' "$out"`, "_", target, path];
        videoStillProc.running = true;
    }

    Process {
        id: videoStillProc
        // Set by ensureVideoStill: a reply from a request that a newer one
        // replaced must not publish a frame for the wrong clip.
        property string sourcePath: ""
        stdout: StdioCollector {
            onStreamFinished: {
                const out = text.trim();
                if (videoStillProc.sourcePath !== root.videoStillSource) return;
                root.videoStillPath = out.length > 0 ? out : "";
                // The applied clip's poster is what the banner and Settings
                // show. Publish it through the config adapter too, instead of
                // waiting for switchwall's atomic overlay write.
                if (out.length > 0 && root.confirmedPath === root.videoStillSource
                        && Config.options.background.thumbnailPath !== out) {
                    Config.options.background.thumbnailPath = out;
                }
            }
        }
    }

    // Executions
    Process {
        id: applyProc
    }
    
    function openFallbackPicker(darkMode = Appearance.m3colors.darkmode, startDir = "") {
        const args = [Directories.wallpaperSwitchScriptPath, "--mode", darkMode ? "dark" : "light"];
        if (startDir !== "") {
            args.push("--start-dir", startDir);
        }
        Quickshell.execDetached(args);
    }

    function apply(path, darkMode = Appearance.m3colors.darkmode) {
        if (!path || path.length === 0) return;
        // switchwall updates user-overrides with an atomic rename. The
        // running shell's FileView watcher does not follow the replaced inode,
        // so the desktop, banner and Settings kept the previous path until a
        // restart. Publish the choice through the shell's own config adapter
        // first; it writes in place and updates every binding immediately.
        Config.options.background.wallpaperPath = path;
        // A preview of this exact wallpaper is already on screen — for a clip
        // the running player is even playing it. Adopting that preview is what
        // makes applying from the picker seamless: no flash back to the old
        // wallpaper, and no rebuild of a player that is already on the right
        // file. switchwall is told which file to expect and verifies it over
        // the IPC socket before it agrees to keep the player.
        const keepPlayer = !Config.options.background.inShellVideo
            && root.previewPath === path
            && LiveWallpaper.previewPlayerActive
            && LiveWallpaper.previewPlayfile.length > 0
            ? LiveWallpaper.previewPlayfile
            : "";
        // confirmedPath BEFORE the preview is dropped: effectiveWallpaperPath
        // reads previewPath first, so clearing it first flipped the desktop
        // back to the previous wallpaper for a frame — the visible reload.
        root.confirmedPath = path;
        if (root.previewPath.length > 0) {
            // No restore: either the player is kept (keepPlayer) or switchwall
            // rebuilds it for the new wallpaper, so handing it the old file
            // back would be a switch the user sees for nothing.
            LiveWallpaper.stopVideoPreview(false);
            root.previewPath = "";
        }
        const args = [Directories.wallpaperSwitchScriptPath, "--mode", darkMode ? "dark" : "light", "--image", path];
        if (keepPlayer.length > 0) args.push("--keep-player", keepPlayer);
        Quickshell.execDetached(args);
        root.changed()
        if (Images.isVideoPath(path)) {
            // Re-applying a clip has to restart it even when the path itself
            // did not change (no source-change signal to reset the clock).
            WallpaperVideo.restart();
            // switchwall only writes background.wallpaperPath and
            // background.thumbnailPath once the proxy has been encoded, so the
            // desktop kept showing the PREVIOUS wallpaper's poster for the
            // whole encode and the click looked like it did nothing (the
            // "first time a video is used is broken" symptom: the second
            // apply finds the proxy cached and is instant).
            // The new clip's own frame is generated right away.
            root.ensureVideoStill(path);
            if (!Config.options.background.inShellVideo) {
                // Applying a clip normally restarts mpvpaper. The regular 4 s
                // poll can leave the desktop on the old poster long enough to
                // look like the apply failed; poll briefly until the new
                // player answers.
                if (keepPlayer.length === 0) {
                    // The player is about to be killed: stop claiming it is
                    // reachable, or a stale `available` reveals a dead layer
                    // (a black desktop) instead of the poster. An adopted
                    // player is never killed, so it must keep claiming it —
                    // hiding it here would blink the still over a running
                    // wallpaper.
                    LiveWallpaper.mpvAvailable = false;
                    // Go through the manual reason: a VNC or battery pause
                    // must survive applying a new wallpaper.
                    LiveWallpaper.setPaused(false);
                }
                liveRefreshTimer.tries = 0;
                liveRefreshTimer.restart();
            }
        }
    }

    Timer {
        id: liveRefreshTimer
        interval: 750
        repeat: true
        running: false
        property int tries: 0
        onTriggered: {
            LiveWallpaper.refresh();
            // Poll until the new player actually answers. A fixed six tries
            // (4.5 s) ended just before a slow start finished, leaving the
            // desktop on the poster for another whole poll interval — which
            // is what "it is applied but not playing" looked like.
            if (LiveWallpaper.mpvAvailable || ++tries >= 20) {
                running = false;
                tries = 0;
            }
        }
    }

    Process {
        id: selectProc
        property string filePath: ""
        property bool darkMode: Appearance.m3colors.darkmode
        property var onFileSelected: null
        function select(filePath, darkMode = Appearance.m3colors.darkmode, onFileSelected = null) {
            selectProc.filePath = filePath
            selectProc.darkMode = darkMode
            selectProc.onFileSelected = onFileSelected
            selectProc.exec(["test", "-d", FileUtils.trimFileProtocol(filePath)])
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) {
                // A folder is not a wallpaper: the preview ends here. For a
                // file the preview is owned by apply(), which adopts it
                // instead of reverting, so the desktop does not reload.
                root.stopPreview();
                setDirectory(selectProc.filePath);
                return;
            }
            if (selectProc.onFileSelected) {
                selectProc.onFileSelected(selectProc.filePath);
            } else {
                root.apply(selectProc.filePath, selectProc.darkMode);
            }
        }
    }

    function select(filePath, darkMode = Appearance.m3colors.darkmode, onFileSelected = null) {
        selectProc.select(filePath, darkMode, onFileSelected);
    }

    function randomFromCurrentFolder(darkMode = Appearance.m3colors.darkmode) {
        const count = wallpaperModel.count > 0 ? wallpaperModel.count : folderModel.count;
        if (count === 0) return;
        const indices = [];
        for (let i = 0; i < count; i++) {
            const item = wallpaperModel.count > 0 ? wallpaperModel.get(i) : null;
            const isDir = item ? Boolean(item.fileIsDir) : Boolean(folderModel.get(i, "fileIsDir"));
            if (!isDir) indices.push(i);
        }
        if (indices.length === 0) return;
        const randomIndex = indices[Math.floor(Math.random() * indices.length)];
        const item = wallpaperModel.count > 0 ? wallpaperModel.get(randomIndex) : null;
        const filePath = item ? item.filePath : folderModel.get(randomIndex, "filePath");
        print("Randomly selected wallpaper:", filePath);
        if (filePath) root.select(filePath, darkMode);
    }

    function getRandomWallpaperPath(excludePath = "") {
        const count = wallpaperModel.count > 0 ? wallpaperModel.count : folderModel.count;
        if (count === 0) return "";
        const excludeClean = FileUtils.trimFileProtocol(excludePath);
        const candidates = [];
        for (let i = 0; i < count; i++) {
            const item = wallpaperModel.count > 0 ? wallpaperModel.get(i) : null;
            const isDir = item ? Boolean(item.fileIsDir) : Boolean(folderModel.get(i, "fileIsDir"));
            if (isDir) continue;
            const path = item ? item.filePath : (folderModel.get(i, "filePath") || FileUtils.trimFileProtocol(folderModel.get(i, "fileURL")));
            if (path && path.length && FileUtils.trimFileProtocol(path) !== excludeClean) {
                candidates.push(path);
            }
        }
        if (candidates.length === 0) return "";
        return candidates[Math.floor(Math.random() * candidates.length)];
    }

    Process {
        id: validateDirProc
        property string nicePath: ""
        function setDirectoryIfValid(path, create = false) {
            let p = String(path ?? "").trim()
            if (p.length === 0) return
            if (p.startsWith("~")) p = `${Quickshell.env("HOME")}${p.slice(1)}`
            validateDirProc.nicePath = FileUtils.trimFileProtocol(p).replace(/\/+$/, "")
            if (/^\/*$/.test(validateDirProc.nicePath)) validateDirProc.nicePath = "/";
            // Pass the path as an argument instead of interpolating it into
            // the shell script: folders with spaces, quotes or $() are valid.
            // `create` builds the folder first: the picker's shortcut pills
            // (Random, Homework) point at conventional folders that are not
            // guaranteed to exist, and without this their click was silently
            // dropped because the service ignores missing paths.
            validateDirProc.exec([
                "bash", "-c",
                'p="$1"; '
                + 'if [ "$2" = "create" ]; then mkdir -p "$p" 2>/dev/null || true; fi; '
                + 'if [ -d "$p" ]; then echo dir; elif [ -f "$p" ]; then echo file; else echo invalid; fi',
                "_", validateDirProc.nicePath, create ? "create" : "check"
            ])
        }
        stdout: StdioCollector {
            onStreamFinished: {
                const result = text.trim()
                if (result === "dir") {
                    root.directory = Qt.resolvedUrl(validateDirProc.nicePath)
                } else if (result === "file") {
                    root.directory = Qt.resolvedUrl(FileUtils.parentDirectory(validateDirProc.nicePath))
                } else {
                    // Never switch to a path that does not exist: doing so
                    // emptied the grid and made a broken shortcut look like an
                    // empty folder. Leave the current folder in place.
                    console.warn("[Wallpapers] ignoring non-existent folder:", validateDirProc.nicePath)
                }
            }
        }
    }
    function setDirectory(path, create = false) {
        validateDirProc.setDirectoryIfValid(path, create)
    }
    function navigateUp() {
        folderModel.navigateUp()
    }
    function navigateBack() {
        folderModel.navigateBack()
    }
    function navigateForward() {
        folderModel.navigateForward()
    }

    // Folder model
    FolderListModelWithHistory {
        id: folderModel
        folder: Qt.resolvedUrl(root.defaultFolder)
        caseSensitive: false
        nameFilters: root.extensions.map(ext => `*.${ext}`)
        showDirs: true
        showDotAndDotDot: false
        showOnlyReadable: true
        sortField: FolderListModel.Time
        sortReversed: false
        onCountChanged: debounceRebuildTimer.restart()
        onStatusChanged: {
            if (status === FolderListModel.Ready) debounceRebuildTimer.restart();
        }
    }

    onEffectiveDirectoryChanged: debounceRebuildTimer.restart()
    onSearchQueryChanged: debounceFilterTimer.restart()

    ListModel {
        id: wallpaperModel
    }

    FileView {
        id: orderFileView
        path: `${Directories.shellConfig}/wallpaper_order.json`
        watchChanges: false
        onLoaded: {
            try {
                const txt = orderFileView.text();
                if (txt && txt.trim().length > 0) {
                    root.orderMap = JSON.parse(txt);
                } else {
                    root.orderMap = {};
                }
            } catch (e) {
                console.log("[Wallpapers] Error parsing wallpaper_order.json:", e);
                root.orderMap = {};
            }
            root.orderLoaded = true;
            debounceRebuildTimer.restart();
        }
        onLoadFailed: (error) => {
            root.orderMap = {};
            root.orderLoaded = true;
            debounceRebuildTimer.restart();
        }
    }

    Connections {
        target: Config.options.wallpaperSelector ?? null
        function onSortModeChanged() {
            if (Config.options.wallpaperSelector?.sortMode && root.sortMode !== Config.options.wallpaperSelector.sortMode) {
                root.sortMode = Config.options.wallpaperSelector.sortMode;
                debounceFilterTimer.restart();
            }
        }
    }

    Connections {
        target: Config
        function onRevisionChanged() {
            if (Config.ready) {
                if (Config.options.wallpaperSelector?.sortMode) {
                    root.sortMode = Config.options.wallpaperSelector.sortMode;
                }
                debounceRebuildTimer.restart();
            }
        }
    }

    function saveCustomOrder() {
        const jsonStr = JSON.stringify(root.orderMap, null, 2);
        if (orderFileView) {
            try {
                orderFileView.setText(jsonStr);
            } catch (e) {
                console.log("[Wallpapers] Failed to save wallpaper_order.json:", e);
            }
        }
        const filePath = `${Directories.shellConfig}/wallpaper_order.json`;
        Quickshell.execDetached(["bash", "-c", `mkdir -p '${Directories.shellConfig}' && cat << 'EOF' > '${filePath}.tmp' && mv '${filePath}.tmp' '${filePath}'\n${jsonStr}\nEOF`]);
    }

    function moveWallpaper(fromIndex, toIndex) {
        if (root.searchQuery.trim().length > 0) return;
        if (fromIndex < 0 || toIndex < 0 || fromIndex >= wallpaperModel.count || toIndex >= wallpaperModel.count || fromIndex === toIndex)
            return;

        wallpaperModel.move(fromIndex, toIndex, 1);
        root.sortMode = "custom";
        if (Config.options.wallpaperSelector) {
            Config.options.wallpaperSelector.sortMode = "custom";
        }
        Config.setNestedValue("wallpaperSelector.sortMode", "custom");

        const list = [];
        const paths = [];
        for (let i = 0; i < wallpaperModel.count; i++) {
            const it = wallpaperModel.get(i);
            list.push(it.fileName);
            if (it.filePath) paths.push(it.filePath);
        }
        const cleanDir = getCleanDirPath(folderModel.folder);
        root.orderMap[cleanDir] = list;
        root.wallpapers = paths;
        root.saveCustomOrder();
    }

    function moveToTop(index) {
        moveWallpaper(index, 0);
    }

    function moveToBottom(index) {
        moveWallpaper(index, wallpaperModel.count - 1);
    }

    function setSortMode(mode) {
        root.sortMode = mode;
        if (Config.options.wallpaperSelector) {
            Config.options.wallpaperSelector.sortMode = mode;
        }
        Config.setNestedValue("wallpaperSelector.sortMode", mode);
        applyFilter();
    }

    Timer {
        id: debounceRebuildTimer
        interval: 20
        repeat: false
        onTriggered: root.rebuildWallpaperModel()
    }

    Timer {
        id: debounceFilterTimer
        interval: 120
        repeat: false
        onTriggered: root.applyFilter()
    }

    function sortItems(items, mode, customList) {
        if (mode === "custom") {
            if (!customList || customList.length === 0) {
                return items.slice().sort((a, b) => {
                    if (a.fileIsDir !== b.fileIsDir) return a.fileIsDir ? -1 : 1;
                    return new Date(b.fileModified) - new Date(a.fileModified);
                });
            }
            const orderLookup = {};
            for (let i = 0; i < customList.length; i++) {
                orderLookup[customList[i]] = i;
            }
            const dirs = [];
            const orderedFiles = [];
            const remainingFiles = [];
            for (let i = 0; i < items.length; i++) {
                const it = items[i];
                if (it.fileIsDir) {
                    dirs.push(it);
                } else if (typeof orderLookup[it.fileName] !== "undefined") {
                    orderedFiles.push(it);
                } else {
                    remainingFiles.push(it);
                }
            }
            dirs.sort((a, b) => a.fileName.localeCompare(b.fileName, undefined, { numeric: true, sensitivity: "base" }));
            orderedFiles.sort((a, b) => orderLookup[a.fileName] - orderLookup[b.fileName]);
            remainingFiles.sort((a, b) => new Date(b.fileModified) - new Date(a.fileModified));
            return dirs.concat(orderedFiles, remainingFiles);
        } else if (mode === "name") {
            return items.slice().sort((a, b) => {
                if (a.fileIsDir !== b.fileIsDir) return a.fileIsDir ? -1 : 1;
                return a.fileName.localeCompare(b.fileName, undefined, { numeric: true, sensitivity: "base" });
            });
        } else if (mode === "name_rev") {
            return items.slice().sort((a, b) => {
                if (a.fileIsDir !== b.fileIsDir) return a.fileIsDir ? -1 : 1;
                return b.fileName.localeCompare(a.fileName, undefined, { numeric: true, sensitivity: "base" });
            });
        } else if (mode === "time") {
            return items.slice().sort((a, b) => {
                if (a.fileIsDir !== b.fileIsDir) return a.fileIsDir ? -1 : 1;
                return new Date(b.fileModified) - new Date(a.fileModified);
            });
        } else if (mode === "time_rev") {
            return items.slice().sort((a, b) => {
                if (a.fileIsDir !== b.fileIsDir) return a.fileIsDir ? -1 : 1;
                return new Date(a.fileModified) - new Date(b.fileModified);
            });
        } else if (mode === "size") {
            return items.slice().sort((a, b) => {
                if (a.fileIsDir !== b.fileIsDir) return a.fileIsDir ? -1 : 1;
                return (b.fileSize || 0) - (a.fileSize || 0);
            });
        } else if (mode === "size_rev") {
            return items.slice().sort((a, b) => {
                if (a.fileIsDir !== b.fileIsDir) return a.fileIsDir ? -1 : 1;
                return (a.fileSize || 0) - (b.fileSize || 0);
            });
        }
        return items;
    }

    property var allItems: []
    signal resultsUpdated()

    function normalizeText(text) {
        return String(text ?? "").toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "");
    }

    function searchKeyFor(name) {
        return root.normalizeText(name.replace(/\.[^.]+$/, "")).replace(/[_\-.]+/g, " ");
    }

    function scoreToken(key, token) {
        const index = key.indexOf(token);
        if (index >= 0) {
            const wordStart = index === 0 || key.charAt(index - 1) === " ";
            return 200 + (wordStart ? 60 : 0) - Math.min(index, 40) + Math.min(token.length, 12);
        }
        if (token.length < 3) return -1;
        let position = 0;
        let gaps = 0;
        let last = -1;
        for (let i = 0; i < token.length; i++) {
            const found = key.indexOf(token.charAt(i), position);
            if (found < 0) return -1;
            if (last >= 0) gaps += found - last - 1;
            last = found;
            position = found + 1;
        }
        return Math.max(1, 100 - gaps * 3 - token.length);
    }

    function scoreItem(key, tokens) {
        let total = 0;
        for (const token of tokens) {
            const score = root.scoreToken(key, token);
            if (score < 0) return -1;
            total += score;
        }
        return total;
    }

    function itemKey(item) {
        return item.filePath || item.fileName;
    }

    function syncModel(list) {
        const wanted = new Set(list.map(item => root.itemKey(item)));
        for (let i = wallpaperModel.count - 1; i >= 0; i--) {
            if (!wanted.has(root.itemKey(wallpaperModel.get(i)))) wallpaperModel.remove(i);
        }
        for (let target = 0; target < list.length; target++) {
            const item = list[target];
            const key = root.itemKey(item);
            if (target < wallpaperModel.count && root.itemKey(wallpaperModel.get(target)) === key) {
                const current = wallpaperModel.get(target);
                if (current.fileModified !== item.fileModified || current.fileSize !== item.fileSize) wallpaperModel.set(target, item);
                continue;
            }
            let found = -1;
            for (let j = target + 1; j < wallpaperModel.count; j++) {
                if (root.itemKey(wallpaperModel.get(j)) === key) {
                    found = j;
                    break;
                }
            }
            if (found >= 0) wallpaperModel.move(found, target, 1);
            else wallpaperModel.insert(target, item);
        }
    }

    function applyFilter() {
        const tokens = root.normalizeText(root.searchQuery).split(/\s+/).filter(token => token.length > 0);
        let sorted;
        if (tokens.length > 0) {
            const scored = [];
            for (const item of root.allItems) {
                const score = root.scoreItem(item.searchKey, tokens);
                if (score >= 0) scored.push({ item: item, score: score });
            }
            scored.sort((a, b) => b.score - a.score || a.item.fileName.localeCompare(b.item.fileName, undefined, { numeric: true, sensitivity: "base" }));
            sorted = scored.map(entry => entry.item);
        } else {
            const cleanDir = getCleanDirPath(folderModel.folder);
            const savedOrder = root.orderMap[cleanDir] || root.orderMap[cleanDir + "/"] || [];
            const effectiveMode = (root.sortMode === "custom" || (!root.sortMode && savedOrder.length > 0)) ? "custom" : root.sortMode;
            sorted = sortItems(root.allItems, effectiveMode, savedOrder);
        }

        root.syncModel(sorted);
        root.wallpapers = sorted.filter(item => !item.fileIsDir && item.filePath && item.filePath.length).map(item => item.filePath);
        root.resultsUpdated();
    }

    function rebuildWallpaperModel() {
        const count = folderModel.count;
        const items = [];
        for (let i = 0; i < count; i++) {
            const fn = folderModel.get(i, "fileName") || "";
            const fp = folderModel.get(i, "filePath") || "";
            const fu = (fp && fp.length) ? ("file://" + fp) : (folderModel.get(i, "fileUrl") || "");
            const modified = folderModel.get(i, "fileModified");
            items.push({
                fileName: fn,
                filePath: fp,
                fileUrl: fu,
                fileURL: fu,
                fileIsDir: Boolean(folderModel.get(i, "fileIsDir")),
                fileSize: folderModel.get(i, "fileSize") || 0,
                fileModified: modified ? modified.toString() : "",
                searchKey: root.searchKeyFor(fn)
            });
        }
        root.allItems = items;
        root.applyFilter();
    }

    // Thumbnail generation
    function generateThumbnail(size: string) {
        if (!["normal", "large", "x-large", "xx-large"].includes(size)) throw new Error("Invalid thumbnail size");
        thumbgenProc.directory = root.directory
        thumbgenProc.running = false
        thumbgenProc.command = [
            "bash", "-c",
            `${thumbgenScriptPath} --size ${size} --machine_progress -d ${FileUtils.trimFileProtocol(root.directory)} || ${generateThumbnailsMagickScriptPath} --size ${size} -d ${FileUtils.trimFileProtocol(root.directory)}`,
        ]
        // console.log("[Wallpapers] Updating thumbnails with command ", thumbgenProc.command.join(" "))
        root.thumbnailGenerationProgress = 0
        thumbgenProc.running = true
    }
    Process {
        id: thumbgenProc
        property string directory
        stdout: SplitParser {
            onRead: data => {
                // print("thumb gen proc:", data)
                let match = data.match(/PROGRESS (\d+)\/(\d+)/)
                if (match) {
                    const completed = parseInt(match[1])
                    const total = parseInt(match[2])
                    root.thumbnailGenerationProgress = completed / total
                }
                match = data.match(/FILE (.+)/)
                if (match) {
                    const filePath = match[1]
                    root.thumbnailGeneratedFile(filePath)
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            // print("[Wallpapers] Thumbnail generation completed with exit code", exitCode)
            root.thumbnailGenerated(thumbgenProc.directory)
        }
    }

    /**
     * Toggle the shell's light/dark mode without changing the wallpaper image.
     * This is the same mechanism the dark-mode quick toggle and the bar button
     * use: switchwall.sh --mode <light|dark> --noswitch. The target mode is the
     * inverse of the current Material state, so repeated presses alternate.
     */
    function toggleDarkMode(): void {
        Quickshell.execDetached([
            Directories.wallpaperSwitchScriptPath,
            "--mode", Appearance.m3colors.darkmode ? "light" : "dark",
            "--noswitch"
        ]);
    }

    // Hyprland bind CTRL+SUPER+SHIFT+D dispatches quickshell:toggleLightDark.
    // The global-shortcut protocol adds the quickshell: prefix, so this name
    // is what the binding actually targets.
    CompositorGlobalShortcut {
        name: "toggleLightDark"
        description: "Toggle light/dark mode"
        onPressed: root.toggleDarkMode()
    }

    IpcHandler {
        target: "wallpapers"

        // Diagnostics, e.g. after clicking a shortcut tab in the picker:
        //   qs -c end4-pC ipc call wallpapers status
        function status(): string {
            return JSON.stringify({
                directory: root.effectiveDirectory,
                files: wallpaperModel.count,
                searchQuery: root.searchQuery,
                previewPath: root.previewPath,
                confirmedPath: root.confirmedPath,
                videoStillSource: root.videoStillSource,
                videoStillPath: root.videoStillPath
            });
        }

        // Starts exactly what the picker's first click starts, so the
        // preview -> apply sequence can be exercised without a mouse.
        //   qs -c end4-pC ipc call wallpapers preview <path>
        function preview(path: string): void {
            root.startPreview(path);
        }

        function apply(path: string): void {
            root.apply(path);
        }

        function setDirectory(path: string): void {
            root.setDirectory(path);
        }

        function setSortMode(mode: string): void {
            root.setSortMode(mode);
        }

        // Full config reload. Used after adding a new singleton file, which
        // the running scanner does not pick up until the engine restarts.
        //   qs -c end4-pC ipc call wallpapers reloadShell
        function reloadShell(): void {
            GlobalStates.requestShellReload();
        }

        function moveWallpaper(fromIndex: int, toIndex: int): void {
            root.moveWallpaper(fromIndex, toIndex);
        }
    }
}