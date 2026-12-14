pragma ComponentBehavior: Bound

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.widgets.widgetCanvas
import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

import qs.modules.ii.background.widgets
import qs.modules.ii.background.widgets.clock
import qs.modules.ii.background.widgets.weather

Variants {
    id: root
    model: Quickshell.screens

    PanelWindow {
        id: panelRoot
        required property var modelData

        screen: modelData
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.namespace: "quickshell:background"
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        // Opaque while a VNC client is connected: covers the external
        // mpvpaper (Background layer, below this Bottom window), whose
        // paused last frame would otherwise keep showing over VNC.
        color: panelRoot.vncSuppressed ? Appearance.colors.colLayer0 : "transparent"

        // Same live-wallpaper handoff as the ii background: mpvpaper draws the
        // video below this layer, so the still has to step aside while it is
        // playing. Without this the waffle desktop pane covered the single
        // wallpaper player with a frozen frame.
        property string effectiveWallpaperPath:
            Wallpapers.previewPath || Wallpapers.confirmedPath
                || Config.options.background.wallpaperPath
        readonly property bool wallpaperIsVideo:
            Images.isVideoPath(effectiveWallpaperPath)
        readonly property bool previewingVideo:
            Wallpapers.previewPath.length > 0 && Images.isVideoPath(Wallpapers.previewPath)
        readonly property bool previewVideoWithoutPlayer:
            previewingVideo && !LiveWallpaper.previewPlayerActive
                && !LiveWallpaper.queryInFlight
        readonly property bool showLiveVideo:
            wallpaperIsVideo && !previewVideoWithoutPlayer
                && (previewingVideo || LiveWallpaper.available)

        // Same VNC suppression as the ii background: hide every desktop
        // wallpaper surface (still, external player via the cover colour
        // above, in-shell video below) while a VNC client is connected.
        readonly property bool vncSuppressed: (Config.options.background.vnc?.disableWallpaper ?? true)
            && (Vnc.clientConnected ?? false)

        StyledImage {
            anchors.fill: parent
            visible: !panelRoot.showLiveVideo && !panelRoot.vncSuppressed
            // Drop the still entirely while the player is visible: keeping it
            // loaded would cost a second full-size wallpaper in memory for no
            // visible benefit.
            source: (panelRoot.showLiveVideo || panelRoot.vncSuppressed)
                ? ""
                : (Wallpapers.videoStillFor(panelRoot.effectiveWallpaperPath)
                    || Wallpapers.displayPathFor(panelRoot.effectiveWallpaperPath))
            fillMode: Image.PreserveAspectCrop
        }

        // The still above only stepped aside because an mpvpaper player used
        // to draw below this layer. In-shell mode there is no such process,
        // so this family needs its own desktop video item — otherwise a clip
        // wallpaper looks frozen the moment the waffle family is selected.
        WallpaperMedia {
            anchors.fill: parent
            visible: Config.options.background.inShellVideo
                && panelRoot.wallpaperIsVideo
                && panelRoot.showLiveVideo
                && !panelRoot.vncSuppressed
            source: Config.options.background.inShellVideo
                ? panelRoot.effectiveWallpaperPath
                : ""
            syncGroup: !Config.options.background.inShellVideo
                ? ""
                : (GlobalStates.screenLocked && !WallpaperVideo.lockSharesDesktop ? "lock" : "desktop")
            showStill: false
            fillMode: Image.PreserveAspectCrop
            playing: !LiveWallpaper.paused
        }
    }
}
