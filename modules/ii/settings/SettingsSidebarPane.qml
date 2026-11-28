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

    readonly property var groupLabels: ({
        profile: QT_TR_NOOP("Account"),
        connectivity: QT_TR_NOOP("Connectivity"),
        network: QT_TR_NOOP("Network"),
        sound: QT_TR_NOOP("Sound"),
        notifications: QT_TR_NOOP("Notifications"),
        appearance: QT_TR_NOOP("Appearance"),
        desktop: QT_TR_NOOP("Desktop & Dock"),
        displays: QT_TR_NOOP("Displays"),
        "menu-bar": QT_TR_NOOP("Menu Bar"),
        "control-center": QT_TR_NOOP("Control Center"),
        spotlight: QT_TR_NOOP("Spotlight"),
        keyboard: QT_TR_NOOP("Keyboard"),
        general: QT_TR_NOOP("General"),
        system: QT_TR_NOOP("System"),
        advanced: QT_TR_NOOP("Advanced"),
        "config-backups": QT_TR_NOOP("Config & Backups"),
        about: QT_TR_NOOP("About")
    })

    readonly property var navSections: [
        { id: "account", title: QT_TR_NOOP("Account"), groups: ["profile"] },
        { id: "connectivity", title: QT_TR_NOOP("Connectivity"), groups: ["connectivity", "network", "sound", "notifications"] },
        { id: "appearance", title: QT_TR_NOOP("Appearance"), groups: ["appearance", "displays", "menu-bar", "control-center"] },
        { id: "desktop", title: QT_TR_NOOP("Desktop & Dock"), groups: ["desktop"] },
        { id: "system", title: QT_TR_NOOP("System"), groups: ["advanced", "general", "system", "keyboard", "spotlight"] },
        { id: "about", title: QT_TR_NOOP("About"), groups: ["about"] }
    ]
    property var expandedSections: []

    signal pageSelected(string pageId)

    readonly property var searchField: searchInput
    readonly property var searchRow: searchRowLayout

    // The macOS-style nav is a flat list of panes: topic headers are kept in
    // the structure but hidden so only nav items are shown.
    property bool showGroupHeaders: false
    property var groupHeaderItems: []

    color: Appearance.colors.colLayer1Base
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

    function moveSelection(delta) {
        const ids = root.visiblePageIds();
        if (ids.length === 0) return;
        root.activeResultIndex = (root.activeResultIndex + delta + ids.length) % ids.length;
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
            contentHeight: paneColumn.implicitHeight
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: paneColumn
                width: paneFlickable.width
                spacing: 6

                Repeater {
                    model: SettingsPages.groups
                    delegate: Column {
                        width: paneColumn.width
                        spacing: 4
                        visible: root.searchQuery || root.isSectionExpanded(root.sectionForGroup(groupId))

                        readonly property string groupId: modelData

                        StyledText {
                            width: parent.width
                            visible: root.isFirstGroupInSection(groupId)
                                && (!root.searchQuery || root.sectionHasVisibleRows(root.sectionForGroup(groupId)))
                            text: Translation.tr(root.sectionTitle(root.sectionForGroup(groupId)))
                            color: Appearance.colors.colOnSurfaceVariant
                            font.pixelSize: Appearance.font.pixelSize.small
                            topPadding: 6

                            Component.onCompleted: {
                                if (root.isFirstGroupInSection(groupId)) root.groupHeaderItems.push(this);
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: root.toggleSection(root.sectionForGroup(groupId))
                            }
                        }

                        Repeater {
                            id: pageRepeater
                            model: SettingsPages.pagesInGroup(modelData).filter(page => !page.parentId)

                            Column {
                                width: paneColumn.width
                                spacing: 4

                                readonly property var pageData: modelData
                                readonly property bool hasChildren: SettingsPages.childrenOf(modelData.id).length > 0

                                RippleButton {
                                    id: pageRow
                                    width: parent.width
                                    height: 42
                                    buttonRadius: Appearance.rounding.small
                                    visible: root.pageVisible(pageData.id)
                                    colBackground: root.selectedPageId === pageData.id
                                        ? Appearance.colors.colPrimaryContainer
                                        : ColorUtils.transparentize(Appearance.colors.colLayer2, 0.7)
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
                                        width: paneColumn.width - 24
                                        x: 24
                                        height: 38
                                        visible: root.pageVisible(modelData.id)
                                        buttonRadius: Appearance.rounding.small
                                        colBackground: root.selectedPageId === modelData.id
                                            ? Appearance.colors.colSecondaryContainer
                                            : ColorUtils.transparentize(Appearance.colors.colLayer2, 0.7)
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
