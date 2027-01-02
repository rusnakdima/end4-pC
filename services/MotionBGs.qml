pragma Singleton

import qs
import qs.modules.common
import qs.modules.common.functions
import qs.services
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Keyless MotionBGs live-wallpaper search.
 *
 * The Python parser prints one meta line ({meta:{page,hasMore}}) followed by
 * one JSON card per line.  When a wallpaper is selected, --detail resolves all
 * available download qualities ordered from highest to lowest (e.g. 4K -> HD)
 * and appends the preview MP4 as a final fallback.
 */
Singleton {
    id: root

    property string query: ""
    property string category: ""
    property int page: 1
    property bool hasMore: false
    property bool loading: false
    property string error: ""

    readonly property var categories: [
        { value: "",              displayName: "All" },
        { value: "4k",            displayName: "4K" },
        { value: "tag:anime",     displayName: "Anime" },
        { value: "tag:games",     displayName: "Games" },
        { value: "tag:superhero", displayName: "Superhero" },
        { value: "tag:nature",    displayName: "Nature" },
        { value: "tag:landscape", displayName: "Landscape" },
        { value: "tag:fantasy",   displayName: "Fantasy" },
        { value: "tag:space",     displayName: "Space" },
        { value: "tag:cyberpunk", displayName: "Cyberpunk" },
        { value: "tag:car",       displayName: "Cars" },
        { value: "tag:horror",    displayName: "Horror" },
        { value: "tag:samurai",   displayName: "Samurai" },
        { value: "tag:dark",      displayName: "Dark" },
    ]

    ListModel {
        id: resultsModel
    }

    readonly property alias results: resultsModel

    property int _requestSerial: 0
    property var _seenUrls: ({})

    signal fetched()
    signal fetchError(string message)

    function fetch() {
        root.hasMore = false;
        root.goToPage(1);
    }

    function goToPage(value) {
        const target = Math.max(1, Number(value) || 1);
        root._requestSerial += 1;
        root.page = target;
        root.results.clear();
        root._seenUrls = {};
        root.error = "";
        root._start();
    }

    function nextPage() {
        if (root.loading || !root.hasMore) return;
        root.goToPage(root.page + 1);
    }

    function prevPage() {
        if (root.loading || root.page <= 1) return;
        root.goToPage(root.page - 1);
    }

    function _scriptPath() {
        return `${FileUtils.trimFileProtocol(Directories.scriptPath)}/wallpapers/motionbgs-search.py`;
    }

    function _start() {
        root.loading = true;
        root.error = "";
        searchProc.requestSerial = root._requestSerial;
        searchProc.command = ["python3", root._scriptPath(), root.query, String(root.page), root.category];
        searchProc.running = false;
        searchProc.running = true;
    }

    function _acceptLine(serial, line) {
        if (serial !== root._requestSerial || !root.loading) return;
        try {
            const item = JSON.parse(line);
            if (item.meta) {
                root.hasMore = Boolean(item.meta.hasMore);
                return;
            }
            if (!item.url || root._seenUrls[item.url]) return;
            root._seenUrls[item.url] = true;
            root.results.append(item);
        } catch (e) {}
    }

    Process {
        id: searchProc
        property int requestSerial: 0

        stdout: SplitParser {
            onRead: data => root._acceptLine(searchProc.requestSerial, data)
        }

        stderr: StdioCollector {
            id: searchErr
        }

        onExited: exitCode => {
            if (searchProc.requestSerial !== root._requestSerial) return;
            root.loading = false;
            const message = String(searchErr.text ?? "").trim();
            if (message.length > 0) root.error = message;
            if (exitCode !== 0 || root.error.length > 0)
                root.fetchError(root.error.length > 0 ? root.error : `search exited with code ${exitCode}`);
            else
                root.fetched();
        }
    }

    // ── Download-and-apply with max-to-min quality fallback ──────────────────
    readonly property bool downloading: detailProc.running || downloadProc.running
    signal downloadFinished(string path)

    property string _pendingId: ""
    property string _pendingTitle: ""
    property string _pendingUrl: ""
    property string _pendingVideo: ""
    property string _downloadDir: ""
    property var _downloadQueue: []

    function _shellQuote(value) {
        return "'" + String(value).replace(/'/g, "'\\''") + "'";
    }

    function _buildDownloadQueue(downloads, previewUrl) {
        const queue = [];
        const seen = {};
        if (Array.isArray(downloads)) {
            for (let i = 0; i < downloads.length; ++i) {
                const entry = downloads[i];
                const url = String(entry?.url ?? "").trim();
                if (!url || seen[url]) continue;
                seen[url] = true;
                queue.push({
                    url: url,
                    label: String(entry?.label ?? "video")
                });
            }
        }
        const preview = String(previewUrl ?? "").trim();
        if (preview.length > 0 && !seen[preview]) {
            queue.push({ url: preview, label: "preview" });
        }
        return queue;
    }

    function startDownload(item, liveWallsDir) {
        if (root.downloading || !item) return;
        root._pendingId = String(item.id ?? "");
        root._pendingTitle = String(item.title ?? "");
        root._pendingUrl = String(item.url ?? "");
        root._pendingVideo = String(item.video ?? "");
        root._downloadDir = String(liveWallsDir ?? "");
        root._downloadQueue = [];
        if (root._pendingUrl.length === 0) {
            if (root._pendingVideo.length > 0) {
                root._downloadQueue = [{ url: root._pendingVideo, label: "preview" }];
                root._tryNextDownload();
            }
            return;
        }
        detailProc.command = ["python3", root._scriptPath(), "--detail", root._pendingUrl];
        detailProc.running = false;
        detailProc.running = true;
    }

    function _tryNextDownload() {
        if (root._downloadQueue.length === 0) {
            Quickshell.execDetached(["notify-send",
                Translation.tr("Download failed"), root._pendingTitle, "-a", "Shell"]);
            return;
        }
        const next = root._downloadQueue.shift();
        downloadProc.download(next.url, next.label, root._pendingUrl);
    }

    function _applyDownloaded(path) {
        if (GlobalStates.wallpaperSelectorTarget === "lockWall") {
            Wallpapers.select(path, Appearance.m3colors.darkmode, finalPath => {
                Config.options.background.lockWall = finalPath;
                GlobalStates.wallpaperSelectorTarget = "wallpaper";
                GlobalStates.wallpaperSelectorOpen = false;
            });
        } else {
            Wallpapers.select(path, Appearance.m3colors.darkmode);
        }
    }

    Process {
        id: detailProc

        stdout: StdioCollector {
            id: detailOut
        }

        onExited: exitCode => {
            let video = root._pendingVideo;
            let downloads = [];
            if (exitCode === 0) {
                try {
                    const lines = String(detailOut.text ?? "").split("\n").map(s => s.trim()).filter(s => s.length > 0);
                    const parsed = JSON.parse(lines[lines.length - 1]);
                    if (parsed.video) video = String(parsed.video);
                    if (Array.isArray(parsed.downloads)) downloads = parsed.downloads;
                } catch (e) {}
            }
            root._downloadQueue = root._buildDownloadQueue(downloads, video);
            root._tryNextDownload();
        }
    }

    Process {
        id: downloadProc

        property string currentLabel: ""
        property string finalPath: ""

        function download(videoUrl, label, referer) {
            if (!videoUrl || root._downloadDir.length === 0) return;
            downloadProc.currentLabel = label || "video";
            const name = `motionbgs-${root._pendingId.length > 0 ? root._pendingId : Date.now()}`;
            const temp = `${root._downloadDir}/${name}.download`;
            downloadProc.finalPath = `${root._downloadDir}/${name}.mp4`;
            const part = `${downloadProc.finalPath}.part`;
            const quote = root._shellQuote;
            const userAgent = "Mozilla/5.0 (X11; Linux x86_64) end4-pC live wallpaper picker";
            const refererArg = referer && referer.length > 0
                ? " -e " + quote(referer) : "";
            downloadProc.command = ["bash", "-c",
                `mkdir -p ${quote(root._downloadDir)} && { `
                + `trap "rm -f ${quote(temp)} ${quote(part)}" EXIT; `
                + `rm -f ${quote(temp)} ${quote(part)}; `
                + `curl -fL --silent --retry 3 --retry-all-errors -C - --connect-timeout 15 --max-time 300 -A ${quote(userAgent)}${refererArg} `
                + `${quote(videoUrl)} -o ${quote(temp)}; status=$?; `
                + `if [ $status -eq 0 ]; then `
                + `probe() { ffprobe -v error -select_streams v:0 -show_entries stream=$1 -of csv=p=0 ${quote(temp)} 2>/dev/null || true; }; `
                + `codec=$(probe codec_name); pix=$(probe pix_fmt); w=$(probe width); h=$(probe height); `
                + `if [ -z "$codec" ]; then status=1; `
                + `elif [ "$codec" = "h264" ] && [ "$pix" = "yuv420p" ]; then `
                + `timeout 600 ffmpeg -y -loglevel error -i ${quote(temp)} -map 0:v:0 -c:v copy -an `
                + `-movflags +faststart -f mp4 ${quote(part)}; `
                + `if [ $? -eq 0 ]; then mv ${quote(part)} ${quote(downloadProc.finalPath)}; else status=1; fi; `
                + `else `
                + `ok=0; timeout 600 ffmpeg -y -loglevel error -i ${quote(temp)} -map 0:v:0 `
                + `-c:v libx264 -preset veryfast -crf 18 -pix_fmt yuv420p -an `
                + `-movflags +faststart -f mp4 ${quote(part)}; [ $? -eq 0 ] && ok=1; `
                + `if [ $ok -eq 0 ] && { [ "$w" -gt 2560 ] || [ "$h" -gt 1440 ]; }; then `
                + `timeout 600 ffmpeg -y -loglevel error -i ${quote(temp)} -map 0:v:0 `
                + `-vf scale=2560:1440:force_original_aspect_ratio=decrease:force_divisible_by=2 `
                + `-c:v libx264 -preset veryfast -crf 18 -pix_fmt yuv420p -an `
                + `-movflags +faststart -f mp4 ${quote(part)}; [ $? -eq 0 ] && ok=1; fi; `
                + `if [ $ok -eq 0 ] && { [ "$w" -gt 1920 ] || [ "$h" -gt 1080 ]; }; then `
                + `timeout 600 ffmpeg -y -loglevel error -i ${quote(temp)} -map 0:v:0 `
                + `-vf scale=1920:1080:force_original_aspect_ratio=decrease:force_divisible_by=2 `
                + `-c:v libx264 -preset veryfast -crf 18 -pix_fmt yuv420p -an `
                + `-movflags +faststart -f mp4 ${quote(part)}; [ $? -eq 0 ] && ok=1; fi; `
                + `if [ $ok -eq 1 ]; then mv ${quote(part)} ${quote(downloadProc.finalPath)}; else status=1; fi; `
                + `fi; fi; `
                + `rm -f ${quote(temp)} ${quote(part)}; exit $status; }`];
            downloadProc.running = false;
            downloadProc.running = true;
        }

        onExited: exitCode => {
            const path = downloadProc.finalPath;
            downloadProc.finalPath = "";
            if (exitCode === 0 && path.length > 0) {
                root._downloadQueue = [];
                root._applyDownloaded(path);
                root.downloadFinished(path);
                return;
            }
            if (root._downloadQueue.length > 0) {
                const next = root._downloadQueue[0];
                const message = next.label === "preview"
                    ? Translation.tr("Original unavailable, saving preview quality")
                    : `${downloadProc.currentLabel} unavailable, trying ${next.label}`;
                Quickshell.execDetached(["notify-send",
                    message, root._pendingTitle, "-a", "Shell"]);
                root._tryNextDownload();
                return;
            }
            Quickshell.execDetached(["notify-send",
                Translation.tr("Download failed"), root._pendingTitle, "-a", "Shell"]);
        }
    }
}
