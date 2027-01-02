import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

MouseArea {
    id: root
    property int columns: Config.options.wallpaperSelector.columns || 4
    property real previewCellAspectRatio: 4 / 3
    property bool useDarkMode: Appearance.m3colors.darkmode
    property bool showControls: false
    property string source: "local"
    property string selectedResolution: "1080p"
    property string selectedColorGroup: ""
    property bool toolbarVisible: showControls || Config.options.wallpaperSelector.showSearchbar
    property bool filterFieldFocused: false
    // The MoeWalls field lets arrows through to the grid while it is focused;
    // the local field deliberately swallows them for its own text cursor.
    property bool moeSearchFocused: false
    property Item activeFilterField: null

    // The "Live walls" shortcut follows the folder configured in
    // Settings > Background > Live Wallpaper Folder. If that setting is empty
    // (the default), use the folder that actually holds the current clip,
    // then the conventional Videos/Pictures locations. The old fallback was
    // a fixed ~/Videos/Wallpapers path, which does not exist on machines
    // whose clip folder is spelled differently (for example Walpapers).
    readonly property string configuredLiveWallsPath: {
        let configured = String(Config.options.wallpaperSelector.liveWallpapersPath ?? "").trim();
        if (configured.startsWith("~"))
            configured = `${Quickshell.env("HOME")}${configured.slice(1)}`;
        return configured.replace(/\/+$/, "");
    }

    // A video wallpaper is the best hint for where the user keeps live walls.
    readonly property string liveWallsVideoParent: {
        const current = FileUtils.trimFileProtocol(String(Config.options.background.wallpaperPath ?? ""));
        if (!Images.isVideoPath(current)) return "";
        return FileUtils.parentDirectory(current).replace(/\/+$/, "");
    }

    // Directories.* are XDG URLs ("file:///home/..."), not filesystem paths.
    // The probe used to hand them to `[ -d ]` as-is, which only ever matched
    // the empty "file:" directory tree the shell's mkdir calls leave behind
    // in its working directory — so it reported that garbage as the live
    // wallpaper folder and the tab opened Home instead of the clips. It only
    // worked while the current wallpaper was a video, because that one
    // candidate is derived from a path that was already cleaned: "partially
    // worked".
    function cleanDirCandidate(path) {
        return FileUtils.trimFileProtocol(String(path ?? "")).replace(/\/+$/, "");
    }

    readonly property var liveWallsCandidates: {
        const list = [];
        const add = p => {
            const clean = root.cleanDirCandidate(p);
            if (clean.length > 0 && !list.includes(clean)) list.push(clean);
        };
        add(root.configuredLiveWallsPath);
        add(root.liveWallsVideoParent);
        add(`${Directories.videos}/Wallpapers`);
        add(`${Directories.videos}`);
        add(`${Directories.pictures}/Wallpapers`);
        add(`${Directories.home}`);
        return list;
    }

    // Only a directory that passed the test -d probe may be handed to
    // Wallpapers.setDirectory(): the service ignores missing paths, which is
    // what made the tab look dead.
    property string resolvedLiveWallsPath: ""
    // The probe command waiting to run, and whether a newer request arrived
    // while one was already in flight.
    property var pendingProbeCommand: null
    property bool probeDirty: false

    readonly property string liveWallsPath: root.resolvedLiveWallsPath.length > 0
        ? root.resolvedLiveWallsPath
        : (root.liveWallsVideoParent
            || root.cleanDirCandidate(root.configuredLiveWallsPath)
            || root.cleanDirCandidate(`${Directories.videos}/Wallpapers`))

    function probeLiveWalls() {
        const candidates = root.liveWallsCandidates;
        if (candidates.length === 0) return;
        root.pendingProbeCommand = ["bash", "-c",
            'for d in "$@"; do [ -d "$d" ] && { printf "%s" "$d"; exit 0; }; done',
            "_"].concat(candidates);
        // Never restart a probe that is still running: killing it and
        // starting again within the same tick is dropped, which left
        // resolvedLiveWallsPath empty and the tab dead on first open.
        if (liveWallsProbe.running) {
            root.probeDirty = true;
            return;
        }
        root.startLiveWallsProbe();
    }

    function startLiveWallsProbe() {
        if (root.pendingProbeCommand === null) return;
        liveWallsProbe.command = root.pendingProbeCommand;
        liveWallsProbe.running = true;
    }

    Process {
        id: liveWallsProbe
        stdout: StdioCollector {
            onStreamFinished: {
                // Keep the previous answer when a run finds nothing: a
                // transient failure must not retire a folder that exists.
                const found = text.trim();
                if (found.length > 0) root.resolvedLiveWallsPath = found;
            }
        }
        onExited: {
            if (!root.probeDirty) return;
            root.probeDirty = false;
            root.startLiveWallsProbe();
        }
    }

    // Open the grid in the folder that matches the current wallpaper: images
    // in the image wallpaper folder, clips in the live-walls folder. Otherwise
    // the selector always started in Pictures/Wallpapers and a video user saw
    // only image cells.
    function openForCurrentWallpaper() {
        const current = FileUtils.trimFileProtocol(String(Config.options.background.wallpaperPath ?? ""));
        if (Images.isVideoPath(current)) {
            const liveDir = root.liveWallsVideoParent || root.liveWallsPath;
            if (liveDir.length > 0) Wallpapers.setDirectory(liveDir);
            return;
        }
        const imageDir = current.length > 0
            ? FileUtils.parentDirectory(current)
            : FileUtils.trimFileProtocol(`${Directories.pictures}/Wallpapers`);
        if (imageDir.length > 0) Wallpapers.setDirectory(imageDir);
    }

    Component.onCompleted: {
        root.probeLiveWalls();
        root.openForCurrentWallpaper();
    }
    onLiveWallsCandidatesChanged: root.probeLiveWalls()
    Component.onDestruction: {
        Wallpapers.stopPreview();
    }

    property var quickDirs: [
        { icon: "home",       name: "Home   ",       path: `${Directories.home}`,                alwaysVisible: Config.options.wallpaperSelector.showHomePath },
        { icon: "wallpaper",  name: "Wallpapers   ", path: `${Directories.pictures}/Wallpapers`, alwaysVisible: true },
        { icon: "video_library", name: "Live walls   ", path: root.liveWallsPath, alwaysVisible: true },
        { 
            icon: "image",     
            name: Config.options.wallpaperSelector.userPath?.trim().length > 0 
                ? Config.options.wallpaperSelector.userPath.split("/").filter(s => s.length > 0).pop() + "   "
                : "Custom   ",
            path: Config.options.wallpaperSelector.userPath, 
            alwaysVisible: Config.options.wallpaperSelector.userPath?.trim().length > 0 
        }
    ]

    // Wallhaven 9-color filter groups — surfaced in the header array like blapples' picker.
    readonly property var wallhavenColorGroups: [
        { hex: "cc0000", name: Translation.tr("Red"),       q: "660000,990000,cc0000,cc3333" },
        { hex: "ff6600", name: Translation.tr("Orange"),    q: "ffcc33,ff9900,ff6600" },
        { hex: "cccc33", name: Translation.tr("Yellow"),    q: "666600,999900,cccc33,ffff00" },
        { hex: "669900", name: Translation.tr("Green"),     q: "77cc33,669900,336600" },
        { hex: "66cccc", name: Translation.tr("Cyan"),      q: "66cccc,0099cc" },
        { hex: "0066cc", name: Translation.tr("Blue"),      q: "0066cc,0099cc,333399" },
        { hex: "663399", name: Translation.tr("Purple"),    q: "ea4c88,993399,663399,333399" },
        { hex: "996633", name: Translation.tr("Brown"),     q: "cc6633,996633,663300" },
        { hex: "999999", name: Translation.tr("Grayscale"), q: "000000,999999,cccccc,ffffff,424153" }
    ]

    function updateThumbnails() {
        const item = gridLoader.item;
        const totalImageMargin = (Appearance.sizes.wallpaperSelectorItemMargins + Appearance.sizes.wallpaperSelectorItemPadding) * 2;
        const cellW = item?.cellWidth ?? (wallpaperGridBackground.width / root.columns);
        const cellH = item?.cellHeight ?? (cellW / root.previewCellAspectRatio);
        const thumbnailSizeName = Images.thumbnailSizeNameForDimensions(cellW - totalImageMargin, cellH - totalImageMargin);
        // Regenerate for the folder that is open. This used to jump back to
        // Pictures/Wallpapers, so updating thumbnails in Live walls left the
        // view on the wrong folder.
        Qt.callLater(() => Wallpapers.generateThumbnail(thumbnailSizeName));
    }

    function handleFilePasting(event) {
        const currentClipboardEntry = Cliphist.entries[0];
        if (/^\d+\tfile:\/\/\S+/.test(currentClipboardEntry)) {
            const url = StringUtils.cleanCliphistEntry(currentClipboardEntry);
            Wallpapers.setDirectory(FileUtils.trimFileProtocol(decodeURIComponent(url)));
            event.accepted = true;
        } else {
            event.accepted = false;
        }
    }

    function selectWallpaperPath(filePath) {
        if (filePath && filePath.length > 0) {
            if (GlobalStates.wallpaperSelectorTarget === "lockWall") {
                Wallpapers.select(filePath, root.useDarkMode, finalPath => {
                    Config.options.background.lockWall = finalPath;
                    GlobalStates.wallpaperSelectorTarget = "wallpaper";
                    GlobalStates.wallpaperSelectorOpen = false;
                });
            } else {
                // No revert to the old wallpaper first. apply() records the
                // new path before it drops the preview, so a wallpaper that
                // is already on screen as a preview stays there: applying it
                // no longer flashes back to the previous wallpaper and
                // reloads the new one, which is what stopping the preview
                // here used to do. apply() ends the preview itself (and
                // restores the player when the previewed file is not the one
                // being applied).
                Wallpapers.select(filePath, root.useDarkMode);
            }
        }
    }

    acceptedButtons: Qt.BackButton | Qt.ForwardButton
    onPressed: event => {
        if (event.button === Qt.BackButton) {
            Wallpapers.navigateBack();
        } else if (event.button === Qt.ForwardButton) {
            Wallpapers.navigateForward();
        }
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
            Wallpapers.stopPreview();
            GlobalStates.wallpaperSelectorOpen = false;
            event.accepted = true;
        } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_V) {
            root.handleFilePasting(event);
        } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_F) {
            if (Config.options.wallpaperSelector.showSearchbar) {
                Config.options.wallpaperSelector.showSearchbar = false
                showControls = false
            } else {
                showControls = !showControls
            }
            event.accepted = true;
        } else if (event.modifiers & Qt.AltModifier && event.key === Qt.Key_Up) {
            Wallpapers.navigateUp();
            event.accepted = true;
        } else if (event.modifiers & Qt.AltModifier && event.key === Qt.Key_Left) {
            Wallpapers.navigateBack();
            event.accepted = true;
        } else if (event.modifiers & Qt.AltModifier && event.key === Qt.Key_Right) {
            Wallpapers.navigateForward();
            event.accepted = true;
        } else if (event.key === Qt.Key_Left) {
            if (!root.filterFieldFocused || root.moeSearchFocused) gridLoader.item?.moveSelection(-1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Right) {
            if (!root.filterFieldFocused || root.moeSearchFocused) gridLoader.item?.moveSelection(1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Up) {
            if (!root.filterFieldFocused || root.moeSearchFocused) gridLoader.item?.moveSelection(-root.columns);
            event.accepted = true;
        } else if (event.key === Qt.Key_Down) {
            if (!root.filterFieldFocused || root.moeSearchFocused) gridLoader.item?.moveSelection(root.columns);
            event.accepted = true;
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (!root.filterFieldFocused || root.moeSearchFocused) gridLoader.item?.activateCurrent();
            event.accepted = true;
        } else if (event.key === Qt.Key_Backspace) {
            if (!root.filterFieldFocused) {
                root.activeFilterField?.forceActiveFocus();
            }
            event.accepted = true;
        } else if (event.key === Qt.Key_Slash) {
            root.activeFilterField?.forceActiveFocus();
            event.accepted = true;
        } else {
            const field = root.activeFilterField;
            if (field && event.text.length > 0 && !root.filterFieldFocused) {
                field.text += event.text;
                field.cursorPosition = field.text.length;
                field.forceActiveFocus();
            }
            event.accepted = true;
        }
    }

    implicitHeight: mainLayout.implicitHeight
    implicitWidth: mainLayout.implicitWidth

    StyledRectangularShadow {
        target: wallpaperGridBackground
    }

    Rectangle {
        id: wallpaperGridBackground
        anchors {
            fill: parent
            margins: Appearance.sizes.elevationMargin
        }
        focus: true
        border.width: 1
        border.color: Appearance.colors.colLayer0Border
        color: Appearance.colors.colLayer0
        radius: Appearance.rounding.windowRounding

        implicitWidth: gridColumnLayout.implicitWidth
        implicitHeight: gridColumnLayout.implicitHeight

        RowLayout {
            id: mainLayout
            anchors.fill: parent
            anchors.topMargin: 0
            anchors.bottomMargin: 8
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            spacing: -4
            z: 1

            ColumnLayout {
                id: gridColumnLayout
                Layout.fillWidth: true
                Layout.fillHeight: true

                Item {
                    id: topBar
                    Layout.fillWidth: true
                    Layout.margins: 16
                    Layout.leftMargin: 20
                    implicitHeight: 56

                    RowLayout {
                        anchors {
                            left: parent.left
                            verticalCenter: parent.verticalCenter
                        }
                        spacing: 8

                        MaterialShapeWrappedMaterialSymbol {
                            wrappedShape: MaterialShape.Shape.Gem
                            text: "image"
                            iconSize: Appearance.font.pixelSize.larger
                        }

                        StyledText {
                            text: Translation.tr("Wallpaper Selector")
                            font.pixelSize: Appearance.font.pixelSize.large
                        }
                    }

                    Toolbar {
                        anchors.centerIn: parent
                        visible: root.source !== "blapples" && root.source !== "naive" && root.source !== "wallhaven"
                        colBackground: Appearance.colors.colLayer1
                        outerShadow: true
                        glass: true

                        Loader {
                            active: root.source === "local"
                            visible: active
                            sourceComponent: RowLayout {
                                spacing: 4
                                Repeater {
                                    model: root.quickDirs
                                    delegate: RippleButton {
                                        id: dirBtn
                                        required property var modelData
                                        implicitHeight: 38
                                        buttonRadius: height / 2
                                        visible: modelData.alwaysVisible
                                        toggled: Wallpapers.directory === Qt.resolvedUrl(modelData.path)
                                        colBackgroundToggled: Appearance.colors.colSecondaryContainer
                                        colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                                        colRippleToggled: Appearance.colors.colSecondaryContainerActive
                                        onClicked: {
                                            // create = true: a shortcut pill
                                            // can point at a conventional
                                            // folder that does not exist yet,
                                            // and the service otherwise
                                            // ignores missing paths — which
                                            // swallowed the click and made
                                            // the pill look broken.
                                            // modelData.path already carries
                                            // the probed live-walls folder
                                            // when there is one.
                                            Wallpapers.setDirectory(modelData.path, true);
                                        }
                                        contentItem: RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 12
                                            spacing: 6
                                            MaterialSymbol {
                                                text: dirBtn.modelData.icon
                                                iconSize: Appearance.font.pixelSize.larger
                                                color: dirBtn.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                                                fill: dirBtn.toggled ? 1 : 0
                                            }
                                            StyledText {
                                                text: dirBtn.modelData.name
                                                color: dirBtn.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Loader {
                            active: root.source !== "local" && root.source !== "blapples" && root.source !== "naive" && root.source !== "wallhaven" && root.source !== "moewalls" && root.source !== "motionbgs"
                            visible: active
                            sourceComponent: RowLayout {
                                spacing: 4
                                Repeater {
                                    model: ["1080p", "2K", "4K"]
                                    delegate: RippleButton {
                                        required property string modelData
                                        implicitHeight: 38
                                        buttonRadius: height / 2
                                        toggled: root.selectedResolution === modelData
                                        colBackgroundToggled: Appearance.colors.colSecondaryContainer
                                        colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                                        colRippleToggled: Appearance.colors.colSecondaryContainerActive
                                        onClicked: root.selectedResolution = modelData
                                        contentItem: StyledText {
                                            anchors.centerIn: parent
                                            text: modelData
                                            color: parent.toggled
                                                ? Appearance.colors.colOnSecondaryContainer
                                                : Appearance.colors.colOnLayer2
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Loader {
                        active: root.source === "naive" || root.source === "blapples" || root.source === "wallhaven"
                        visible: active
                        anchors.centerIn: parent
                        sourceComponent: CustomColorSelectionArray {
                            currentValue: root.source === "wallhaven" ? WallhavenSearch.colors : root.selectedColorGroup
                            options: root.source === "wallhaven"
                                ? [{ value: "", displayName: Translation.tr("All colors"), color: "transparent", rainbow: true }]
                                    .concat(root.wallhavenColorGroups.map(g => ({ value: g.q, displayName: g.name, color: "#" + g.hex })))
                                : [
                                    { value: "",       displayName: Translation.tr("All colors"), color: "transparent", rainbow: true },
                                    { value: "red",    displayName: Translation.tr("Red"),        color: "#E0483E" },
                                    { value: "orange", displayName: Translation.tr("Orange"),     color: "#E08A3E" },
                                    { value: "yellow", displayName: Translation.tr("Yellow"),     color: "#E0C93E" },
                                    { value: "green",  displayName: Translation.tr("Green"),      color: "#6CBF5C" },
                                    { value: "blue",   displayName: Translation.tr("Blue"),       color: "#4C7FE0" },
                                    { value: "purple", displayName: Translation.tr("Purple"),     color: "#8A5CE0" },
                                ]
                            onSelected: newValue => {
                                if (root.source === "wallhaven") {
                                    // setColor toggles: picking the active color clears it.
                                    // Skip only the no-op "All colors" while already clear.
                                    if (newValue === "" && WallhavenSearch.colors === "") return
                                    WallhavenSearch.setColor(newValue)
                                } else {
                                    root.selectedColorGroup = newValue
                                }
                            }
                        }
                    }

                    RowLayout {
                        anchors {
                            right: parent.right
                            rightMargin: 8
                            verticalCenter: parent.verticalCenter
                        }
                        spacing: 6

                        StyledComboBox {
                            id: sourceCombo
                            glass: true
                            implicitWidth: 120
                            model: [
                                { value: "local",     displayName: Translation.tr("Local") },
                { value: "moewalls",  displayName: Translation.tr("MoeWalls") },
                { value: "motionbgs", displayName: Translation.tr("MotionBGs") },
                                { value: "wallhaven", displayName: Translation.tr("Wallhaven") },
                                { value: "blapples",  displayName: Translation.tr("Blapples") },
                                { value: "naive",     displayName: Translation.tr("NA-ive") },
                                { value: "unsplash",  displayName: Translation.tr("Unsplash") },
                                { value: "pexels",    displayName: Translation.tr("Pexels") },
                            ]
                            textRole: "displayName"
                            onCurrentIndexChanged: {
                                root.source = model[currentIndex].value
                                root.forceActiveFocus()
                            }
                        }

                        // Keep the combo in sync if the source is ever set
                        // outside the dropdown (for example by a restored
                        // picker state or a shortcut).
                        Connections {
                            target: root
                            function onSourceChanged() {
                                const idx = sourceCombo.model.findIndex(entry => entry.value === root.source);
                                if (idx >= 0 && sourceCombo.currentIndex !== idx)
                                    sourceCombo.currentIndex = idx;
                            }
                        }

                        RippleButton {
                            implicitWidth: 36
                            implicitHeight: 36
                            buttonRadius: height / 2
                            toggled: root.toolbarVisible
                            glass: true
                            colBackground: Appearance.colors.colSecondaryContainer
                            onClicked: {
                                if (Config.options.wallpaperSelector.showSearchbar) {
                                    Config.options.wallpaperSelector.showSearchbar = false
                                    showControls = false
                                } else {
                                    showControls = !showControls
                                }
                            }
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "search"
                                iconSize: Appearance.font.pixelSize.larger
                                color: root.toolbarVisible
                                    ? Appearance.colors.colOnPrimary
                                    : Appearance.colors.colOnSecondaryContainer
                            }
                            StyledToolTip {
                                text: Translation.tr("Toggle search toolbar (Ctrl+F)")
                            }
                        }
                    }
                }

                Item {
                    id: gridDisplayRegion
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Loader {
                        id: gridLoader
                        anchors.fill: parent
                        // The search/filter toolbar floats over the bottom of
                        // this region. Reserve its height so the last row of
                        // thumbnails (and their hover download buttons) never
                        // sits under it and stays clickable.
                        anchors.bottomMargin: root.toolbarVisible ? extraOptions.implicitHeight + 16 : 0
                        Behavior on anchors.bottomMargin {
                            NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
                        }
                        sourceComponent: root.source === "local" ? localGridComponent
                            : root.source === "wallhaven" ? wallhavenGridComponent
                            : root.source === "moewalls" ? moewallsGridComponent
                            : root.source === "motionbgs" ? motionbgsGridComponent
                            : onlineGridComponent
                    }

                    Component {
                        id: localGridComponent
                        LocalWallpaperGrid {
                            columns: root.columns
                            previewCellAspectRatio: root.previewCellAspectRatio
                            onWallpaperSelected: path => root.selectWallpaperPath(path)
                        }
                    }

                    Component {
                        id: moewallsGridComponent
                        MoeWallsGrid {
                            columns: root.columns
                            previewCellAspectRatio: root.previewCellAspectRatio
                            configuredLiveWallsDir: root.liveWallsPath
                            // No onWallpaperSelected: the download runs in the
                            // MoeWalls service (it must survive this picker
                            // closing) and applies the wallpaper itself.
                        }
                    }

                    Component {
                        id: motionbgsGridComponent
                        MotionBGsGrid {
                            columns: root.columns
                            previewCellAspectRatio: root.previewCellAspectRatio
                            configuredLiveWallsDir: root.liveWallsPath
                            // Download runs in the MotionBGs singleton so it
                            // survives closing the picker and tries max -> min
                            // available qualities automatically.
                        }
                    }

                    Component {
                        id: wallhavenGridComponent
                        WallhavenSearchGrid {
                            columns: root.columns
                            previewCellAspectRatio: root.previewCellAspectRatio
                            useDarkMode: root.useDarkMode
                            onWallpaperApplied: {
                                if (Config.options.wallpaperSelector.closeAfterSelection)
                                    GlobalStates.wallpaperSelectorOpen = false;
                            }
                        }
                    }

                    Component {
                        id: onlineGridComponent
                        OnlineWallpaperGrid {
                            provider: root.source
                            resolution: root.selectedResolution
                            colorGroup: root.selectedColorGroup
                            onWallpaperSelected: path => root.selectWallpaperPath(path)
                            onUpdateThumbnailsRequested: root.updateThumbnails()
                        }
                    }

                    MouseArea {
                        id: sortMenuDismissArea
                        anchors.fill: parent
                        visible: sortMenuPopup.open
                        z: 9
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: sortMenuPopup.open = false
                    }

                    BouncyPopup {
                        id: sortMenuPopup
                        transformOrigin: Item.Bottom
                        z: 10
                        anchors.bottom: extraOptions.top
                        anchors.horizontalCenter: extraOptions.horizontalCenter
                        anchors.bottomMargin: 8
                        implicitWidth: sortMenuContent.implicitWidth + 24
                        implicitHeight: sortMenuContent.implicitHeight + 20

                        StyledRectangularShadow {
                            target: sortMenuBackground
                        }

                        Rectangle {
                            id: sortMenuBackground
                            anchors.fill: parent
                            radius: Appearance.rounding.normal
                            color: Appearance.m3colors.m3surfaceContainer
                            border.width: 1
                            border.color: Appearance.colors.colLayer0Border

                            ColumnLayout {
                                id: sortMenuContent
                                anchors.centerIn: parent
                                spacing: 3

                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 10
                                    Layout.rightMargin: 10
                                    Layout.topMargin: 4
                                    Layout.bottomMargin: 2
                                    text: Translation.tr("Sort wallpapers")
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colSubtext
                                }

                                Repeater {
                                    model: [
                                        { id: "custom",   name: Translation.tr("Custom (manual order)"), icon: "dashboard_customize" },
                                        { id: "time",     name: Translation.tr("Date added (newest first)"), icon: "schedule" },
                                        { id: "time_rev", name: Translation.tr("Date added (oldest first)"), icon: "history" },
                                        { id: "name",     name: Translation.tr("Name (A to Z)"), icon: "sort_by_alpha" },
                                        { id: "name_rev", name: Translation.tr("Name (Z to A)"), icon: "sort_by_alpha" },
                                        { id: "size",     name: Translation.tr("Size (largest first)"), icon: "straighten" },
                                        { id: "size_rev", name: Translation.tr("Size (smallest first)"), icon: "straighten" },
                                    ]

                                    delegate: RippleButton {
                                        id: sortItemBtn
                                        required property var modelData
                                        implicitHeight: 32
                                        implicitWidth: 230
                                        buttonRadius: Appearance.rounding.small
                                        toggled: Wallpapers.sortMode === modelData.id
                                        colBackgroundToggled: Appearance.colors.colSecondaryContainer
                                        colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                                        colRippleToggled: Appearance.colors.colSecondaryContainerActive
                                        onClicked: {
                                            Wallpapers.setSortMode(modelData.id);
                                            sortMenuPopup.open = false;
                                        }

                                        contentItem: RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            spacing: 8

                                            MaterialSymbol {
                                                text: sortItemBtn.modelData.icon
                                                iconSize: Appearance.font.pixelSize.normal
                                                color: sortItemBtn.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                                            }

                                            StyledText {
                                                Layout.fillWidth: true
                                                text: sortItemBtn.modelData.name
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                color: sortItemBtn.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                                            }

                                            MaterialSymbol {
                                                visible: sortItemBtn.toggled
                                                text: "check"
                                                iconSize: Appearance.font.pixelSize.small
                                                color: Appearance.colors.colPrimary
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        id: extraOptions
                        anchors {
                            bottom: parent.bottom
                            horizontalCenter: parent.horizontalCenter
                            bottomMargin: 8
                        }
                        spacing: 6
                        z: root.toolbarVisible ? 2 : -1
                        opacity: root.toolbarVisible ? 1 : 0
                        transform: Translate {
                            y: root.toolbarVisible ? 0 : 20
                            Behavior on y {
                                NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
                            }
                        }
                        Behavior on opacity {
                            NumberAnimation { duration: 250; easing.type: Easing.OutCubic }
                        }

                        Loader {
                            active: root.source === "local"
                            visible: active
                            sourceComponent: Toolbar {
                                glass: true
                                IconToolbarButton {
                                    implicitWidth: height
                                    onClicked: {
                                        Wallpapers.openFallbackPicker(root.useDarkMode);
                                        GlobalStates.wallpaperSelectorOpen = false;
                                    }
                                    altAction: () => {
                                        Wallpapers.openFallbackPicker(root.useDarkMode);
                                        GlobalStates.wallpaperSelectorOpen = false;
                                        Config.options.wallpaperSelector.useSystemFileDialog = true;
                                    }
                                    text: "open_in_new"
                                    StyledToolTip {
                                        text: Translation.tr("Use the system file picker instead\nRight-click to make this the default behavior")
                                    }
                                }
                                IconToolbarButton {
                                    implicitWidth: height
                                    onClicked: Wallpapers.randomFromCurrentFolder()
                                    text: "ifl"
                                    StyledToolTip {
                                        text: Translation.tr("Random wallpaper from current folder")
                                    }
                                }
                                IconToolbarButton {
                                    implicitWidth: height
                                    onClicked: root.useDarkMode = !root.useDarkMode
                                    text: root.useDarkMode ? "dark_mode" : "light_mode"
                                    StyledToolTip {
                                        text: root.useDarkMode
                                            ? Translation.tr("Switch to light mode")
                                            : Translation.tr("Switch to dark mode")
                                    }
                                }
                                IconToolbarButton {
                                    implicitWidth: height
                                    onClicked: root.updateThumbnails()
                                    text: "reset_image"
                                    StyledToolTip {
                                        text: Translation.tr("Update thumbnails")
                                    }
                                }
                                IconToolbarButton {
                                    implicitWidth: height
                                    toggled: sortMenuPopup.open
                                    onClicked: sortMenuPopup.open = !sortMenuPopup.open
                                    text: "sort"
                                    StyledToolTip {
                                        text: Translation.tr("Sort wallpapers")
                                    }
                                }
                                ToolbarTextField {
                                    id: filterField
                                    Component.onCompleted: {
                                        root.activeFilterField = filterField
                                        Wallpapers.searchQuery = text
                                    }
                                    Component.onDestruction: if (root.activeFilterField === filterField) root.activeFilterField = null
                                    placeholderText: focus
                                        ? Translation.tr("Search wallpapers")
                                        : Translation.tr("Search wallpapers")
                                    clip: true
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    onTextChanged: Wallpapers.searchQuery = text
                                    onActiveFocusChanged: root.filterFieldFocused = activeFocus
                                    Keys.onPressed: event => {
                                        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_V) {
                                            root.handleFilePasting(event);
                                            event.accepted = true;
                                            return;
                                        }
                                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                            event.accepted = true;
                                            return;
                                        }
                                        if (text.length !== 0) {
                                            if (event.key === Qt.Key_Down) { event.accepted = true; return; }
                                            if (event.key === Qt.Key_Up)   { event.accepted = true; return; }
                                        }
                                        event.accepted = false;
                                    }
                                }
                            }
                        }

                        Loader {
                            active: root.source !== "local" && root.source !== "wallhaven" && root.source !== "moewalls" && root.source !== "motionbgs"
                            visible: active
                            sourceComponent: Toolbar {
                                glass: true
                                ToolbarTextField {
                                    id: onlineSearchField
                                    Component.onCompleted: {
                                        root.activeFilterField = onlineSearchField
                                        OnlineWallpapers.query = text
                                    }
                                    Component.onDestruction: if (root.activeFilterField === onlineSearchField) root.activeFilterField = null
                                    placeholderText: Translation.tr("Search online wallpapers")
                                    clip: true
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    onTextChanged: OnlineWallpapers.query = text
                                    onAccepted: OnlineWallpapers.fetch()
                                    onActiveFocusChanged: root.filterFieldFocused = activeFocus
                                    Connections {
                                        target: GlobalStates
                                        function onWallpaperSelectorOpenChanged() {
                                            if (!GlobalStates.wallpaperSelectorOpen) onlineSearchField.text = ""
                                        }
                                    }
                                    Keys.onPressed: event => {
                                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                            event.accepted = true;
                                            return;
                                        }
                                        event.accepted = false;
                                    }
                                }
                                IconToolbarButton {
                                    implicitWidth: height
                                    text: "refresh"
                                    onClicked: OnlineWallpapers.fetch()
                                }
                            }
                        }

                        Loader {
                            active: root.source === "moewalls"
                            visible: active
                            sourceComponent: Toolbar {
                                id: moeToolbar
                                glass: true
                                property bool ready: false

                                Timer {
                                    id: moeSearchDebounce
                                    interval: 500
                                    onTriggered: MoeWalls.fetch()
                                }

                                ToolbarTextField {
                                    id: moeSearchField
                                    Component.onCompleted: {
                                        root.activeFilterField = moeSearchField
                                        Qt.callLater(() => moeToolbar.ready = true)
                                    }
                                    Component.onDestruction: {
                                        if (root.activeFilterField === moeSearchField) root.activeFilterField = null
                                        root.moeSearchFocused = false
                                    }
                                    text: MoeWalls.query
                                    placeholderText: Translation.tr("Search MoeWalls")
                                    Layout.preferredWidth: 180
                                    clip: true
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    onTextChanged: {
                                        if (MoeWalls.query === text) return
                                        MoeWalls.query = text
                                        if (moeToolbar.ready) moeSearchDebounce.restart()
                                    }
                                    onAccepted: {
                                        moeSearchDebounce.stop()
                                        MoeWalls.fetch()
                                    }
                                    onActiveFocusChanged: {
                                        root.filterFieldFocused = activeFocus
                                        root.moeSearchFocused = activeFocus
                                    }
                                    Keys.onPressed: event => {
                                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                            // onAccepted owns the fetch; doing
                                            // it here as well sends two searches.
                                            moeSearchDebounce.stop()
                                            event.accepted = true
                                            return
                                        }
                                        // Leave arrows to the root handler so
                                        // they keep navigating the result grid.
                                        event.accepted = false
                                    }
                                }

                                StyledComboBox {
                                    id: moeCategoryCombo
                                    implicitWidth: 120
                                    model: MoeWalls.categories
                                    textRole: "displayName"
                                    Component.onCompleted: {
                                        const idx = MoeWalls.categories.findIndex(c => c.value === MoeWalls.category);
                                        if (idx >= 0) currentIndex = idx;
                                    }
                                    onActivated: index => {
                                        const next = MoeWalls.categories[index]?.value ?? "anime";
                                        moeSearchDebounce.stop();
                                        MoeWalls.query = "";
                                        MoeWalls.category = next;
                                        MoeWalls.fetch();
                                        root.forceActiveFocus();
                                    }
                                }

                                // Same Page X / Y controls as Wallhaven. The
                                // parser supplies the site's real last page.
                                RowLayout {
                                    // Stay visible while a page is loading:
                                    // the results model is cleared then, and
                                    // the controls must not flicker away.
                                    visible: MoeWalls.loading || MoeWalls.results.count > 0
                                        || MoeWalls.lastPage > 1
                                    spacing: 4

                                    IconToolbarButton {
                                        implicitWidth: height
                                        enabled: !MoeWalls.loading && MoeWalls.page > 1
                                        text: "chevron_left"
                                        onClicked: MoeWalls.prevPage()
                                    }

                                    ToolbarTextField {
                                        id: moePageField
                                        implicitWidth: Math.max(40, moePageField.contentWidth + 24)
                                        horizontalAlignment: Text.AlignHCenter
                                        text: MoeWalls.page.toString()
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        inputMethodHints: Qt.ImhDigitsOnly
                                        validator: IntValidator {
                                            bottom: 1
                                            top: Math.max(1, MoeWalls.lastPage)
                                        }
                                        onAccepted: {
                                            const p = parseInt(text);
                                            if (p > 0 && p <= MoeWalls.lastPage) {
                                                MoeWalls.goToPage(p);
                                            } else {
                                                text = MoeWalls.page.toString();
                                            }
                                        }
                                        onActiveFocusChanged: {
                                            root.filterFieldFocused = activeFocus;
                                            root.moeSearchFocused = activeFocus;
                                        }
                                        Connections {
                                            target: MoeWalls
                                            function onFetched() {
                                                moePageField.text = MoeWalls.page.toString();
                                            }
                                        }
                                    }

                                    StyledText {
                                        text: "/ " + MoeWalls.lastPage
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: Appearance.colors.colSubtext
                                    }

                                    IconToolbarButton {
                                        implicitWidth: height
                                        enabled: !MoeWalls.loading && MoeWalls.page < MoeWalls.lastPage
                                        text: "chevron_right"
                                        onClicked: MoeWalls.nextPage()
                                    }
                                }

                                IconToolbarButton {
                                    implicitWidth: height
                                    text: "refresh"
                                    onClicked: MoeWalls.fetch()
                                    StyledToolTip { text: Translation.tr("Refresh search results") }
                                }
                            }
                        }

                        Loader {
                            active: root.source === "motionbgs"
                            visible: active
                            sourceComponent: Toolbar {
                                id: motionbgsToolbar
                                glass: true
                                property bool ready: false

                                Timer {
                                    id: motionbgsSearchDebounce
                                    interval: 500
                                    onTriggered: MotionBGs.fetch()
                                }

                                ToolbarTextField {
                                    id: motionbgsSearchField
                                    Component.onCompleted: {
                                        root.activeFilterField = motionbgsSearchField
                                        Qt.callLater(() => motionbgsToolbar.ready = true)
                                    }
                                    Component.onDestruction: {
                                        if (root.activeFilterField === motionbgsSearchField) root.activeFilterField = null
                                        root.moeSearchFocused = false
                                    }
                                    text: MotionBGs.query
                                    placeholderText: Translation.tr("Search MotionBGs")
                                    Layout.preferredWidth: 180
                                    clip: true
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    onTextChanged: {
                                        if (MotionBGs.query === text) return
                                        MotionBGs.query = text
                                        if (motionbgsToolbar.ready) motionbgsSearchDebounce.restart()
                                    }
                                    onAccepted: {
                                        motionbgsSearchDebounce.stop()
                                        MotionBGs.fetch()
                                    }
                                    onActiveFocusChanged: {
                                        root.filterFieldFocused = activeFocus
                                        root.moeSearchFocused = activeFocus
                                    }
                                    Keys.onPressed: event => {
                                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                            motionbgsSearchDebounce.stop()
                                            event.accepted = true
                                            return
                                        }
                                        event.accepted = false
                                    }
                                }

                                StyledComboBox {
                                    id: motionbgsCategoryCombo
                                    implicitWidth: 120
                                    model: MotionBGs.categories
                                    textRole: "displayName"
                                    Component.onCompleted: {
                                        const idx = MotionBGs.categories.findIndex(c => c.value === MotionBGs.category);
                                        if (idx >= 0) currentIndex = idx;
                                    }
                                    onActivated: index => {
                                        const next = MotionBGs.categories[index]?.value ?? "";
                                        motionbgsSearchDebounce.stop();
                                        MotionBGs.query = "";
                                        MotionBGs.category = next;
                                        MotionBGs.fetch();
                                        root.forceActiveFocus();
                                    }
                                }

                                RowLayout {
                                    visible: MotionBGs.loading || MotionBGs.results.count > 0
                                        || MotionBGs.page > 1
                                    spacing: 4

                                    IconToolbarButton {
                                        implicitWidth: height
                                        enabled: !MotionBGs.loading && MotionBGs.page > 1
                                        text: "chevron_left"
                                        onClicked: MotionBGs.prevPage()
                                    }

                                    StyledText {
                                        text: MotionBGs.page.toString()
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: Appearance.colors.colSubtext
                                        horizontalAlignment: Text.AlignHCenter
                                        Layout.minimumWidth: 24
                                    }

                                    IconToolbarButton {
                                        implicitWidth: height
                                        enabled: !MotionBGs.loading && MotionBGs.hasMore
                                        text: "chevron_right"
                                        onClicked: MotionBGs.nextPage()
                                    }
                                }

                                IconToolbarButton {
                                    implicitWidth: height
                                    text: "refresh"
                                    onClicked: MotionBGs.fetch()
                                    StyledToolTip { text: Translation.tr("Refresh search results") }
                                }
                            }
                        }

                        Loader {
                            active: root.source === "wallhaven"
                            visible: active
                            sourceComponent: Toolbar {
                                glass: true
                                id: wallhavenToolbar

                                property bool _searchFieldReady: false

                                Timer {
                                    id: searchDebounce
                                    interval: 500
                                    onTriggered: WallhavenSearch.search(wallhavenSearchField.text, 1)
                                }

                                ToolbarTextField {
                                    id: wallhavenSearchField
                                    Component.onDestruction: if (root.activeFilterField === wallhavenSearchField) root.activeFilterField = null
                                    text: WallhavenSearch.currentQuery
                                    placeholderText: Translation.tr("Search Wallhaven...")
                                    Layout.preferredWidth: 220
                                    onTextChanged: {
                                        if (wallhavenToolbar._searchFieldReady)
                                            searchDebounce.restart()
                                    }
                                    onAccepted: {
                                        searchDebounce.stop()
                                        WallhavenSearch.search(text, 1)
                                    }
                                    onActiveFocusChanged: root.filterFieldFocused = activeFocus
                                    Keys.onPressed: event => {
                                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                            event.accepted = true
                                            return
                                        }
                                        event.accepted = false
                                    }
                                    Component.onCompleted: {
                                        root.activeFilterField = wallhavenSearchField
                                        Qt.callLater(() => wallhavenToolbar._searchFieldReady = true)
                                    }
                                }

                                RowLayout {
                                    visible: WallhavenSearch.currentResults.length > 0
                                    spacing: 4

                                    IconToolbarButton {
                                        implicitWidth: height
                                        enabled: !WallhavenSearch.fetching && WallhavenSearch.currentPage > 1
                                        text: "chevron_left"
                                        onClicked: WallhavenSearch.previousPage()
                                    }

                                    ToolbarTextField {
                                        id: wallhavenPageField
                                        implicitWidth: Math.max(40, wallhavenPageField.contentWidth + 24)
                                        horizontalAlignment: Text.AlignHCenter
                                        text: WallhavenSearch.currentPage.toString()
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        inputMethodHints: Qt.ImhDigitsOnly
                                        validator: IntValidator { bottom: 1; top: WallhavenSearch.lastPage }
                                        onAccepted: {
                                            const p = parseInt(text);
                                            if (p > 0 && p <= WallhavenSearch.lastPage) {
                                                WallhavenSearch.search(WallhavenSearch.currentQuery, p);
                                            } else {
                                                text = WallhavenSearch.currentPage.toString();
                                            }
                                        }
                                        Connections {
                                            target: WallhavenSearch
                                            function onSearchCompleted() {
                                                wallhavenPageField.text = WallhavenSearch.currentPage.toString();
                                            }
                                        }
                                    }

                                    StyledText {
                                        text: "/ " + WallhavenSearch.lastPage
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: Appearance.colors.colSubtext
                                    }

                                    IconToolbarButton {
                                        implicitWidth: height
                                        enabled: !WallhavenSearch.fetching && WallhavenSearch.currentPage < WallhavenSearch.lastPage
                                        text: "chevron_right"
                                        onClicked: WallhavenSearch.nextPage()
                                    }
                                }

                                IconToolbarButton {
                                    implicitWidth: height
                                    text: "tune"
                                    toggled: gridLoader.item?.showSettings
                                    onClicked: { if (gridLoader.item) gridLoader.item.toggleSettings() }
                                    StyledToolTip {
                                        text: Translation.tr("Wallhaven search settings")
                                    }
                                }

                                IconToolbarButton {
                                    implicitWidth: height
                                    text: root.useDarkMode ? "dark_mode" : "light_mode"
                                    onClicked: root.useDarkMode = !root.useDarkMode
                                    StyledToolTip {
                                        text: Translation.tr("Toggle light/dark mode for applied wallpaper")
                                    }
                                }

                                IconToolbarButton {
                                    implicitWidth: height
                                    text: "refresh"
                                    onClicked: WallhavenSearch.search(WallhavenSearch.currentQuery, 1)
                                    StyledToolTip {
                                        text: Translation.tr("Refresh search results")
                                    }
                                }
                            }
                        }

                        ToolbarPairedFab {
                            iconText: "close"
                            glass: true
                            onClicked: {
                                Wallpapers.stopPreview();
                                GlobalStates.wallpaperSelectorOpen = false;
                            }
                        }
                    }
                }
            }
        }
    }

    Connections {
        target: GlobalStates
        function onWallpaperSelectorOpenChanged() {
            if (GlobalStates.wallpaperSelectorOpen && monitorIsFocused) {
                if (root.source === "local")
                    root.activeFilterField?.forceActiveFocus()
                else
                    root.forceActiveFocus()
            } else if (!GlobalStates.wallpaperSelectorOpen) {
                sortMenuPopup.open = false;
                Wallpapers.stopPreview();
                WallhavenSearch.clearQuery();
            }
        }
    }

    // closeAfterSelection is driven by apply(), which a double-click reaches
    // on its SECOND press. Closing the panel there made the trailing release
    // land on whatever is behind it — the click escaped the picker. Hold the
    // close for slightly longer than a click so the gesture finishes inside
    // the panel.
    Timer {
        id: closeAfterSelectTimer
        interval: 350
        onTriggered: GlobalStates.wallpaperSelectorOpen = false
    }

    Connections {
        target: Wallpapers
        function onChanged() {
            if (Config.options.wallpaperSelector.closeAfterSelection)
                closeAfterSelectTimer.restart();
        }
    }
}
