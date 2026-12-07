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

    readonly property string liveWallsDir: {
        let configured = String(Config.options.wallpaperSelector.liveWallpapersPath ?? "").trim();
        if (configured.startsWith("~")) configured = `${Quickshell.env("HOME")}${configured.slice(1)}`;
        if (configured.length > 0) return FileUtils.trimFileProtocol(configured).replace(/\/+$/, "");
        return `${FileUtils.trimFileProtocol(Directories.videos)}/Wallpapers`;
    }

    function shellQuote(value) {
        return "'" + String(value).replace(/'/g, "'\\''") + "'";
    }

    function itemAt(index) {
        return index >= 0 && index < MoeWalls.results.length ? MoeWalls.results[index] : null;
    }

    function moveSelection(delta) {
        const count = MoeWalls.results.length;
        if (count === 0) return;
        root.currentIndex = Math.max(0, Math.min(count - 1, root.currentIndex + delta));
        root.keyboardPlaying = true;
        root.hoverPlaying = false;
        grid.positionViewAtIndex(root.currentIndex, GridView.Contain);
    }

    function activateCurrent() {
        const item = root.itemAt(root.currentIndex);
        if (item && item.video) downloadProc.download(item);
    }

    function stopPlayback() {
        root.hoverPlaying = false;
        root.keyboardPlaying = false;
    }

    Connections {
        target: MoeWalls
        function onFetched() {
            // A later page only appends results; resetting here would jump the
            // highlight back to row 0 while the view stayed scrolled down.
            if (MoeWalls.page !== 1) return;
            root.currentIndex = 0;
            root.stopPlayback();
        }
        function onFetchError() { root.stopPlayback(); }
    }

    onActiveChanged: if (!root.active) root.stopPlayback()
    // Opening the tab starts with the default category. Without this the grid
    // showed "No live wallpapers found" until the user typed or refreshed.
    Component.onCompleted: MoeWalls.fetch()
    Component.onDestruction: root.currentIndex = -1

    Process {
        id: downloadProc

        property string finalPath: ""

        function download(item) {
            root.stopPlayback();
            const name = `moewalls-${item.id}`;
            const temp = `${root.liveWallsDir}/${name}.webm`;
            downloadProc.finalPath = `${root.liveWallsDir}/${name}.mp4`;
            const quote = root.shellQuote;
            downloadProc.command = ["bash", "-c",
                `mkdir -p ${quote(root.liveWallsDir)} `
                + `&& { curl -fL --silent --connect-timeout 15 --max-time 120 ${quote(item.video)} -o ${quote(temp)} `
                + `&& ffmpeg -y -loglevel error -i ${quote(temp)} -c:v libx264 -pix_fmt yuv420p `
                + `-movflags +faststart ${quote(downloadProc.finalPath)}; `
                + `status=$?; rm -f ${quote(temp)}; exit $status; }`];
            downloadProc.running = true;
        }

        onExited: exitCode => {
            const path = downloadProc.finalPath;
            downloadProc.finalPath = "";
            if (exitCode === 0 && path.length > 0) {
                root.wallpaperSelected(path);
                return;
            }
            Quickshell.execDetached(["notify-send",
                Translation.tr("Download failed"), path, "-a", "Shell"]);
        }
    }

    StyledIndeterminateProgressBar {
        visible: MoeWalls.loading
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
        visible: MoeWalls.results.length > 0
        model: MoeWalls.results
        cellWidth: width / root.columns
        cellHeight: cellWidth / root.previewCellAspectRatio
        interactive: true
        acceptedButtons: Qt.NoButton
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        delegate: Item {
            id: cell
            required property var modelData
            required property int index
            width: grid.cellWidth
            height: grid.cellHeight

            Image {
                id: poster
                anchors.fill: parent
                anchors.margins: Appearance.sizes.wallpaperSelectorItemMargins
                source: cell.modelData.thumb
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true

                layer.enabled: true
                layer.effect: OpacityMask {
                    maskSource: Rectangle {
                        width: poster.width
                        height: poster.height
                        radius: Appearance.rounding.normal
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
            }

            ColumnLayout {
                anchors {
                    left: poster.left
                    right: poster.right
                    bottom: poster.bottom
                    margins: 6
                }
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: cell.modelData.title
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnSurface
                }
                StyledText {
                    Layout.fillWidth: true
                    text: cell.modelData.source
                        ? Translation.tr("MoeWalls") + " · " + Translation.tr("Source")
                        : Translation.tr("MoeWalls")
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnSurfaceVariant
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

        onContentYChanged: {
            if (!MoeWalls.loading && MoeWalls.hasMore
                && contentY + height >= contentHeight - cellHeight * 1.5)
                MoeWalls.nextPage();
        }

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
    // (and leaking) a new one per row.
    Item {
        id: playerOverlay
        readonly property var item: root.itemAt(root.currentIndex)
        readonly property bool wanted: root.active && item !== null
            && item.video.length > 0 && (root.hoverPlaying || root.keyboardPlaying)
        visible: wanted
        z: 5
        x: grid.cellWidth * (root.currentIndex % root.columns) - grid.contentX
            + Appearance.sizes.wallpaperSelectorItemMargins
        y: Math.floor(root.currentIndex / Math.max(1, root.columns)) * grid.cellHeight - grid.contentY
            + Appearance.sizes.wallpaperSelectorItemMargins
        width: grid.cellWidth - 2 * Appearance.sizes.wallpaperSelectorItemMargins
        height: grid.cellHeight - 2 * Appearance.sizes.wallpaperSelectorItemMargins

        // The player is a sibling of the grid so it is not inside the grid's
        // OpacityMask layer; clip it here so the hovering clip keeps the same
        // rounded corners as the poster it covers.
        ClippingRectangle {
            anchors.fill: parent
            radius: Appearance.rounding.normal
            color: "transparent"

            WallpaperMedia {
                anchors.fill: parent
                source: playerOverlay.item ? playerOverlay.item.video : ""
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
        visible: MoeWalls.results.length === 0 && !MoeWalls.loading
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
