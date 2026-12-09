import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io
import Quickshell.Widgets

/**
 * MoeWalls result grid. Only ONE WallpaperMedia exists: it follows the current
 * cell, so hovering or arrow-navigating plays a clip without stacking decoders.
 * Nothing is handed to the desktop player until the clip is downloaded/applied.
 *
 * The model is the service's ListModel. Appending a page is a rowsInserted
 * change, not a model reset, so already-loaded cells, the scroll position and
 * the selection are left alone.
 */
Item {
    id: root

    signal wallpaperSelected(string path)

    property int columns: Config.options.wallpaperSelector.columns || 4
    property real previewCellAspectRatio: 4 / 3
    property bool active: GlobalStates.wallpaperSelectorOpen
    property int currentIndex: 0
    property bool hoverPlaying: false
    property bool keyboardPlaying: false
    property bool playSettled: false
    // The picker passes its probed live-walls folder here. Downloads land in
    // the exact folder the Live walls tab is showing instead of a second
    // conventional path that may not exist.
    property string configuredLiveWallsDir: ""

    readonly property string scriptPath: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/wallpapers/moewalls-search.py`

    readonly property string liveWallsDir: {
        const configured = String(root.configuredLiveWallsDir ?? "").trim();
        if (configured.length > 0)
            return FileUtils.trimFileProtocol(configured).replace(/\/+$/, "");
        let fallback = String(Config.options.wallpaperSelector.liveWallpapersPath ?? "").trim();
        if (fallback.startsWith("~")) fallback = `${Quickshell.env("HOME")}${fallback.slice(1)}`;
        if (fallback.length > 0) return FileUtils.trimFileProtocol(fallback).replace(/\/+$/, "");
        return `${FileUtils.trimFileProtocol(Directories.videos)}/Wallpapers`;
    }

    function shellQuote(value) {
        return "'" + String(value).replace(/'/g, "'\\''") + "'";
    }

    function itemAt(index) {
        return index >= 0 && index < MoeWalls.results.count ? MoeWalls.results.get(index) : null;
    }

    function moveSelection(delta) {
        const count = MoeWalls.results.count;
        if (count === 0) return;
        root.currentIndex = Math.max(0, Math.min(count - 1, root.currentIndex + delta));
        root.keyboardPlaying = true;
        root.hoverPlaying = false;
        grid.positionViewAtIndex(root.currentIndex, GridView.Contain);
    }

    function activateCurrent() {
        const item = root.itemAt(root.currentIndex);
        if (!item) return;
        root.stopPlayback();
        const url = String(item.url ?? "");
        if (url.length === 0) {
            const preview = String(item.video ?? "");
            if (preview.length > 0) downloadProc.download(item, preview, "", "");
            return;
        }
        // The card only carries the 1280x720 preview. Resolve the detail page
        // on click: its Download button token leads to the original 4K MP4.
        detailProc.item = item;
        detailProc.command = ["python3", root.scriptPath, "--detail", url];
        detailProc.running = false;
        detailProc.running = true;
    }

    function stopPlayback() {
        playDelay.stop();
        root.hoverPlaying = false;
        root.keyboardPlaying = false;
        root.playSettled = false;
    }

    function updatePlayback() {
        if (root.active && (root.hoverPlaying || root.keyboardPlaying)) {
            playDelay.restart();
        } else {
            playDelay.stop();
            root.playSettled = false;
        }
    }

    onHoverPlayingChanged: root.updatePlayback()
    onKeyboardPlayingChanged: root.updatePlayback()
    onCurrentIndexChanged: root.updatePlayback()
    onActiveChanged: if (!root.active) root.stopPlayback()

    // Reopening the source or switching away and back must not restart page 1:
    // the singleton keeps the current page, so returning to it starts there.
    Component.onCompleted: {
        if (MoeWalls.results.count === 0) MoeWalls.fetch();
        else root.currentIndex = 0;
    }
    Component.onDestruction: {
        root.stopPlayback();
        root.currentIndex = -1;
    }

    // A short settle keeps a sweeping pointer or a held arrow key from
    // creating a decoder for every cell it crosses.
    Timer {
        id: playDelay
        interval: 90
        onTriggered: root.playSettled = root.active
            && (root.hoverPlaying || root.keyboardPlaying)
    }

    Connections {
        target: MoeWalls
        // Pagination replaces the list, so every page (including the next
        // one from the toolbar) starts at the first row.
        function onLoadingChanged() {
            if (!MoeWalls.loading) return;
            root.currentIndex = 0;
            root.stopPlayback();
            Qt.callLater(() => grid.positionViewAtBeginning());
        }
        function onFetchError() { root.stopPlayback(); }
    }

    Process {
        id: downloadProc

        property var item: null
        property string videoUrl: ""
        property string fallbackVideo: ""
        property string referer: ""
        property string finalPath: ""

        function download(item, videoUrl, fallbackVideo, referer) {
            if (!videoUrl) return;
            root.stopPlayback();
            downloadProc.item = item;
            downloadProc.videoUrl = videoUrl;
            downloadProc.fallbackVideo = fallbackVideo || "";
            downloadProc.referer = referer || "";
            const name = `moewalls-${item.id ?? Date.now()}`;
            const temp = `${root.liveWallsDir}/${name}.download`;
            downloadProc.finalPath = `${root.liveWallsDir}/${name}.mp4`;
            const quote = root.shellQuote;
            const userAgent = "Mozilla/5.0 (X11; Linux x86_64) end4-pC live wallpaper picker";
            const refererArg = downloadProc.referer.length > 0
                ? " -e " + quote(downloadProc.referer) : "";
            downloadProc.command = ["bash", "-c",
                `mkdir -p ${quote(root.liveWallsDir)} && { `
                + `curl -fL --silent --connect-timeout 15 --max-time 300 -A ${quote(userAgent)}${refererArg} `
                + `${quote(videoUrl)} -o ${quote(temp)}; status=$?; `
                + `if [ $status -eq 0 ]; then `
                + `codec=$(ffprobe -v error -select_streams v:0 -show_entries stream=codec_name -of csv=p=0 ${quote(temp)} 2>/dev/null || true); `
                // The original download is already H.264 MP4: remuxing keeps
                // every bit of quality and takes a fraction of a second.
                + `if [ "$codec" = "h264" ]; then `
                + `timeout 600 ffmpeg -y -loglevel error -i ${quote(temp)} -map 0:v:0 -c:v copy -an `
                + `-movflags +faststart ${quote(downloadProc.finalPath)}; `
                + `else `
                // Preview/fallback files are AV1 WebM; encode them at a high
                // quality instead of the old default CRF 23.
                + `timeout 600 ffmpeg -y -loglevel error -i ${quote(temp)} -map 0:v:0 `
                + `-c:v libx264 -preset medium -crf 18 -pix_fmt yuv420p -an `
                + `-movflags +faststart ${quote(downloadProc.finalPath)}; `
                + `fi; status=$?; fi; `
                + `rm -f ${quote(temp)}; exit $status; }`];
            downloadProc.running = false;
            downloadProc.running = true;
        }

        onExited: exitCode => {
            const path = downloadProc.finalPath;
            downloadProc.finalPath = "";
            if (exitCode === 0 && path.length > 0) {
                downloadProc.item = null;
                downloadProc.videoUrl = "";
                downloadProc.fallbackVideo = "";
                root.wallpaperSelected(path);
                return;
            }
            // A stale download token should still leave the user with the
            // allowed 720p preview instead of a failed apply.
            if (downloadProc.fallbackVideo.length > 0
                && downloadProc.fallbackVideo !== downloadProc.videoUrl) {
                const pending = downloadProc.item;
                const fallback = downloadProc.fallbackVideo;
                downloadProc.fallbackVideo = "";
                downloadProc.download(pending, fallback, "", downloadProc.referer);
                return;
            }
            Quickshell.execDetached(["notify-send",
                Translation.tr("Download failed"), path, "-a", "Shell"]);
        }
    }

    Process {
        id: detailProc

        property var item: null

        stdout: StdioCollector {
            id: detailOut
        }

        onExited: exitCode => {
            let video = "";
            let download = "";
            if (exitCode === 0) {
                try {
                    const parsed = JSON.parse(String(detailOut.text ?? "").trim());
                    if (parsed.video) video = String(parsed.video);
                    if (parsed.download) download = String(parsed.download);
                } catch (e) {}
            }
            const pending = detailProc.item;
            detailProc.item = null;
            const cardPreview = pending ? String(pending.video ?? "") : "";
            const preview = video.length > 0 ? video : cardPreview;
            if (pending && download.length > 0) {
                downloadProc.download(pending, download, preview, pending.url);
                return;
            }
            if (pending && preview.length > 0) {
                downloadProc.download(pending, preview, "", pending.url);
                return;
            }
            Quickshell.execDetached(["notify-send",
                Translation.tr("Download failed"), pending ? String(pending.title ?? "") : "", "-a", "Shell"]);
        }
    }

    StyledIndeterminateProgressBar {
        visible: MoeWalls.loading || downloadProc.running || detailProc.running
        anchors {
            top: parent.top
            left: parent.left
            right: parent.right
            leftMargin: 4
            rightMargin: 4
        }
    }

    StyledGridView {
        id: grid
        anchors.fill: parent
        visible: MoeWalls.results.count > 0
        model: MoeWalls.results
        cellWidth: width / root.columns
        cellHeight: cellWidth / root.previewCellAspectRatio
        interactive: true
        acceptedButtons: Qt.NoButton
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        // Only cells in (or immediately around) the viewport are instantiated,
        // so their posters are the only remote images requested.
        cacheBuffer: 0

        delegate: Item {
            id: cell
            required property var model
            required property int index
            width: grid.cellWidth
            height: grid.cellHeight

            ClippingRectangle {
                id: posterFrame
                anchors.fill: parent
                anchors.margins: Appearance.sizes.wallpaperSelectorItemMargins
                radius: Appearance.rounding.normal
                color: "transparent"

                Image {
                    id: poster
                    anchors.fill: parent
                    source: cell.model.thumb
                    // Decode at the displayed size. Without this a 1920px
                    // poster is decoded at full size for a ~300px cell.
                    sourceSize.width: Math.max(1, Math.round(poster.width))
                    sourceSize.height: Math.max(1, Math.round(poster.height))
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: true
                }

                Rectangle {
                    anchors.fill: parent
                    radius: Appearance.rounding.normal
                    color: Appearance.colors.colLayer2
                    visible: poster.status !== Image.Ready
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "movie"
                        iconSize: 32
                        color: Appearance.colors.colSubtext
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    radius: Appearance.rounding.normal
                    color: cell.index === root.currentIndex
                        ? Qt.rgba(Appearance.colors.colPrimary.r, Appearance.colors.colPrimary.g,
                            Appearance.colors.colPrimary.b, 0.18)
                        : "transparent"
                    border.width: cell.index === root.currentIndex ? 2 : 0
                    border.color: Appearance.colors.colPrimary
                }

                ColumnLayout {
                    anchors {
                        left: parent.left
                        right: parent.right
                        bottom: parent.bottom
                        margins: 6
                    }
                    spacing: 2

                    StyledText {
                        Layout.fillWidth: true
                        text: cell.model.title
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnSurface
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: cell.model.source
                            ? Translation.tr("MoeWalls") + " · " + Translation.tr("Source")
                            : Translation.tr("MoeWalls")
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colOnSurfaceVariant
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onEntered: {
                    grid.currentIndex = cell.index;
                    root.currentIndex = cell.index;
                    root.hoverPlaying = true;
                    root.keyboardPlaying = false;
                    root.forceActiveFocus();
                }
                onExited: root.hoverPlaying = false
                onClicked: root.activateCurrent()
            }
        }

        // A single rounded mask for the whole viewport. The per-cell
        // layer/mask was one FBO for every visible poster; this one only
        // recomposites when the grid itself changes.
        layer.enabled: true
        layer.effect: OpacityMask {
            maskSource: Rectangle {
                width: grid.width
                height: grid.height
                radius: Appearance.rounding.screenRounding + 5
            }
        }
    }

    // One player, positioned over the current cell. It is never created inside
    // a delegate, so changing selection reuses one decoder instead of building
    // (and leaking) a new one per row. Hidden when the selected cell has been
    // scrolled out of the viewport: otherwise the sibling overlay would paint
    // a clip over the toolbar/header.
    Item {
        id: playerOverlay
        readonly property var item: root.itemAt(root.currentIndex)
        readonly property bool cellInView: {
            if (root.currentIndex < 0 || grid.cellHeight <= 0) return false;
            const row = Math.floor(root.currentIndex / Math.max(1, root.columns));
            const top = row * grid.cellHeight - grid.contentY;
            return top >= 0 && top + grid.cellHeight <= grid.height;
        }
        readonly property bool wanted: root.active && root.playSettled && item !== null
            && String(item.video ?? "").length > 0 && cellInView
        visible: wanted
        z: 5
        x: grid.cellWidth * (root.currentIndex % Math.max(1, root.columns)) - grid.contentX
            + Appearance.sizes.wallpaperSelectorItemMargins
        y: Math.floor(root.currentIndex / Math.max(1, root.columns)) * grid.cellHeight - grid.contentY
            + Appearance.sizes.wallpaperSelectorItemMargins
        width: grid.cellWidth - 2 * Appearance.sizes.wallpaperSelectorItemMargins
        height: grid.cellHeight - 2 * Appearance.sizes.wallpaperSelectorItemMargins

        // The player is a sibling of the grid so it is not inside the grid's
        // clipping; clip it here so the hovering clip keeps the same rounded
        // corners as the poster it covers.
        ClippingRectangle {
            anchors.fill: parent
            radius: Appearance.rounding.normal
            color: "transparent"

            WallpaperMedia {
                anchors.fill: parent
                source: playerOverlay.wanted && playerOverlay.item ? playerOverlay.item.video : ""
                useProxy: false
                showStill: false
                allowLive: true
                playing: playerOverlay.wanted
                fillMode: Image.PreserveAspectCrop
            }
        }
    }

    ColumnLayout {
        anchors.centerIn: parent
        visible: MoeWalls.results.count === 0 && !MoeWalls.loading
        spacing: 12

        MaterialSymbol {
            Layout.alignment: Qt.AlignHCenter
            text: MoeWalls.error.length > 0 ? "error" : "search_off"
            iconSize: 48
            color: Appearance.colors.colOnLayer1
        }
        StyledText {
            Layout.alignment: Qt.AlignHCenter
            text: MoeWalls.error.length > 0 ? MoeWalls.error : Translation.tr("No live wallpapers found")
            font.pixelSize: Appearance.font.pixelSize.larger
            color: Appearance.colors.colOnLayer1
        }
    }
}
