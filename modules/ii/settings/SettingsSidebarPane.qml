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

    // Shared-search tree: the same hits the launcher uses, grouped for a
    // sidebar outline. Page-only APIs above stay untouched for compatibility.
    property var expandedTreeNodes: []
    property var flatTreeRows: []
    property int activeTreeResultIndex: 0
    readonly property var searchTree: root.searchQuery
        ? SettingsSearchIndex.searchTree(root.searchQuery, 20, true)
        : []

    readonly property int paneWidth: root.compact ? 232 : 264
    readonly property string searchQuery: searchInput.text.trim().toLowerCase()

    onSearchTreeChanged: {
        root.activeTreeResultIndex = 0;
        root.expandedTreeNodes = root.allTreeNodeIds();
        root.refreshTreeRows();
    }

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

    // --- Shared search tree -------------------------------------------------
    // SettingsSearchIndex.searchTree() supplies the nodes; this pane only
    // handles expansion, flattening and activation.

    function allTreeNodeIds(nodes, out) {
        const ids = out ?? [];
        for (const node of (nodes ?? root.searchTree)) {
            if (node.children && node.children.length > 0) {
                ids.push(node.nodeId);
                root.allTreeNodeIds(node.children, ids);
            }
        }
        return ids;
    }

    function isTreeNodeExpanded(nodeId) {
        return root.expandedTreeNodes.indexOf(nodeId) !== -1;
    }

    function toggleTreeNode(nodeId) {
        if (root.isTreeNodeExpanded(nodeId))
            root.expandedTreeNodes = root.expandedTreeNodes.filter(id => id !== nodeId);
        else
            root.expandedTreeNodes = root.expandedTreeNodes.concat([nodeId]);
        root.activeTreeResultIndex = 0;
        root.refreshTreeRows();
    }

    function flattenTree(nodes, out) {
        const rows = out ?? [];
        for (const node of nodes) {
            rows.push(node);
            if (node.children && node.children.length > 0 && root.isTreeNodeExpanded(node.nodeId))
                root.flattenTree(node.children, rows);
        }
        return rows;
    }

    function refreshTreeRows() {
        root.flatTreeRows = root.searchQuery ? root.flattenTree(root.searchTree, []) : [];
    }

    function visibleTreeRowIds() {
        return root.flatTreeRows.map(node => node.nodeId);
    }

    function treeResultOf(node) {
        if (!node) return null;
        if (node.result) return node.result;
        if (node.kind === "page") return { kind: "page", pageId: node.pageId, label: node.label };
        return null;
    }

    function acceptResult(result) {
        if (!result) return false;
        if (result.kind === "page") {
            root.pageSelected(result.pageId);
            return true;
        }
        if (result.kind === "keybind")
            GlobalStates.keybindFilter = "";
        GlobalStates.openSettingsAt(result.pageId,
            result.rawLabel ?? result.label,
            result.rawSection ?? result.section,
            result.rawSubsection ?? result.subsection);
        return true;
    }

    function acceptTreeNode(node) {
        if (!node) return false;
        if (node.children && node.children.length > 0 && !node.result) {
            root.toggleTreeNode(node.nodeId);
            return true;
        }
        return root.acceptResult(root.treeResultOf(node));
    }

    function acceptCurrentTreeResult() {
        const rows = root.flatTreeRows;
        if (rows.length === 0) return false;
        const index = Math.max(0, Math.min(root.activeTreeResultIndex, rows.length - 1));
        return root.acceptTreeNode(rows[index]);
    }

    function acceptFirstTreeResult() {
        if (root.flatTreeRows.length === 0) return false;
        root.activeTreeResultIndex = 0;
        return root.acceptTreeNode(root.flatTreeRows[0]);
    }

    function moveTreeSelection(delta) {
        const rows = root.flatTreeRows;
        if (rows.length === 0) return;
        root.activeTreeResultIndex = (root.activeTreeResultIndex + delta + rows.length) % rows.length;
        root.ensureTreeResultVisible(rows[root.activeTreeResultIndex].nodeId);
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
    // derive the scrollable height from the row data instead of relying on
    // paneColumn.implicitHeight (which stays 0).
    //
    // This must never read delegate heights. Reading item.height from a
    // binding on Flickable.contentHeight creates a feedback loop while the
    // search tree rebuilds: a broad query (for example a single letter) could
    // block the whole settings UI for minutes. The constants below mirror the
    // fixed delegate heights used in the column and intentionally overestimate
    // slightly, which is harmless for scrolling.
    function navContentHeight() {
        let total = 12;
        const rowSpacing = 6;

        if (root.searchQuery && root.flatTreeRows.length > 0) {
            total += root.flatTreeRows.length * 44; // 38px row + spacing
            total += rowSpacing; // gap before the filtered page list
        }

        for (const section of root.navSections) {
            if (root.searchQuery && !root.sectionHasVisibleRows(section.id))
                continue;
            total += 34; // section heading
            for (const page of root.pagesInSection(section.id)) {
                if (root.pageVisible(page.id))
                    total += 48; // 42px page row + spacing
                for (const child of SettingsPages.childrenOf(page.id)) {
                    if (root.pageVisible(child.id))
                        total += 44; // 38px child row + spacing
                }
                const detail = GlobalStates.settingsDetail;
                if (detail) {
                    const parent = detail.kind === "wifi" ? "wifi" : "bluetooth";
                    if (SettingsPages.childrenOf(page.id).some(child => child.id === parent))
                        total += 40; // 36px dynamic detail row + spacing
                }
            }
        }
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
    // this shell, so walk the visible settingsNav* delegates in visual order
    // and add their real heights. navContentHeight() deliberately estimates
    // from row data instead; this measurement is only used for keyboard
    // scroll-into-view.
    function navRowGeometry(pageId) {
        const names = ["settingsNavRow-" + pageId, "settingsNavChild-" + pageId,
            "settingsNavResult-" + pageId];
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

    function ensureTreeResultVisible(nodeId) {
        const row = root.navRowGeometry(nodeId);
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
                onTextChanged: {
                    root.activeResultIndex = 0;
                    root.activeTreeResultIndex = 0;
                }
                onAccepted: {
                    if (root.searchQuery && root.flatTreeRows.length > 0)
                        root.acceptCurrentTreeResult();
                    else
                        root.acceptCurrentResult();
                }
                Keys.onPressed: (event) => {
                    const useTree = root.searchQuery && root.flatTreeRows.length > 0;
                    if (event.key === Qt.Key_Down) {
                        if (useTree) root.moveTreeSelection(1);
                        else root.moveSelection(1);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Up) {
                        if (useTree) root.moveTreeSelection(-1);
                        else root.moveSelection(-1);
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

                // Shared search results, shown as an outline instead of the
                // flat option cards the launcher uses. No inline controls:
                // the row only navigates to the option it names.
                Repeater {
                    model: root.flatTreeRows
                    visible: root.searchQuery !== ""

                    delegate: RippleButton {
                        id: treeRow
                        objectName: "settingsNavResult-" + modelData.nodeId
                        width: paneColumn.width
                        height: 38
                        buttonRadius: Appearance.rounding.small
                        readonly property bool keyboardSelected: root.searchQuery
                            && root.flatTreeRows[root.activeTreeResultIndex]?.nodeId === modelData.nodeId

                        colBackground: keyboardSelected
                            ? Appearance.colors.colSecondaryContainer
                            : ColorUtils.transparentize(Appearance.colors.colLayer2, 0.7)
                        colBackgroundHover: keyboardSelected
                            ? treeRow.colBackground
                            : Appearance.colors.colTertiaryContainer
                        onClicked: root.acceptTreeNode(modelData)

                        contentItem: RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8 + modelData.depth * 16
                            anchors.rightMargin: 8
                            spacing: 8

                            MaterialSymbol {
                                iconSize: 18
                                text: (modelData.children && modelData.children.length > 0)
                                    ? (root.isTreeNodeExpanded(modelData.nodeId) ? "expand_more" : "chevron_right")
                                    : (modelData.result?.icon ?? (modelData.kind === "page" ? "settings" : "tune"))
                                color: treeRow.keyboardSelected
                                    ? Appearance.colors.colOnSecondaryContainer
                                    : Appearance.colors.colOnSurfaceVariant
                            }

                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: modelData.label
                                elide: Text.ElideRight
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: treeRow.keyboardSelected
                                    ? Appearance.colors.colOnSecondaryContainer
                                    : Appearance.colors.colOnSurface
                            }
                        }
                    }
                }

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
                                    delegate: Column {
                                        id: childGroup
                                        width: paneColumn.width - 24
                                        x: 24
                                        spacing: 4
                                        readonly property var childPage: modelData

                                        RippleButton {
                                            id: childRow
                                            objectName: "settingsNavChild-" + childGroup.childPage.id
                                            width: parent.width
                                            height: 38
                                            visible: root.pageVisible(childGroup.childPage.id)
                                            buttonRadius: Appearance.rounding.small
                                            colBackground: root.searchQuery && childGroup.childPage.id === root.highlightedPageId
                                                ? Appearance.colors.colSecondaryContainer
                                                : (root.selectedPageId === childGroup.childPage.id
                                                    ? Appearance.colors.colSecondaryContainer
                                                    : ColorUtils.transparentize(Appearance.colors.colLayer2, 0.7))
                                            colBackgroundHover: (root.selectedPageId === childGroup.childPage.id
                                                || (root.searchQuery && childGroup.childPage.id === root.highlightedPageId))
                                                ? childRow.colBackground
                                                : Appearance.colors.colTertiaryContainer
                                            onClicked: root.pageSelected(childGroup.childPage.id)
                                            contentItem: RowLayout {
                                                anchors.fill: parent
                                                anchors.margins: 8
                                                spacing: 8
                                                MaterialSymbol {
                                                    iconSize: 18
                                                    text: childGroup.childPage.icon ?? "settings"
                                                    color: Appearance.colors.colOnSurfaceVariant
                                                }
                                                StyledText {
                                                    Layout.fillWidth: true
                                                    text: childGroup.childPage.name
                                                    color: Appearance.colors.colOnSurface
                                                    font.pixelSize: Appearance.font.pixelSize.small
                                                    elide: Text.ElideRight
                                                }
                                            }
                                        }

                                        // Dynamic 4th level: the selected
                                        // network/device, nested directly
                                        // under its Wi-Fi/Bluetooth pane.
                                        Repeater {
                                            model: {
                                                const detail = GlobalStates.settingsDetail;
                                                if (!detail) return [];
                                                const parent = detail.kind === "wifi" ? "wifi" : "bluetooth";
                                                return childGroup.childPage.id === parent ? [detail] : [];
                                            }
                                            delegate: RippleButton {
                                                id: detailRow
                                                objectName: "settingsNavDetail-" + modelData.kind
                                                width: childGroup.width - 24
                                                x: 24
                                                height: 36
                                                visible: root.pageVisible(childGroup.childPage.id)
                                                buttonRadius: Appearance.rounding.small
                                                colBackground: root.selectedPageId === "network-detail"
                                                    ? Appearance.colors.colTertiaryContainer
                                                    : ColorUtils.transparentize(Appearance.colors.colLayer2, 0.7)
                                                colBackgroundHover: Appearance.colors.colTertiaryContainer
                                                onClicked: root.pageSelected("network-detail")
                                                contentItem: RowLayout {
                                                    anchors.fill: parent
                                                    anchors.margins: 8
                                                    spacing: 8
                                                    MaterialSymbol {
                                                        iconSize: 17
                                                        text: modelData.icon ?? "settings"
                                                        color: Appearance.colors.colOnSurfaceVariant
                                                    }
                                                    StyledText {
                                                        Layout.fillWidth: true
                                                        text: modelData.title ?? ""
                                                        color: Appearance.colors.colOnSurface
                                                        font.pixelSize: Appearance.font.pixelSize.small
                                                        elide: Text.ElideRight
                                                    }
                                                    MaterialSymbol {
                                                        iconSize: 16
                                                        text: "tune"
                                                        color: Appearance.colors.colOnSurfaceVariant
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
    }
}
