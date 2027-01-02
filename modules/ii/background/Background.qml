pragma ComponentBehavior: Bound

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.widgets.widgetCanvas
import qs.modules.common.functions as CF
import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Variants {
    id: root
    model: Quickshell.screens

    PanelWindow {
        id: bgRoot

        required property var modelData
        property string currentWallpaperSource: Wallpapers.displayPathFor(Config.options.background.wallpaperPath)
        property string previousWallpaperSource: Wallpapers.displayPathFor(Config.options.background.wallpaperPath)
        property bool videoRevealed: false

        readonly property real splitFraction: {
            switch (Config.options.background.splitRatio) {
                case "25": return 0.28
                case "50": return 0.54
                default:   return 1.0
            }
        }
        readonly property bool overviewBlurActive: Config.options.overview.style === "niri" && GlobalStates.overviewOpen && Config.options.overview.enable
        readonly property bool userBlurActive: Config.options.background.showBlur && !bgRoot.wallpaperIsVideo
        readonly property bool blurFullScreen: bgRoot.overviewBlurActive || bgRoot.splitFraction >= 1.0

        property var shaderList: ["circlePit", "circleSelect", "magic", "Doom", "Peel", "transition", "pixelate", "stripes", "crt", "dissolve", "glitch", "ripple", "shatter"]
        property string currentShader: "pixelate"
        property string wallpaperAnimation: Config.options.background.wallpaperAnimation ?? "random"

        property list<HyprlandWorkspace> workspacesForMonitor: Hyprland.workspaces.values.filter(workspace => workspace.monitor && workspace.monitor.name == monitor.name)
        property var activeWorkspaceWithFullscreen: workspacesForMonitor.filter(workspace => ((workspace.toplevels.values.filter(window => window.wayland?.fullscreen)[0] != undefined) && workspace.active))[0]

        // mpvpaper draws the clip on the compositor's Background layer, BELOW
        // this Bottom layer. The desktop widgets live in this window, so it
        // must stay mapped while the external player runs or the clock, the
        // visualizer and every other widget disappear behind the video.
        // Only the wallpaper imagery steps aside (see the still visibilities
        // below): the frozen poster must never sit on top of the live clip.
        // A mapped transparent layer with static content measured ~0% on the
        // QML thread, so keeping the widgets up is cheap; the old unmap was
        // overkill and hid the whole desktop.
        readonly property bool externalVideoActive: !Config.options.background.inShellVideo
            && bgRoot.wallpaperIsVideo
            && LiveWallpaper.available
            && !bgRoot.wallpaperSuppressed
            && !GlobalStates.screenLocked
        visible: true

        readonly property bool hiddenForFullscreen: !GlobalStates.screenLocked
            && (activeWorkspaceWithFullscreen != undefined)
            && Config?.options.background.hideWhenFullscreen

        property HyprlandMonitor monitor: Hyprland.monitorFor(modelData)

        property string effectiveWallpaperPath: {
            if (GlobalStates.screenLocked && Config.options.background.lockWall !== "")
                return Config.options.background.lockWall;
            return Wallpapers.previewPath || Wallpapers.confirmedPath || Config.options.background.wallpaperPath;
        }

        property bool wallpaperIsVideo: Images.isVideoPath(bgRoot.effectiveWallpaperPath)
        // What the desktop shows when a video is involved:
        //  - while previewing, the per-preview query result (previewPlayerActive)
        //    decides — not the 4s poll, which is stale right after every apply
        //    while the player restarts;
        //  - at rest, the poll decides, so the restart window after an apply
        //    shows the poster instead of a black desktop.
        // While a preview's query is still in flight the previous surface
        // stays up; the reply then either reveals the player or swaps to the
        // generated still frame.
        readonly property bool previewingVideo: Wallpapers.previewPath.length > 0
            && Images.isVideoPath(Wallpapers.previewPath)
        readonly property bool previewVideoWithoutPlayer: bgRoot.previewingVideo
            && !LiveWallpaper.previewPlayerActive
            && !LiveWallpaper.queryInFlight
        readonly property bool showLiveVideo: bgRoot.wallpaperIsVideo
            && (Config.options.background.inShellVideo
                || (!bgRoot.previewVideoWithoutPlayer
                    && (bgRoot.previewingVideo || LiveWallpaper.available)))
        property string wallpaperPath: {
            if (!bgRoot.wallpaperIsVideo) return bgRoot.effectiveWallpaperPath;
            // The frame of the clip that is actually being shown — the
            // previewed one, or the one just applied. background.thumbnailPath
            // only exists once switchwall has encoded the proxy, so relying on
            // it kept the previous wallpaper's poster up for the whole apply
            // and for the whole preview encode.
            const still = Wallpapers.videoStillFor(bgRoot.effectiveWallpaperPath);
            if (still.length > 0) return still;
            if (bgRoot.previewVideoWithoutPlayer)
                return Wallpapers.displayPathFor(bgRoot.effectiveWallpaperPath);
            return Config.options.background.thumbnailPath || Wallpapers.displayPathFor(bgRoot.effectiveWallpaperPath);
        }
        property bool wallpaperSafetyTriggered: {
            const enabled = Config.options.workSafety.enable.wallpaper;
            const sensitiveWallpaper = (CF.StringUtils.stringListContainsSubstring(wallpaperPath.toLowerCase(), Config.options.workSafety.triggerCondition.fileKeywords));
            const sensitiveNetwork = (CF.StringUtils.stringListContainsSubstring(Network.networkName.toLowerCase(), Config.options.workSafety.triggerCondition.networkNameKeywords));
            return enabled && sensitiveWallpaper && sensitiveNetwork;
        }

        // Hide every personal wallpaper surface while a VNC client is
        // connected. This is a view-only suppression: the configured paths
        // stay intact and come back the moment the last client disconnects.
        readonly property bool vncSuppressed: (Config.options.background.vnc?.disableWallpaper ?? true)
            && (Vnc.clientConnected ?? false)
        readonly property bool wallpaperSuppressed: bgRoot.wallpaperSafetyTriggered || bgRoot.vncSuppressed

        // The decoded desktop clip only covers the screen once it really has
        // a frame; until then the still/poster stays up. In the external
        // mpvpaper mode the clip is played in-shell while locked, so the
        // still stays behind the video as its poster. Lock-side video is
        // covered by the opaque overlay, so app windows never show through.
        readonly property bool videoVisible: bgRoot.wallpaperIsVideo
            && bgRoot.videoRevealed
            && (Config.options.background.inShellVideo
                ? (!bgRoot.wallpaperSuppressed
                    && !bgRoot.hiddenForFullscreen
                    && !centeredWallpaper.centeredHidesFullWallpaper
                    && (desktopVideoLoader.item?.videoReady ?? false))
                : !GlobalStates.screenLocked)
        // The video surface is active on the desktop in in-shell mode, and on
        // the lock screen in both modes (including a separate lock wallpaper).
        readonly property bool videoSurfaceVisible: bgRoot.wallpaperIsVideo
            && ((Config.options.background.inShellVideo && bgRoot.videoRevealed)
                || GlobalStates.screenLocked)
            && !bgRoot.wallpaperSuppressed
            && !bgRoot.hiddenForFullscreen
            && !centeredWallpaper.centeredHidesFullWallpaper
        readonly property bool lockVideoPlaying: !(LiveWallpaper.manualPaused
            || LiveWallpaper.powerPaused || LiveWallpaper.vncPaused)
        property bool lockStreamHeld: false

        function refreshDesktopVideo() {
            if (!bgRoot.wallpaperIsVideo || bgRoot.wallpaperSuppressed) return;
            // Keep a poster ready for the moment the clip is paused, hidden or
            // still loading, and for the settings previews.
            Wallpapers.ensureVideoStill(bgRoot.effectiveWallpaperPath);
        }

        property bool shouldBlur: (GlobalStates.screenLocked && Config.options.lock.blur.enable)
        property color dominantColor: Appearance.colors.colPrimary
        property bool dominantColorIsDark: dominantColor.hslLightness < 0.5
        property color colText: {
            if (wallpaperSuppressed)
                return CF.ColorUtils.mix(Appearance.colors.colOnLayer0, Appearance.colors.colPrimary, 0.75);
            return (GlobalStates.screenLocked && shouldBlur) ? Appearance.colors.colOnLayer0 : CF.ColorUtils.colorWithLightness(Appearance.colors.colPrimary, (dominantColorIsDark ? 0.8 : 0.12));
        }
        Behavior on colText {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }

        // Decode wallpapers at screen resolution. Uploading a 5K+ image and its mipmaps to the GPU
        // stalls the render thread, and the GUI thread with it while an animation is running.
        readonly property size wallpaperSourceSize: Qt.size(Math.ceil(modelData.width * modelData.devicePixelRatio),
            Math.ceil(modelData.height * modelData.devicePixelRatio))

        property real transitionProgress: 1.0
        property bool transitionPending: false

        screen: modelData
        exclusionMode: ExclusionMode.Ignore
        // Promote immediately on lock: the session-lock surface is
        // transparent (only toolbars), so the backdrop window itself is what
        // hides app windows. Waiting for the blur zoom animation left a gap
        // where windows stayed visible behind the lock surface.
        WlrLayershell.layer: GlobalStates.screenLocked ? WlrLayer.Overlay : WlrLayer.Bottom
        WlrLayershell.namespace: "quickshell:background"
        WlrLayershell.keyboardFocus: GlobalStates.desktopWidgetKeyboardFocus
            ? WlrKeyboardFocus.OnDemand
            : WlrKeyboardFocus.None
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        color: {
            // Always keep an opaque cover behind the lock screen so a missing
            // or still-loading wallpaper cannot expose the desktop windows.
            if (!bgRoot.wallpaperSuppressed && !GlobalStates.screenLocked)
                return "transparent";
            // Opaque cover even for video: an external mpvpaper draws on
            // the Background layer below this window, and the lock overlay
            // or the VNC pause must not let it (or windows) show through.
            return CF.ColorUtils.mix(Appearance.colors.colLayer0, Appearance.colors.colPrimary, 0.75);
        }
        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }

        Component.onCompleted: {
            previousWallpaper.source = bgRoot.wallpaperSuppressed ? "" : bgRoot.wallpaperPath
            wallpaper.source = bgRoot.wallpaperSuppressed ? "" : bgRoot.wallpaperPath
            bgRoot.currentWallpaperSource = bgRoot.wallpaperPath
            bgRoot.previousWallpaperSource = ""
            bgRoot.transitionProgress = 1.0
            if (bgRoot.wallpaperAnimation !== "") {
                bgRoot.currentShader = bgRoot.wallpaperAnimation === "random"
                    ? bgRoot.shaderList[Math.floor(Math.random() * bgRoot.shaderList.length)]
                    : bgRoot.wallpaperAnimation
            }
            bgRoot.videoRevealed = bgRoot.showLiveVideo
            bgRoot.refreshDesktopVideo()
        }

        onEffectiveWallpaperPathChanged: bgRoot.refreshDesktopVideo()
        onWallpaperSafetyTriggeredChanged: bgRoot.refreshDesktopVideo()

        onVncSuppressedChanged: {
            bgRoot.refreshDesktopVideo()
            if (bgRoot.vncSuppressed) {
                // Clear both layers immediately: a stale pixmap would still
                // show the wallpaper behind the solid background color.
                bgRoot.transitionPending = false
                previousWallpaper.source = ""
                wallpaper.source = ""
                bgRoot.currentWallpaperSource = ""
                bgRoot.transitionProgress = 1.0
                bgRoot.videoRevealed = false
            } else {
                previousWallpaper.source = ""
                wallpaper.source = bgRoot.wallpaperPath
                bgRoot.currentWallpaperSource = bgRoot.wallpaperPath
                bgRoot.transitionProgress = 1.0
                bgRoot.videoRevealed = bgRoot.showLiveVideo
                bgRoot.refreshDesktopVideo()
            }
        }

        onWallpaperPathChanged: {
            bgRoot.videoRevealed = false
            if (wallpaperSuppressed) {
                bgRoot.transitionPending = false
                previousWallpaper.source = ""
                wallpaper.source = ""
                bgRoot.transitionProgress = 1.0
                return
            }
            if (bgRoot.wallpaperAnimation === "" || GlobalStates.startupLockPending) {
                bgRoot.transitionPending = false
                wallpaper.source = wallpaperPath
                previousWallpaper.source = wallpaperPath
                bgRoot.currentWallpaperSource = wallpaperPath
                if (!bgRoot.showLiveVideo) return
                bgRoot.videoRevealed = true
                return
            }

            previousWallpaper.source = bgRoot.currentWallpaperSource
            bgRoot.currentWallpaperSource = wallpaperPath
            if (bgRoot.wallpaperAnimation === "random") {
                bgRoot.currentShader = bgRoot.shaderList[Math.floor(Math.random() * bgRoot.shaderList.length)]
            } else {
                bgRoot.currentShader = bgRoot.wallpaperAnimation
            }
            bgRoot.transitionPending = true
            wallpaper.source = wallpaperPath
            if (wallpaper.status === Image.Ready) {
                bgRoot.transitionPending = false
                bgRoot.transitionProgress = 0.0
                transitionAnim.restart()
            }
        }

        NumberAnimation {
            id: transitionAnim
            target: bgRoot
            property: "transitionProgress"
            from: 0.0
            to: 1.0
            duration: 1000
            easing.type: Easing.InOutQuad
            onFinished: {
                previousWallpaper.source = bgRoot.currentWallpaperSource
                bgRoot.previousWallpaperSource = ""
                bgRoot.transitionProgress = 1.0
                bgRoot.videoRevealed = bgRoot.showLiveVideo
            }
        }

        Timer {
            id: wallpaperChangeTimer
            interval: Config.options.wallpaperSelector.changeInterval
            running: Config.options.wallpaperSelector.changeInterval > 0
            repeat: true
            onTriggered: {
                if (Wallpapers.folderModel.count > 0) {
                    Wallpapers.randomFromCurrentFolder()
                }
            }
        }

        Connections {
            target: Config
            function onRevisionChanged() {
                if (!Config.ready) return
                centeredWallpaper.setCenteredProgress(GlobalStates.screenLocked ? 0 : (centeredWallpaper.centeredOnlyWhenLocked ? 1 : 0))
                centeredWallpaper.centeredAnimationReady = true
            }
        }

        Connections {
            target: GlobalStates
            function onScreenLockedChanged() {
                if (!GlobalStates.screenLocked && !bgRoot.wallpaperSuppressed) {
                    bgRoot.videoRevealed = bgRoot.showLiveVideo
                }
            }
        }

        // The reveal decision depends on live player state: re-make it when
        // the poll flips (player back after an apply) or a preview query
        // answers — otherwise the desktop could stay on the poster forever.
        // In-shell video has no external player; its visibility is driven by
        // desktopVideo.videoReady instead, and flipping videoRevealed here
        // would skip the still transition.
        Connections {
            target: LiveWallpaper
            function onAvailableChanged() {
                if (!Config.options.background.inShellVideo && !bgRoot.wallpaperSuppressed)
                    bgRoot.videoRevealed = bgRoot.showLiveVideo
            }
            function onPreviewPlayerActiveChanged() {
                if (!Config.options.background.inShellVideo && !bgRoot.wallpaperSuppressed)
                    bgRoot.videoRevealed = bgRoot.showLiveVideo
            }
        }

        Item {
            anchors.fill: parent
            opacity: (bgRoot.hiddenForFullscreen || GlobalStates.startupLockPending) ? 0 : 1
            enabled: !bgRoot.hiddenForFullscreen
            
            Behavior on opacity {
                NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
            }

            Image {
                id: previousWallpaper
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                // Same size as `wallpaper` so this synchronous Image reuses its cached pixmap
                sourceSize: bgRoot.wallpaperSourceSize
                cache: true
                mipmap: true
                smooth: true
                layer.enabled: true
                visible: !bgRoot.videoVisible && !bgRoot.externalVideoActive
                opacity: (bgRoot.videoVisible || bgRoot.externalVideoActive) ? 0 : 1
            }

            StyledImage {
                id: wallpaper
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                sourceSize: bgRoot.wallpaperSourceSize
                cache: true
                smooth: true
                mipmap: true
                asynchronous: true
                layer.enabled: bgRoot.wallpaperIsVideo ? false : true
                visible: !blurLoader.active && !bgRoot.videoVisible && !bgRoot.externalVideoActive
                    && (bgRoot.wallpaperAnimation === "" || bgRoot.transitionProgress >= 1.0)
                    && !centeredWallpaper.centeredHidesFullWallpaper
                opacity: centeredWallpaper.centeredFullWallpaperOpacity()
                onStatusChanged: {
                    if (status === Image.Error) {
                        // A still that has not been generated yet — the
                        // previewed clip, or the one that was just applied
                        // and whose frame is still being cut: show the
                        // applied wallpaper rather than a black desktop. The
                        // still arrives shortly after and the next
                        // wallpaperPath change swaps it in.
                        const applied = Config.options.background.wallpaperPath;
                        if (source !== applied
                            && (bgRoot.previewVideoWithoutPlayer
                                || bgRoot.effectiveWallpaperPath !== applied)) {
                            source = applied;
                            return;
                        }
                        // Nothing left to fall back to. Finish the transition
                        // by hand: with transitionPending still set the
                        // animation never ran, videoRevealed stayed false for
                        // good and the live layer was never revealed — the
                        // wallpaper then looked applied but never played.
                        if (bgRoot.transitionPending) {
                            bgRoot.transitionPending = false;
                            previousWallpaper.source = bgRoot.currentWallpaperSource;
                            bgRoot.previousWallpaperSource = "";
                            bgRoot.transitionProgress = 1.0;
                            bgRoot.videoRevealed = bgRoot.showLiveVideo;
                        }
                        return;
                    }
                    if (status === Image.Ready && bgRoot.transitionPending) {
                        bgRoot.transitionPending = false
                        bgRoot.transitionProgress = 0.0
                        transitionAnim.restart()
                    }
                }
            }

            Loader {
                id: desktopVideoLoader
                anchors.fill: parent
                // Use a string URL (not a direct WallpaperMedia type reference)
                // so QtMultimedia/FFmpeg is not imported at parse time when
                // external mpvpaper mode is active.
                active: bgRoot.videoSurfaceVisible
                source: bgRoot.videoSurfaceVisible
                    ? Qt.resolvedUrl("../../common/widgets/WallpaperMedia.qml")
                    : ""
                onLoaded: {
                    if (!item) return;
                    item.anchors.fill = desktopVideoLoader;
                    item.showStill = false;
                    item.fillMode = Image.PreserveAspectCrop;
                }
                Binding {
                    target: desktopVideoLoader.item
                    property: "visible"
                    value: bgRoot.videoSurfaceVisible
                    when: desktopVideoLoader.item !== null
                }
                Binding {
                    target: desktopVideoLoader.item
                    property: "source"
                    value: bgRoot.effectiveWallpaperPath
                    when: desktopVideoLoader.item !== null
                }
                Binding {
                    target: desktopVideoLoader.item
                    property: "syncGroup"
                    value: GlobalStates.screenLocked && !WallpaperVideo.lockSharesDesktop ? "lock" : "desktop"
                    when: desktopVideoLoader.item !== null
                }
                Binding {
                    target: desktopVideoLoader.item
                    property: "playing"
                    value: GlobalStates.screenLocked ? bgRoot.lockVideoPlaying : !LiveWallpaper.paused
                    when: desktopVideoLoader.item !== null
                }
            }

            ShaderEffect {
                id: transitionEffect
                anchors.fill: parent
                visible: !blurLoader.active && bgRoot.wallpaperAnimation !== "" && !centeredWallpaper.centeredShapeActive && !bgRoot.videoRevealed && !bgRoot.externalVideoActive
                    && bgRoot.transitionProgress < 1.0

                property var fromImage: previousWallpaper
                property var toImage: wallpaper
                property var source1: previousWallpaper
                property var source2: wallpaper
                property real time: 0.0
                property real progress: bgRoot.transitionProgress
                property real aspectX: width / height
                property real aspectY: 1.0
                property vector2d aspectRatio: Qt.vector2d(aspectX, aspectY)
                property vector2d origin: Qt.vector2d(0.5, 0.5)

                fragmentShader: bgRoot.wallpaperAnimation !== ""
                    ? Qt.resolvedUrl(`shaders/${bgRoot.currentShader}.frag.qsb`)
                    : ""

                Timer {
                    interval: 16
                    repeat: true
                    running: transitionEffect.visible
                    onTriggered: transitionEffect.time += interval / 1000.0
                }
                onVisibleChanged: if (!visible) transitionEffect.time = 0.0
            }

            Loader {
                id: blurLoader
                // The blur is invisible while the centered wallpaper is active
                // (opaque shape + solid background cover it), so skip it to
                // save the expensive multi-sample blur pass on lock/unlock.
                active: Config.options.lock.blur.enable && !centeredWallpaper.centeredWallpaperEnabled
                    && !bgRoot.wallpaperIsVideo
                    && (GlobalStates.screenLocked || scaleAnim.running)
                    && !(bgRoot.userBlurActive || bgRoot.overviewBlurActive)
                anchors.fill: parent
                scale: GlobalStates.screenLocked ? Config.options.lock.blur.extraZoom : 1
                Behavior on scale {
                    NumberAnimation {
                        id: scaleAnim
                        duration: 400
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                    }
                }
                sourceComponent: GaussianBlur {
                    source: bgRoot.wallpaperAnimation === "" || bgRoot.transitionProgress >= 1.0 ? wallpaper : transitionEffect
                    radius: GlobalStates.screenLocked ? Config.options.lock.blur.radius : 0
                    samples: Config.options.lock.blur.size 
                    Rectangle {
                        opacity: GlobalStates.screenLocked ? 1 : 0
                        anchors.fill: parent
                        color: CF.ColorUtils.transparentize(Appearance.colors.colLayer0, 0.7)
                    }
                }
            }

            Loader {
                id: fastBlurLoader
                active: (bgRoot.userBlurActive || bgRoot.overviewBlurActive)
                    && (!GlobalStates.screenLocked || !centeredWallpaper.centeredWallpaperEnabled || bgRoot.blurFullScreen)
                anchors.fill: parent
                
                sourceComponent: Item {
                    id: blurRoot
                    anchors.fill: parent

                    readonly property real fadeWidth: 140
                    readonly property real blurRadius: 48
                    readonly property bool alignRight: Config.options.background.splitSide === "right"
                    property real coreWidth: bgRoot.blurFullScreen ? blurRoot.width : blurRoot.width * bgRoot.splitFraction

                    Behavior on coreWidth {
                        NumberAnimation { duration: 250; easing.type: Easing.OutCubic }
                    }

                    FastBlur {
                        id: blurLayer
                        anchors.fill: parent
                        source: bgRoot.wallpaperAnimation === "" || bgRoot.transitionProgress >= 1.0 ? wallpaper : transitionEffect
                        radius: Config.options.background.blurRadius

                        layer.enabled: !bgRoot.blurFullScreen
                        layer.effect: OpacityMask {
                            maskSource: Rectangle {
                                width: blurLayer.width
                                height: blurLayer.height
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: blurRoot.alignRight ? 1 - (blurRoot.coreWidth / blurRoot.width) : Math.max(0, (blurRoot.coreWidth - blurRoot.fadeWidth) / blurRoot.width); color: blurRoot.alignRight ? "transparent" : "white" }
                                    GradientStop { position: blurRoot.alignRight ? Math.min(1, 1 - (blurRoot.coreWidth - blurRoot.fadeWidth) / blurRoot.width) : Math.min(1, blurRoot.coreWidth / blurRoot.width); color: blurRoot.alignRight ? "white" : "transparent" }
                                }
                            }
                        }
                    }
                }
            }

            /* Multiple wallpapers */
            Loader {
                id: collageLoader
                anchors.fill: parent
                // Hidden (not unloaded) while suppressed, like every
                // other wallpaper surface above.
                visible: !bgRoot.wallpaperSuppressed
                active: Collage.enabled
                sourceComponent: MultipleWalls {
                    screen: bgRoot.screen
                    transitionDone: !bgRoot.transitionPending && bgRoot.transitionProgress >= 1.0
                }
            }

            /* Wallpaper Drop Area */
            WallpaperDropArea {
                anchors.fill: parent
            }

            /* Multiple wallpapers drop targets (below widgets so their drop areas win =) */
            Loader {
                anchors.fill: parent
                active: Collage.enabled && !Config.options.background.widgetsLocked && !GlobalStates.screenLocked && !!collageLoader.item
                sourceComponent: MultipleWallsDrop {
                    collage: collageLoader.item
                }
            }

            /* Centered Wallpaper */
            CenteredWallpaper {
                id: centeredWallpaper
                anchors.fill: parent
                screen: bgRoot.screen
                wallpaperPath: bgRoot.wallpaperSuppressed ? "" : bgRoot.wallpaperPath
                wallpaperIsVideo: bgRoot.wallpaperIsVideo
                wallpaperSuppressed: bgRoot.wallpaperSuppressed
            }

            /* Widgets Loader */
            WidgetCanvas {
                id: widgetCanvas
                anchors.fill: parent

                transitions: Transition {
                    PropertyAnimation {
                        properties: "width,height"
                        duration: Appearance.animation.elementMove.duration
                        easing.type: Appearance.animation.elementMove.type
                        easing.bezierCurve: Appearance.animation.elementMove.bezierCurve
                    }
                    AnchorAnimation {
                        duration: Appearance.animation.elementMove.duration
                        easing.type: Appearance.animation.elementMove.type
                        easing.bezierCurve: Appearance.animation.elementMove.bezierCurve
                    }
                }

                MouseArea {
                    id: centeredDesktopThumpArea
                    width: Math.max(1, centeredWallpaper.centeredShapeSize())
                    height: width
                    anchors.centerIn: parent
                    visible: centeredWallpaper.centeredWallpaperEnabled
                        && !GlobalStates.screenLocked
                        && (centeredWallpaper.centeredProgress < 1 || centeredWallpaper.centeredAnimating)
                    acceptedButtons: Qt.LeftButton
                    onClicked: GlobalStates.centeredWallpaperThumpRequested()
                }

                WidgetsLoader {
                    screen: bgRoot.screen
                    wallpaperItem: Collage.enabled && collageLoader.item ? collageLoader.item : wallpaper
                    // This flag is only the work-safety status text; VNC
                    // suppression is not a work-safety trigger.
                    wallpaperSafetyTriggered: bgRoot.wallpaperSafetyTriggered
                }
            }

            /* Multiple wallpapers editor */
            Loader {
                anchors.fill: parent
                active: Collage.enabled && !bgRoot.wallpaperSuppressed && !Config.options.background.widgetsLocked && !GlobalStates.screenLocked && !!collageLoader.item
                sourceComponent: MultipleWallsEditor {
                    collage: collageLoader.item
                }
            }

            /* Desktop menu */
            MouseArea {
                id: desktopRightClickArea
                anchors.fill: parent
                z: -2
                acceptedButtons: Qt.RightButton
                onClicked: (mouse) => {
                    GlobalStates.desktopMenuScreen = bgRoot.screen
                    GlobalStates.desktopMenuX = mouse.x
                    GlobalStates.desktopMenuY = mouse.y
                    GlobalStates.desktopMenuOpen = true
                }
            }
        }
    }
}
