import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import "."

/**
 * A two-column Settings shell: a macOS-style sidebar of named panes and one
 * content pane. Style names remain density presets so existing configs keep
 * working; the page model and the compatibility aliases stay stable for
 * Settings.qml's key handling and the hosted tests.
 */
Item {
    id: root

    readonly property bool narrow: root.width < 700
    readonly property int minimumContentWidth: 360

    property string selectedPageId: ""
    readonly property var detailPageData: {
        const detail = GlobalStates.settingsDetail;
        if (!detail) return null;
        return {
            id: "network-detail",
            category: "Network & internet",
            group: "connectivity",
            parentId: detail.kind === "wifi" ? "wifi" : "bluetooth",
            name: detail.title ?? "",
            summary: "",
            icon: detail.icon ?? detail.kind,
            file: "NetworkDetailPane.qml",
            path: "modules/ii/settings/NetworkDetailPane.qml",
            component: Qt.resolvedUrl("NetworkDetailPane.qml")
        };
    }
    readonly property var currentPageData: root.selectedPageId === "network-detail"
        ? root.detailPageData
        : SettingsPages.byId(root.selectedPageId)

    property bool userSidebarOpen: false
    property bool userSidebarCollapsed: false
    property bool sidebarCompact: false

    readonly property bool sidebarVisible: root.narrow ? root.userSidebarOpen : !root.userSidebarCollapsed

    // Compatibility surface used by Settings.qml and the hosted tests.
    readonly property var pages: SettingsPages.pages
    property int currentPage: 0
    property bool showingProfile: false

    readonly property var sidebarItem: sidebarLoader.item
    readonly property var searchFieldItem: sidebarLoader.item?.searchField ?? null
    readonly property var contentLoader: pageContentLoader
    readonly property var contentPaneItem: contentPane
    readonly property var backButtonItem: backButton
    readonly property var breadcrumbItem: breadcrumb

    function applyStylePreset() {
        root.sidebarCompact = Config.options.settings.style === "minimal";
        root.userSidebarOpen = false;
        root.userSidebarCollapsed = false;
    }

    function toggleSidebar() {
        if (root.narrow) root.userSidebarOpen = !root.userSidebarOpen;
        else root.userSidebarCollapsed = !root.userSidebarCollapsed;
    }

    function openSection(parentId) {
        sidebarLoader.item?.expandGroup(parentId);
    }

    function openPage(pageId) {
        if (pageId === "network-detail") {
            if (!root.detailPageData) return;
            sidebarLoader.item?.expandGroup(root.detailPageData.parentId);
            root.selectedPageId = pageId;
            if (root.narrow) root.userSidebarOpen = false;
            return;
        }
        // Leaving the dynamic record means the 4th-level row goes away;
        // opening a record again recreates it from the row's settings button.
        if (GlobalStates.settingsDetail !== null) GlobalStates.settingsDetail = null;
        const page = SettingsPages.byId(pageId);
        if (!page) return;
        if (page.parentId) sidebarLoader.item?.expandGroup(page.parentId);
        root.selectedPageId = pageId;
        if (root.narrow) root.userSidebarOpen = false;
    }

    function back() {
        root.selectedPageId = "";
        if (root.narrow) root.userSidebarOpen = true;
        else ensureWidePage();
    }

    function goToTarget(target) {
        const page = target.page === "network-detail"
            ? root.detailPageData
            : SettingsPages.byId(target.page);
        if (!page) return;
        root.openPage(page.id);
        const run = () => pageContentLoader.item?.goTo(target.label, target.section, target.subsection);
        if (pageContentLoader.item) run();
        else {
            const onceLoaded = () => {
                pageContentLoader.loaded.disconnect(onceLoaded);
                run();
            };
            pageContentLoader.loaded.connect(onceLoaded);
        }
    }

    function focusSearch() {
        if (root.narrow && !root.userSidebarOpen) root.userSidebarOpen = true;
        Qt.callLater(() => { const item = sidebarLoader.item; item?.focusSearch(); item?.searchField?.forceActiveFocus(); });
    }

    function ensureWidePage() {
        if (root.selectedPageId === "network-detail" && root.detailPageData) return;
        if (root.selectedPageId && SettingsPages.byId(root.selectedPageId)) return;
        const fallback = SettingsPages.pagesInGroup("profile")[0]?.id ?? SettingsPages.pages[0].id;
        root.openPage(fallback);
    }

    function pageSectionIds() {
        const ids = [];
        const walk = item => {
            if (!item) return;
            if (item.sectionId !== undefined && item.collapsible === true) ids.push(item.sectionId);
            const kids = item.children ?? [];
            for (let i = 0; i < kids.length; i++) walk(kids[i]);
        };
        walk(GlobalStates.currentPageInstance);
        return ids;
    }

    function setPageSectionsCollapsed(collapsed) {
        const ids = root.pageSectionIds();
        if (ids.length === 0) return;
        let list = Config.options.settings.collapsedSections.slice();
        for (let i = 0; i < ids.length; i++) {
            const idx = list.indexOf(ids[i]);
            if (collapsed && idx === -1) list.push(ids[i]);
            else if (!collapsed && idx !== -1) list.splice(idx, 1);
        }
        Config.options.settings.collapsedSections = list;
    }

    function fitLoadedPage() {
        const loader = pageContentLoader;
        if (!loader.item) return;
        loader.item.forceWidth = true;
        loader.item.baseWidth = Math.max(0, contentPane.width - 40);
    }

    Component.onCompleted: {
        root.applyStylePreset();
        const pendingTarget = GlobalStates.settingsTarget;
        if (pendingTarget) {
            root.goToTarget(pendingTarget);
            GlobalStates.settingsTarget = null;
        } else {
            root.ensureWidePage();
        }
    }

    onNarrowChanged: {
        if (!root.narrow) root.ensureWidePage();
    }

    onSelectedPageIdChanged: {
        const idx = root.pages.findIndex(page => page.id === root.selectedPageId);
        root.currentPage = idx < 0 ? 0 : idx;
        if (root.selectedPageId === "") GlobalStates.currentPageInstance = null;
    }

    Connections {
        target: Config.options.settings
        function onStyleChanged() { root.applyStylePreset(); }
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

    Rectangle {
        id: sidebarShell
        objectName: "settingsSidebar"
        visible: root.sidebarVisible
        z: root.narrow ? 5 : 1
        width: visible ? (sidebarLoader.item?.paneWidth ?? 264) : 0
        anchors {
            top: parent.top
            bottom: parent.bottom
            left: parent.left
        }
        color: Appearance.colors.colSurfacePane
        radius: Appearance.rounding.normal

        // Loaded by URL: Quickshell's virtual qs module does not register a
        // sibling component added in this change as a QML type at runtime.
        Loader {
            id: sidebarLoader
            anchors.fill: parent
            source: Qt.resolvedUrl("SettingsSidebarPane.qml")

            onLoaded: {
                item.selectedPageId = Qt.binding(() => root.selectedPageId);
                item.compact = Qt.binding(() => root.sidebarCompact);
            }

            Connections {
                target: sidebarLoader.item
                function onPageSelected(pageId) { root.openPage(pageId); }
            }
        }
    }

    // A tap outside the narrow overlay closes it; wide layouts keep the
    // sidebar visible until the user collapses it.
    MouseArea {
        anchors.fill: parent
        z: 4
        enabled: root.narrow && root.userSidebarOpen
        onClicked: root.userSidebarOpen = false
    }

    Rectangle {
        id: contentPane
        anchors {
            top: parent.top
            bottom: parent.bottom
            left: root.narrow ? parent.left : sidebarShell.right
            leftMargin: (!root.narrow && sidebarShell.visible) ? 8 : 0
            right: parent.right
        }
        // Transparent on purpose: the window already paints the window
        // surface. Painting the same ~0.9 alpha colour again would composite
        // into an effectively opaque pane and hide the compositor blur behind
        // the whole Settings window (the sidebar below keeps its own tint).
        color: "transparent"
        radius: Appearance.rounding.normal
        clip: true

        // The empty-state hint overlays the pane instead of sharing the
        // ColumnLayout with the page loader. This shell does not re-run a
        // layout when a child's visibility changes at runtime: the hint is
        // visible while no page is selected yet, and as a fill-height sibling
        // it kept half of the pane reserved after a page opened, pushing the
        // page 314 px down. As an overlay it reserves nothing, so the page
        // loader always gets the full space under the toolbar; the hint paints
        // underneath the toolbar chrome and only while no page is selected.
        Item {
            id: emptyPane
            anchors.fill: parent
            visible: root.selectedPageId === ""

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 12

                MaterialSymbol {
                    Layout.alignment: Qt.AlignHCenter
                    iconSize: 48
                    text: "explore"
                    color: Appearance.colors.colPrimary
                }
                StyledText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: Translation.tr("Select a pane")
                    color: Appearance.colors.colOnSurface
                    font.pixelSize: Appearance.font.pixelSize.title
                }
                RippleButton {
                    Layout.alignment: Qt.AlignHCenter
                    buttonIcon: "menu"
                    buttonText: Translation.tr("Open navigation")
                    onClicked: {
                        root.userSidebarOpen = true
                        root.focusSearch()
                    }
                }
            }
        }

        ColumnLayout {
            anchors {
                fill: parent
                margins: 12
            }
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.preferredHeight: root.narrow && root.selectedPageId !== "" ? 36 : 0
                Layout.maximumHeight: root.narrow && root.selectedPageId !== "" ? 36 : 0
                visible: root.narrow && root.selectedPageId !== ""
                spacing: 8

                RippleButton {
                    id: backButton
                    objectName: "unifiedBackButton"
                    Layout.preferredWidth: 36
                    Layout.preferredHeight: 36
                    visible: root.narrow && root.selectedPageId !== ""
                    buttonRadius: Appearance.rounding.small
                    onClicked: root.back()
                    contentItem: MaterialSymbol {
                        iconSize: 20
                        text: "arrow_back"
                        color: Appearance.colors.colOnSurface
                        anchors.centerIn: parent
                    }
                }

                StyledText {
                    id: breadcrumb
                    objectName: "unifiedBreadcrumb"
                    Layout.fillWidth: true
                    visible: root.narrow && root.selectedPageId !== ""
                    text: (root.currentPageData?.group ?? "") + " › " + (root.currentPageData?.name ?? root.selectedPageId)
                    color: Appearance.colors.colOnSurfaceVariant
                    font.pixelSize: Appearance.font.pixelSize.small
                    elide: Text.ElideRight
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 36
                Layout.fillHeight: false
                visible: true
                spacing: 6

                IconToolbarButton {
                    text: root.sidebarVisible ? "left_panel_close" : "left_panel_open"
                    onClicked: root.toggleSidebar()
                    StyledToolTip {
                        text: root.sidebarVisible
                            ? Translation.tr("Hide sidebar")
                            : Translation.tr("Show sidebar")
                    }
                }

                Item { Layout.fillWidth: true }

                // Collapse or expand every section of the page currently open.
                // The state lives in settings.collapsedSections, the same list
                // each section header toggles one by one.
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

            Loader {
                id: pageContentLoader
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 0
                // In narrow mode the sidebar is an overlay, so it must not
                // reserve layout width for the page loader.
                readonly property int rail: root.narrow ? 0 : sidebarShell.width
                function availableWidth() {
                    const rail = root.narrow ? 0 : sidebarShell.width;
                    return Math.max(0, root.width - 24 - rail);
                }
                Layout.preferredWidth: Math.max(0, root.width - 24 - rail)
                Layout.maximumWidth: Math.max(0, root.width - 24 - rail)
                // An explicit width is required here: in this shell the
                // ColumnLayout does not re-apply its attached width limits
                // after the sidebar switches to overlay mode.
                width: availableWidth()
                active: root.selectedPageId !== ""
                source: root.currentPageData?.component ?? ""

                onLoaded: {
                    // Apply the fitted width in the same frame the page loads;
                    // deferring only to callLater leaves one frame at the
                    // default 600px baseWidth, which the pane clips.
                    root.fitLoadedPage();
                    Qt.callLater(root.fitLoadedPage);
                    if (item) GlobalStates.currentPageInstance = item;
                }
                onWidthChanged: Qt.callLater(root.fitLoadedPage)
            }
        }
    }
}
