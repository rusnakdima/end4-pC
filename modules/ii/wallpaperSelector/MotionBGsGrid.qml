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
 * MotionBGs result grid. Mirrors MoeWallsGrid: a single WallpaperMedia overlay
 * follows the current cell so hovering or arrow-navigating plays one clip
 * without stacking decoders. Clicking/Enter hands off to the MotionBGs
 * singleton, which tries the highest available download quality and falls back
 * down to lower resolutions (and preview) if needed.
 */
Item {
    id: root

    property int columns: Config.options.wallpaperSelector.columns || 4
    property real previewCellAspectRatio: 4 / 3
    property bool active: GlobalStates.wallpaperSelectorOpen
    property int currentIndex: 0
    property bool hoverPlaying: false
    property bool keyboardPlaying: false
    property bool playSettled: false
    property string configuredLiveWallsDir: ""

    readonly property string liveWallsDir: {
        const configured = String(root.configuredLiveWallsDir ?? "").trim();
        if (configured.length > 0)
            return FileUtils.trimFileProtocol(configured).replace(/\/+$/, "");
        let fallback = String(Config.options.wallpaperSelector.liveWallpapersPath ?? "").trim();
        if (fallback.startsWith("~")) fallback = `${Quickshell.env("HOME")}${fallback.slice(1)}`;
        if (fallback.length > 0) return FileUtils.trimFileProtocol(fallback).replace(/\/+$/, "");
        return `${FileUtils.trimFileProtocol(Directories.videos)}/Wallpapers`;
    }

    function itemAt(index) {
        return index >= 0 && index < MotionBGs.results.count ? MotionBGs.results.get(index) : null;
    }

    function moveSelection(delta) {
        const count = MotionBGs.results.count;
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
        MotionBGs.startDownload(item, root.liveWallsDir);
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

    Component.onCompleted: {
        if (MotionBGs.results.count === 0) MotionBGs.fetch();
        else root.currentIndex = 0;
    }
    Component.onDestruction: {
        root.stopPlayback();
        root.currentIndex = -1;
    }

    Timer {
        id: playDelay
        interval: 90
        onTriggered: root.playSettled = root.active
            && (root.hoverPlaying || root.keyboardPlaying)
    }

    Connections {
        target: MotionBGs
        function onLoadingChanged() {
            if (!MotionBGs.loading) return;
            root.currentIndex = 0;
            root.stopPlayback();
            Qt.callLater(() => grid.positionViewAtBeginning());
        }
        function onFetchError() { root.stopPlayback(); }
    }

    StyledIndeterminateProgressBar {
        visible: MotionBGs.loading || MotionBGs.downloading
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
        visible: MotionBGs.results.count > 0
        model: MotionBGs.results
        cellWidth: width / root.columns
        cellHeight: cellWidth / root.previewCellAspectRatio
        interactive: true
        acceptedButtons: Qt.NoButton
        clip: true
        boundsBehavior: Flickable.StopAtBounds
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
                        text: cell.model.quality
                            ? Translation.tr("MotionBGs") + " · " + cell.model.quality
                            : Translation.tr("MotionBGs")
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

        layer.enabled: true
        layer.effect: OpacityMask {
            maskSource: Rectangle {
                width: grid.width
                height: grid.height
                radius: Appearance.rounding.screenRounding + 5
            }
        }
    }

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
        visible: MotionBGs.results.count === 0 && !MotionBGs.loading
        spacing: 12

        MaterialSymbol {
            Layout.alignment: Qt.AlignHCenter
            text: MotionBGs.error.length > 0 ? "error" : "search_off"
            iconSize: 48
            color: Appearance.colors.colOnLayer1
        }
        StyledText {
            Layout.alignment: Qt.AlignHCenter
            text: MotionBGs.error.length > 0 ? MotionBGs.error : Translation.tr("No live wallpapers found")
            font.pixelSize: Appearance.font.pixelSize.larger
            color: Appearance.colors.colOnLayer1
        }
    }
}
