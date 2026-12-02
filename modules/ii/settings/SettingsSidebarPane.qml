import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * The left column of the macOS-style Settings shell: a search field, the
 * profile card and a flat list of named panes grouped by topic. A pane with
 * children gets a chevron that expands the child rows underneath it.
 */
Rectangle {
    id: root

    property string selectedPageId: ""
    property bool compact: false
    property var expandedGroups: []
    property int activeResultIndex: 0
    readonly property string highlightedPageId: root.searchQuery
        ? (root.visiblePageIds()[root.activeResultIndex] ?? "")
        : ""

    readonly property int paneWidth: root.compact ? 232 : 264
    readonly property string searchQuery: searchInput.text.trim().toLowerCase()

    readonly property var navSections: [
        { id: "account", title: QT_TR_NOOP("Account"), groups: ["profile", "config-backups"] },
        { id: "connectivity", title: QT_TR_NOOP("Connectivity"), groups: ["connectivity", "network"] },
        { id: "appearance", title: QT_TR_NOOP("Display & Appearance"), groups: ["appearance", "displays"] },
        { id: "shell-dock", title: QT_TR_NOOP("Shell & Dock"), groups: ["shell-dock", "spotlight"] },
        { id: "desktop", title: QT_TR_NOOP("Wallpaper"), groups: ["desktop"] },
        { id: "system", title: QT_TR_NOOP("System"), groups: ["advanced", "general", "system", "keyboard"] },
        { id: "about", title: QT_TR_NOOP("About"), groups: ["about"] }
    ]
    property var expandedSections: []

    signal pageSelected(string pageId)

    readonly property var searchField: searchInput
    readonly property var searchRow: searchRowLayout
    readonly property var paneFlickableItem: paneFlickable

    // The macOS-style nav is a flat list of panes: topic headers are kept in
    // the structure but hidden so only nav items are shown.
    property var groupHeaderItems: []

    color: Appearance.colors.colSurfacePane
    radius: Appearance.rounding.normal
    clip: true

    function sectionForGroup(group) {
        for (const section of root.navSections) {
            if (section.groups.indexOf(group) !== -1) return section.id;
        }
        return "";
    }

    function sectionTitle(sectionId) {
        const section = root.navSections.find(s => s.id === sectionId);
        return section ? section.title : sectionId;
    }

    function isFirstGroupInSection(group) {
        const section = root.navSections.find(s => s.groups.indexOf(group) !== -1);
        return section ? section.groups[0] === group : false;
    }

    function isSectionExpanded(sectionId) {
        return root.expandedSections.indexOf(sectionId) !== -1;
    }

    function expandSection(sectionId) {
        if (!sectionId || root.isSectionExpanded(sectionId)) return;
        root.expandedSections = root.expandedSections.concat([sectionId]);
    }

    function collapseSection(sectionId) {
        root.expandedSections = root.expandedSections.filter(id => id !== sectionId);
    }

    function toggleSection(sectionId) {
        if (root.isSectionExpanded(sectionId)) root.collapseSection(sectionId);
        else root.expandSection(sectionId);
    }

    // All top-level page rows of a section, in sidebar order. Rendering these
    // inside the section (rather than in a second flat Repeater) keeps each
    // heading directly above its own pages.
    function pagesInSection(sectionId) {
        const section = root.navSections.find(s => s.id === sectionId);
        if (!section) return [];
        const pages = [];
        for (const group of section.groups) {
            for (const page of SettingsPages.pagesInGroup(group)) {
                if (!page.parentId) pages.push(page);
            }
        }
        return pages;
    }

    function sectionHasVisibleRows(sectionId) {
        const section = root.navSections.find(s => s.id === sectionId);
        if (!section) return false;
        if (!root.searchQuery) return true;
        const visible = root.visiblePageIds();
        return section.groups.some(group => SettingsPages.pagesInGroup(group).some(page =>
            visible.indexOf(page.id) !== -1 || SettingsPages.childrenOf(page.id).some(child => visible.indexOf(child.id) !== -1)));
    }


    Component.onCompleted: {
        root.expandedSections = root.navSections.map(section => section.id);
        const parentIds = [];
        for (const group of SettingsPages.groups) {
            for (const page of SettingsPages.pagesInGroup(group)) {
                if (!page.parentId && SettingsPages.childrenOf(page.id).length > 0) parentIds.push(page.id);
            }
        }
        root.expandedGroups = parentIds;
    }

    function hasGroup(group) {
        return SettingsPages.groups.indexOf(group) !== -1;
    }

    function hasPage(pageId) {
        return SettingsPages.byId(pageId) !== null;
    }

    function isExpanded(parentId) {
        return root.expandedGroups.indexOf(parentId) !== -1;
    }

    function matchesQuery(page, query) {
        if (!page || !query) return false;
        const text = String(page.name ?? "") + " " + String(page.id ?? "") + " " + String(page.group ?? "")
            + " " + String(page.category ?? "") + " " + String(page.summary ?? "") + " " + String(page.keywords ?? "");
        return text.toLowerCase().includes(query);
    }

    // Ordered list of navigation rows currently visible in the sidebar.
    // With a query this is a flat result list: matching panes and matching
    // grouped children, in their normal sidebar order.
    function visiblePageIds() {
        const ids = [];
        const query = root.searchQuery;
        for (const group of SettingsPages.groups) {
            const pages = SettingsPages.pagesInGroup(group).filter(page => !page.parentId);
            for (const page of pages) {
                const selfMatches = !query || root.matchesQuery(page, query);
                const children = SettingsPages.childrenOf(page.id);
                if (query) {
                    const matchingChildren = children.filter(child => root.matchesQuery(child, query));
                    if (selfMatches) ids.push(page.id);
                    for (const child of matchingChildren) ids.push(child.id);
                } else {
                    if (selfMatches) ids.push(page.id);
                    if (root.isExpanded(page.id)) {
                        for (const child of children) ids.push(child.id);
                    }
                }
            }
        }
        return ids;
    }

    function pageVisible(pageId) {
        const page = SettingsPages.byId(pageId);
        if (!page) return false;
        if (!root.searchQuery) {
            const parentPage = page.parentId ? SettingsPages.byId(page.parentId) : null;
            const sectionId = root.sectionForGroup(page.group)
                || (parentPage ? root.sectionForGroup(parentPage.group) : "");
            if (sectionId && !root.isSectionExpanded(sectionId)) return false;
        }
        if (root.searchQuery) return root.visiblePageIds().indexOf(pageId) !== -1;
        if (page.parentId) return root.isExpanded(page.parentId);
        return root.hasGroup(page.group);
    }

    // Positioner Columns in this shell do not report an implicitHeight, so
    // derive the scrollable height from the visible nav rows/headers instead
    // of relying on paneColumn.implicitHeight (which stays 0).
    function navContentHeight() {
        let total = 12;
        const walk = item => {
            if (!item || !item.visible) return;
            const kids = item.children ?? [];
            for (let i = 0; i < kids.length; i++) walk(kids[i]);
            if (item.objectName && item.objectName.indexOf("settingsNav") === 0)
                total += item.height + 6;
        };
        walk(paneColumn);
        return total;
    }

    function selectFirstSearchResult() {
        const ids = root.visiblePageIds();
        if (ids.length === 0) return false;
        root.activeResultIndex = 0;
        root.pageSelected(ids[0]);
        return true;
    }

    function acceptCurrentResult() {
        const ids = root.visiblePageIds();
        if (ids.length === 0) return false;
        const index = Math.max(0, Math.min(root.activeResultIndex, ids.length - 1));
        root.pageSelected(ids[index]);
        return true;
    }

    // The nav is a Flickable over Repeaters rather than a ListView (no
    // positionViewAtIndex) and the positioner Columns report zero geometry in
    // this shell, so measure the delegates exactly the way navContentHeight()
    // does: walk the visible settingsNav* items in visual order and add their
    // height plus the 6px column spacing. This includes 42px parent rows,
    // 38px children and the section headers, which a flat rowStride misses.
    function navRowGeometry(pageId) {
        const names = ["settingsNavRow-" + pageId, "settingsNavChild-" + pageId];
        let y = 12;
        let found = null;
        const walk = item => {
            if (found || !item || !item.visible) return;
            const kids = item.children ?? [];
            for (let i = 0; i < kids.length; i++) walk(kids[i]);
            if (found) return;
            const name = item.objectName ?? "";
            if (name.indexOf("settingsNav") !== 0) return;
            if (names.indexOf(name) !== -1) {
                found = { y: y, height: item.height };
                return;
            }
            y += item.height + 6;
        };
        walk(paneColumn);
        return found;
    }

    // Keyboard search navigation must keep the highlighted delegate fully on
    // screen. Use the measured content-space y (independent of contentY) so
    // arrow-key highlighting can never be clipped by a guessed stride.
    function ensureResultVisible(pageId) {
        const row = root.navRowGeometry(pageId);
        if (!row) return;
        const top = row.y;
        const bottom = top + row.height;
        const maxY = Math.max(0, paneFlickable.contentHeight - paneFlickable.height);
        if (top < paneFlickable.contentY) {
            paneFlickable.contentY = Math.max(0, top - 6);
        } else if (bottom > paneFlickable.contentY + paneFlickable.height) {
            paneFlickable.contentY = Math.min(maxY, bottom - paneFlickable.height + 6);
        }
    }

    function moveSelection(delta) {
        const ids = root.visiblePageIds();
        if (ids.length === 0) return;
        root.activeResultIndex = (root.activeResultIndex + delta + ids.length) % ids.length;
        root.ensureResultVisible(ids[root.activeResultIndex]);
    }

    function expandGroup(parentId) {
        if (root.isExpanded(parentId)) return;
        const next = root.expandedGroups.slice();
        next.push(parentId);
        root.expandedGroups = next;
    }

    function collapseGroup(parentId) {
        const next = root.expandedGroups.filter(id => id !== parentId);
        root.expandedGroups = next;
    }

    function toggleGroup(parentId) {
        if (root.isExpanded(parentId)) root.collapseGroup(parentId);
        else root.expandGroup(parentId);
    }

    function focusSearch() {
        searchInput.forceActiveFocus();
    }

    ColumnLayout {
        anchors {
            fill: parent
            margins: 12
        }
        spacing: 10

        RowLayout {
            id: searchRowLayout
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.preferredHeight: 36
            Layout.maximumHeight: 36
            spacing: 8

            MaterialSymbol {
                text: "search"
                iconSize: Appearance.font.pixelSize.large
                color: Appearance.colors.colOnSurfaceVariant
            }

            ToolbarTextField {
                id: searchInput
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.maximumHeight: 36
                implicitHeight: 36
                placeholderText: Translation.tr("Search settings…")
                onTextChanged: root.activeResultIndex = 0
                onAccepted: root.acceptCurrentResult()
                Keys.onPressed: (event) => {
                    if (event.key === Qt.Key_Down) {
                        root.moveSelection(1);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Up) {
                        root.moveSelection(-1);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Escape && text !== "") {
                        text = "";
                        event.accepted = true;
                    }
                }
            }
        }

        Flickable {
            id: paneFlickable
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: root.navContentHeight()
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: paneColumn
                width: paneFlickable.width
                spacing: 6

                // Section headings are rendered outside the group delegates on
                // purpose. A heading that lives inside a group Column disappears
                // together with that Column when the section is collapsed, so
                // there is no longer anything left to click to expand it again.
                Repeater {
                    model: root.navSections
                    delegate: Column {
                        width: paneColumn.width
                        spacing: 4
                        visible: !root.searchQuery || root.sectionHasVisibleRows(modelData.id)

                        readonly property string sectionId: modelData.id

                        Item {
                            width: paneColumn.width
                            height: headerRow.implicitHeight

                            RowLayout {
                                id: headerRow
                                anchors.fill: parent
                                spacing: 6

                                StyledText {
                                    objectName: "settingsNavHeader-" + sectionId
                                    Layout.fillWidth: true
                                    text: Translation.tr(root.sectionTitle(sectionId))
                                    color: Appearance.colors.colOnSurfaceVariant
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    topPadding: 6

                                    Component.onCompleted: root.groupHeaderItems.push(this)
                                }

                                MaterialSymbol {
                                    iconSize: 16
                                    text: root.isSectionExpanded(sectionId) ? "expand_less" : "expand_more"
                                    color: Appearance.colors.colOnSurfaceVariant
                                }

                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: root.toggleSection(sectionId)
                            }
                        }

                        Repeater {
                            id: pageRepeater
                            model: root.pagesInSection(sectionId)

                            Column {
                                width: paneColumn.width
                                spacing: 4

                                readonly property var pageData: modelData
                                readonly property bool hasChildren: SettingsPages.childrenOf(modelData.id).length > 0

                                RippleButton {
                                    id: pageRow
                                    objectName: "settingsNavRow-" + pageData.id
                                    width: parent.width
                                    height: 42
                                    buttonRadius: Appearance.rounding.small
                                    visible: root.pageVisible(pageData.id)
                                    colBackground: root.searchQuery && pageData.id === root.highlightedPageId
                                        ? Appearance.colors.colSecondaryContainer
                                        : (root.selectedPageId === pageData.id
                                            ? Appearance.colors.colPrimaryContainer
                                            : ColorUtils.transparentize(Appearance.colors.colLayer2, 0.7))
                                    colBackgroundHover: (root.selectedPageId === pageData.id
                                        || (root.searchQuery && pageData.id === root.highlightedPageId))
                                        ? pageRow.colBackground
                                        : Appearance.colors.colTertiaryContainer
                                    onClicked: {
                                        if (hasChildren) root.toggleGroup(pageData.id);
                                        root.pageSelected(pageData.id);
                                    }
                                    contentItem: RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 8

                                        MaterialSymbol {
                                            iconSize: 20
                                            text: pageData.icon ?? "settings"
                                            rotation: pageData.iconRotation ?? 0
                                            color: Appearance.colors.colOnSurface
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: pageData.name
                                            color: Appearance.colors.colOnSurface
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            elide: Text.ElideRight
                                        }

                                        MaterialSymbol {
                                            visible: hasChildren
                                            iconSize: 18
                                            text: root.isExpanded(pageData.id) ? "expand_more" : "chevron_right"
                                            color: Appearance.colors.colOnSurfaceVariant
                                        }
                                    }
                                }

                                Repeater {
                                    model: SettingsPages.childrenOf(pageData.id)
                                    delegate: RippleButton {
                                        id: childRow
                                        objectName: "settingsNavChild-" + modelData.id
                                        width: paneColumn.width - 24
                                        x: 24
                                        height: 38
                                        visible: root.pageVisible(modelData.id)
                                        buttonRadius: Appearance.rounding.small
                                        colBackground: root.searchQuery && modelData.id === root.highlightedPageId
                                            ? Appearance.colors.colSecondaryContainer
                                            : (root.selectedPageId === modelData.id
                                                ? Appearance.colors.colSecondaryContainer
                                                : ColorUtils.transparentize(Appearance.colors.colLayer2, 0.7))
                                        colBackgroundHover: (root.selectedPageId === modelData.id
                                            || (root.searchQuery && modelData.id === root.highlightedPageId))
                                            ? childRow.colBackground
                                            : Appearance.colors.colTertiaryContainer
                                        onClicked: root.pageSelected(modelData.id)
                                        contentItem: RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 8
                                            spacing: 8
                                            MaterialSymbol {
                                                iconSize: 18
                                                text: modelData.icon ?? "settings"
                                                color: Appearance.colors.colOnSurfaceVariant
                                            }
                                            StyledText {
                                                Layout.fillWidth: true
                                                text: modelData.name
                                                color: Appearance.colors.colOnSurface
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
