import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Qt5Compat.GraphicalEffects
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions as CF
import "."

Item {
    id: root
    property real contentPadding: 8
    property int currentPage: 0
    property bool showingProfile: false
    property bool isMinimal: Config.options.settings.style === "minimal"
    property int savedReadWriteDelay: Config.readWriteDelay

    function goToTarget(target) {
        const idx = root.pages.findIndex(p => p.id === target.page);
        if (idx < 0) return;
        root.currentPage = idx;
        root.showingProfile = false;
        if (!target.label) return;

        const loader = pagesRepeater.itemAt(idx);
        if (!loader) return;
        const run = () => loader.item?.goTo(target.label, target.section, target.subsection);
        if (loader.item) {
            run();
        } else {
            const onceLoaded = () => {
                loader.loaded.disconnect(onceLoaded);
                run();
            };
            loader.loaded.connect(onceLoaded);
        }
    }

    Connections {
        target: GlobalStates
        function onSettingsTargetChanged() {
            const target = GlobalStates.settingsTarget;
            if (!target) return;
            root.goToTarget(target);
            GlobalStates.settingsTarget = null;
        }
    }

    // The collapsible ContentSections of the page that is open right now.
    function pageSectionIds() {
        const ids = []
        const walk = (item) => {
            if (!item) return
            if (item.sectionId !== undefined && item.collapsible === true)
                ids.push(item.sectionId)
            const kids = item.children ?? []
            for (let i = 0; i < kids.length; i++) walk(kids[i])
        }
        walk(GlobalStates.currentPageInstance)
        return ids
    }

    function setPageSectionsCollapsed(collapsed) {
        const ids = root.pageSectionIds()
        if (ids.length === 0) return

        let list = Config.options.settings.collapsedSections.slice()
        for (let i = 0; i < ids.length; i++) {
            const idx = list.indexOf(ids[i])
            if (collapsed && idx === -1) list.push(ids[i])
            else if (!collapsed && idx !== -1) list.splice(idx, 1)
        }
        Config.options.settings.collapsedSections = list
    }

    // Ctrl+K: the window's keyScope in Settings.qml owns the shortcut and
    // calls this, because the search field lives in this file and an id is
    // only visible inside the file that declares it.
    function focusSearch() {
        settingsSearch.forceActiveFocus()
    }

    onCurrentPageChanged: {
        if (root.pages[currentPage]?.id === "about") {
            if (SystemInfo.cpu === "") SystemInfo.refresh()
            Updates.refresh()
        }
    }
    
    property var pages: SettingsPages.pages
    readonly property bool compactSidebar: Config.options.settings.sidebarDensity === "compact"

    // Pages load one at a time after the panel has painted. Activating every
    // loader in one callback builds all ~16 pages on the GUI thread before the
    // first frame, which made opening Settings look frozen. The current page
    // is always loaded by the Loader binding below; this index only advances
    // the background preload, so a click on a not-yet-loaded page still wins.
    property int preloadUpTo: -1

    Component.onCompleted: {
        // A tile can set settingsTarget before the panel has been created
        // (settingsOpen flips from false to true in the same gesture). The
        // Connections handler below only sees changes after creation, so
        // resolve any pending target here as well.
        const pendingTarget = GlobalStates.settingsTarget
        if (pendingTarget) {
            root.goToTarget(pendingTarget)
            GlobalStates.settingsTarget = null
        }
        Config.readWriteDelay = 0
        // The settings pages used to own this: with the Hyprland pane split
        // into six pages, each of them asking would race six rewrites of the
        // same overrides file, so the shell does it once for the panel.
        if (WM.compositor === "hyprland") {
            HyprlandOptions.refresh()
            HyprlandConfig.applyFromConfig()
        }
        preloadTimer.start()
    }

    // Restore the delay this panel forced to 0, so leaving Settings does
    // not leave every later config write racing its own reload.
    Component.onDestruction: {
        Config.readWriteDelay = root.savedReadWriteDelay
    }

    Timer {
        id: preloadTimer
        interval: 180
        repeat: true
        running: false
        onTriggered: {
            if (!Config.ready) return
            if (root.preloadUpTo + 1 >= root.pages.length) {
                running = false
                return
            }
            root.preloadUpTo += 1
        }
    }

    ColumnLayout {
        anchors {
            fill: parent
            margins: contentPadding
        }

        // z keeps the header above the nav/content row, so the results pane
        // can overhang it instead of shoving the layout apart.
        Item {
            id: searchHeader
            z: 2
            Layout.fillWidth: true
            implicitHeight: searchRow.implicitHeight

            RowLayout {
                id: searchRow
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                spacing: 8

                // Collapses the rail to icons only. The same value is exposed
                // in Settings > Interface > Sidebar, so both stay in sync.
                IconToolbarButton {
                    text: root.compactSidebar ? "left_panel_open" : "left_panel_close"
                    onClicked: Config.options.settings.sidebarDensity =
                        root.compactSidebar ? "default" : "compact"
                    StyledToolTip {
                        text: root.compactSidebar
                            ? Translation.tr("Expand sidebar")
                            : Translation.tr("Collapse sidebar")
                    }
                }

                MaterialSymbol {
                    text: "search"
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colOnSurfaceVariant
                }

                ToolbarTextField {
                    id: settingsSearch
                    Layout.fillWidth: true
                    placeholderText: Translation.tr("Search settings…")

                    // Enter activates the highlighted row; arrows move the
                    // highlight; Escape clears the query first and only then
                    // lets the event reach the window and close it.
                    onAccepted: searchPane.acceptCurrent()
                    Keys.onPressed: (event) => {
                        if (event.key === Qt.Key_Down) {
                            searchPane.moveSelection(1);
                            event.accepted = true;
                            return;
                        }
                        if (event.key === Qt.Key_Up) {
                            searchPane.moveSelection(-1);
                            event.accepted = true;
                            return;
                        }
                        if (event.key === Qt.Key_Escape && text !== "") {
                            text = "";
                            event.accepted = true;
                        }
                    }
                }

                // Collapse or expand every block of the page that is open
                // right now; the state lives in settings.collapsedSections,
                // the same list the section headers toggle one by one.
                IconToolbarButton {
                    text: "unfold_less"
                    onClicked: root.setPageSectionsCollapsed(true)
                    StyledToolTip {
                        text: Translation.tr("Collapse all")
                    }
                }
                IconToolbarButton {
                    text: "unfold_more"
                    onClicked: root.setPageSectionsCollapsed(false)
                    StyledToolTip {
                        text: Translation.tr("Expand all")
                    }
                }
            }

            SettingsSearchPane {
                id: searchPane
                anchors.top: searchRow.bottom
                anchors.topMargin: 6
                anchors.left: searchRow.left
                anchors.right: searchRow.right
                query: settingsSearch.text
                onDismissed: settingsSearch.text = ""
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: contentPadding

            Rectangle {
                id: navRailWrapper
                Layout.fillHeight: true
                Layout.margins: 0
                implicitWidth: navRail.expanded ? 195 : fab.baseSize
                color: isMinimal ? "transparent" : Appearance.colors.colLayer1
                radius: Appearance.rounding.normal

                Behavior on implicitWidth {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }

                NavigationRail {
                    id: navRail
                    anchors { left: parent.left; right: parent.right; top: parent.top; bottom: parent.bottom; leftMargin: root.compactSidebar ? 0 : 20 }
                    spacing: root.compactSidebar ? 4 : 10
                    // Compact is an explicit mode: only the icons are shown,
                    // whatever the window width. Without it the rail still
                    // expands on wide settings windows.
                    expanded: !root.compactSidebar && root.width > 900

                    Item {
                        id: profileRowContainer
                        visible: true
                        Layout.fillWidth: false
                        Layout.alignment: root.compactSidebar ? Qt.AlignHCenter : Qt.AlignLeft
                        Layout.margins: isMinimal ? 0 : 5
                        Layout.topMargin: root.compactSidebar ? 8 : 15
                        Layout.bottomMargin: isMinimal ? -30 : 0
                        implicitHeight: profileRow.implicitHeight
                        implicitWidth: profileRow.implicitWidth

                        RowLayout {
                            id: profileRow
                            anchors.fill: parent
                            spacing: 10

                            UserAvatar {
                                width: root.compactSidebar ? 36 : 48
                                height: root.compactSidebar ? 36 : 48
                            }

                            ColumnLayout {
                                spacing: 2
                                Layout.fillWidth: true
                                // Compact shows the avatar alone.
                                visible: !isMinimal && navRail.expanded

                                StyledText {
                                    text: Config.options.profile.displayName === "" ? SystemInfo.username : Config.options.profile.displayName
                                    font.pixelSize: Appearance.font.pixelSize.normal
                                    color: Appearance.colors.colOnLayer1
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                    Layout.maximumWidth: 100
                                }

                                StyledText {
                                    id: distroText
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colSubtext
                                    elide: Text.ElideRight
                                    Layout.maximumWidth: 100

                                    text: {
                                        const d = Config.options.profile.descriptionText
                                        if (d === "::uptime::") return Translation.tr("Up • %1").arg(DateTime.uptime)
                                        return SystemInfo.distroName
                                    }
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.showingProfile = !root.showingProfile
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: root.compactSidebar ? 32 : (isMinimal ? 50 : 160)
                        Layout.alignment: root.compactSidebar ? Qt.AlignHCenter : Qt.AlignLeft
                        Layout.topMargin: isMinimal ? 30 : -5
                        Layout.bottomMargin: isMinimal ? -30 : 0
                        height: 2
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: "transparent" }
                            GradientStop { position: 0.2; color: Appearance.colors.colOutline }
                            GradientStop { position: 0.8; color: Appearance.colors.colOutline }
                            GradientStop { position: 1.0; color: "transparent" }
                        }
                        opacity: 0.15
                    }

                    FloatingActionButton {
                        id: fab
                        visible: !isMinimal
                        Layout.bottomMargin: -25
                        property bool justCopied: false
                        iconText: justCopied ? "check" : "edit"
                        buttonText: justCopied ? Translation.tr("Path copied") : Translation.tr("Config file")
                        expanded: navRail.expanded
                        downAction: () => {
                            Qt.openUrlExternally(`${Directories.config}/illogical-impulse/user-overrides.json`);
                        }
                        altAction: () => {
                            Quickshell.clipboardText = CF.FileUtils.trimFileProtocol(`${Directories.config}/illogical-impulse/user-overrides.json`);
                            fab.justCopied = true;
                            revertTextTimer.restart()
                        }
                        Timer {
                            id: revertTextTimer
                            interval: 1500
                            onTriggered: fab.justCopied = false
                        }
                        StyledToolTip {
                            text: Translation.tr("Open the shell config file\nAlternatively right-click to copy path")
                        }
                    }

                    NavigationRailTabArray {
                        currentIndex: root.currentPage
                        expanded: navRail.expanded
                        // Take the space the column has left over, so an
                        // overflowing tab list scrolls instead of being pushed
                        // past the bottom of the card.
                        Layout.fillHeight: true
                        // Without this the Flickable is only as wide as the
                        // icon/label column; the wheel over the rest of the
                        // rail then does nothing.
                        Layout.fillWidth: true
                        colToggled: root.showingProfile ? "transparent" : Appearance.colors.colSecondaryContainer
                        Repeater {
                            model: root.pages
                            NavigationRailButton {
                                required property var index
                                required property var modelData
                                toggled: root.currentPage === index && !root.showingProfile
                                onPressed: {
                                    root.currentPage = index
                                    root.showingProfile = false
                                }
                                expanded: navRail.expanded
                                buttonIcon: modelData.icon
                                buttonIconRotation: modelData.iconRotation || 0
                                buttonText: modelData.name
                                showToggledHighlight: false
                            }
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: "transparent"
                radius: Appearance.rounding.screenRounding - Appearance.sizes.hyprlandGapsOut

                Item {
                    anchors.fill: parent

                    Repeater {
                        id: pagesRepeater
                        model: root.pages
                        Loader {
                            id: pageLoader
                            required property var modelData
                            required property var index
                            source: modelData.component

                            // Loader.item is null until the page is active, so
                            // binding active to it is a feedback loop. Keep a
                            // separate "already loaded" flag instead.
                            property bool everLoaded: false
                            active: Config.ready && (root.currentPage === index || everLoaded || index <= root.preloadUpTo)

                            anchors.fill: parent

                            property bool isActive: root.currentPage === index && !root.showingProfile
                            opacity: isActive ? 1 : 0
                            enabled: isActive
                            visible: isActive
                            anchors.topMargin: isActive ? 0 : 12

                            onLoaded: {
                                if (root.currentPage === index) {
                                    GlobalStates.currentPageInstance = item;
                                }
                                // Defer the flag: writing it inside onLoaded
                                // re-enters the active binding synchronously.
                                Qt.callLater(() => { everLoaded = true; });
                            }

                            onIsActiveChanged: {
                                if (isActive && item) {
                                    GlobalStates.currentPageInstance = item;
                                } else if (!isActive && GlobalStates.currentPageInstance === item) {
                                    GlobalStates.currentPageInstance = null;
                                }
                            }

                            Behavior on opacity {
                                NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                            }
                            Behavior on anchors.topMargin {
                                NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                            }
                        }
                    }

                    Loader {
                        id: profileLoader
                        property bool everLoaded: false
                        active: root.showingProfile || everLoaded
                        anchors.fill: parent
                        source: Qt.resolvedUrl("pages/Profile.qml")

                        onLoaded: Qt.callLater(() => { everLoaded = true; })

                        property bool isActive: root.showingProfile
                        opacity: isActive ? 1 : 0
                        enabled: isActive
                        visible: isActive
                        anchors.topMargin: isActive ? 0 : 12

                        onIsActiveChanged: {
                            if (isActive && item) {
                                GlobalStates.currentPageInstance = item;
                            } else if (!isActive && GlobalStates.currentPageInstance === item) {
                                GlobalStates.currentPageInstance = null;
                            }
                        }

                        Behavior on opacity {
                            NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                        }
                        Behavior on anchors.topMargin {
                            NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                        }
                    }
                }
            }
        }
    }
}