pragma ComponentBehavior: Bound

import Qt.labs.synchronizer
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Layouts
import Quickshell

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

Item { // Wrapper
    id: root

    readonly property string xdgConfigHome: Directories.config
    readonly property int typingDebounceInterval: 200
    readonly property int typingResultLimit: 15 // Should be enough to cover the whole view

    property string searchingText: LauncherSearch.query
    property bool showResults: searchingText != ""
    property string activeZone: "field"
    implicitWidth: searchWidgetContent.implicitWidth + Appearance.sizes.elevationMargin * 2
    implicitHeight: searchWidgetContent.implicitHeight + searchBar.verticalPadding * 2 + Appearance.sizes.elevationMargin * 2

    property Item previewItem: null
    property alias clipboardPopover: clipboardPopover
    property real previewAnchorY: 0
    property real previewMinY: 8
    property real previewMaxBottom: 100000
    readonly property bool previewOnRight: {
        const winWidth = root.Window.width
        const rightEdge = searchWidgetContent.x + searchWidgetContent.width
        const sceneRight = root.mapToItem(null, rightEdge, 0).x
        return sceneRight + clipboardPopover.arrowSize + clipboardPopover.maxContentWidth + 60 < winWidth
    }

    function updatePreviewAnchor() {
        if (!root.previewItem) return
        root.previewAnchorY = root.previewItem.mapToItem(root, 0, root.previewItem.height / 2).y
        const rootTop = root.mapToItem(null, 0, 0).y
        root.previewMinY = 10 - rootTop
        root.previewMaxBottom = root.Window.height - 10 - rootTop
    }

    Timer {
        id: previewDelay
        interval: 120
        onTriggered: {
            root.updatePreviewAnchor()
            clipboardPopover.entry = root.previewItem?.entry ?? null
        }
    }

    function setPreviewItem(item, selected) {
        const wantsPreview = selected && Config.options.search.clipboardPreviewPopup && (item.entry?.clipboard ?? false)
        if (wantsPreview) {
            root.previewItem = item
            previewDelay.interval = clipboardPopover.active ? 60 : 220
            previewDelay.restart()
        } else if (root.previewItem === item) {
            previewDelay.stop()
            previewCloseDelay.restart()
        }
        if (wantsPreview) previewCloseDelay.stop()
    }

    function resetPreview() {
        previewDelay.stop()
        previewCloseDelay.stop()
        root.previewItem = null
        clipboardPopover.reset()
    }

    Connections {
        target: GlobalStates
        function onOverviewOpenChanged() {
            if (GlobalStates.overviewOpen) {
                LauncherSearch.setTabbedSearchActive(true)
                root.activeZone = "field"
            } else {
                LauncherSearch.setTabbedSearchActive(false)
                root.resetPreview()
                LauncherSearch.resetCategory()
            }
        }
    }

    Timer {
        id: previewCloseDelay
        interval: 220
        onTriggered: {
            if (clipboardPopover.hovered) return
            root.previewItem = null
            clipboardPopover.entry = null
        }
    }

    Connections {
        target: clipboardPopover
        function onHoveredChanged() {
            if (!clipboardPopover.hovered && root.previewItem) previewCloseDelay.restart()
        }
    }

    function focusFirstItem() {
        root.focusResults();
    }

    Connections {
        target: searchBar.searchInput
        function onActiveFocusChanged() {
            if (searchBar.searchInput.activeFocus) root.activeZone = "field"
        }
    }

    Connections {
        target: categoryTabs
        function onActiveFocusChanged() {
            if (categoryTabs.activeFocus) root.activeZone = "tabs"
        }
    }

    Connections {
        target: appResults
        function onActiveFocusChanged() {
            if (appResults.activeFocus) root.activeZone = "results"
        }
    }

    // Down from the input advances from the already-selected first row, so one
    // keypress moves to the next option instead of re-selecting the first one.
    function focusNextItem() {
        if (appResults.currentIndex < 0)
            appResults.currentIndex = 0;
        else
            appResults.incrementCurrentIndex();
        appResults.forceActiveFocus();
    }

    function focusSearchInput() {
        root.focusField();
    }

    function focusField() {
        activeZone = "field";
        searchBar.forceFocus();
    }

    function focusTabs() {
        activeZone = "tabs";
        categoryTabs.forceFocus();
    }

    function focusResults() {
        activeZone = "results";
        if (appResults.currentIndex < 0)
            appResults.currentIndex = 0;
        appResults.forceActiveFocus();
    }

    function disableExpandAnimation() {
        searchBar.animateWidth = false;
    }

    function cancelSearch() {
        searchBar.searchInput.text = ""; 
        LauncherSearch.query = "";
        searchBar.animateWidth = true;
    }

    function setSearchingText(text) {
        searchBar.searchInput.text = text;
        LauncherSearch.query = text;
    }

    // Tab fills the input with the option highlighted in the results list,
    // like fish/kitty. Arrows move the highlight; Tab never cycles by itself.
    function acceptHighlightedResult() {
        const item = appResults.currentItem;
        if (!root.showResults || !item || !item.itemName)
            return false;
        const nextText = LauncherSearch.acceptResultOption(item.itemName, item.itemIsDir);
        searchBar.searchInput.text = nextText;
        searchBar.searchInput.cursorPosition = nextText.length;
        root.focusSearchInput();
        return true;
    }

    // Enter activates the highlighted row rather than always the first one.
    // The accepted() signal belongs to the TextField, not to the RowLayout
    // wrapper -- connecting to the wrapper emitted the QML warning and the
    // handler never ran.
    Connections {
        target: searchBar.searchInput
        function onAccepted() {
            if (root.showResults && appResults.currentItem && appResults.currentItem.clicked)
                appResults.currentItem.clicked();
        }
    }

    function handleTab(shift, control) {
        if (control) {
            // Old Tab completion now lives on Ctrl+Tab.
            root.acceptHighlightedResult();
        } else if (shift) {
            if (root.activeZone === "field") root.focusResults();
            else if (root.activeZone === "tabs") root.focusField();
            else root.focusTabs();
        } else {
            if (root.activeZone === "field") root.focusTabs();
            else if (root.activeZone === "tabs") root.focusResults();
            else root.focusField();
        }
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
            root.handleTab(event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier),
                           event.modifiers & Qt.ControlModifier);
            event.accepted = true;
            return;
        }

        if (event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
            if (root.activeZone === "tabs") {
                categoryTabs.moveSelection(event.key === Qt.Key_Left ? -1 : 1);
                event.accepted = true;
            }
            return;
        }

        if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
            if (root.activeZone === "results" && appResults.count > 0) {
                if (event.key === Qt.Key_Down) {
                    root.focusNextItem();
                } else if (appResults.currentIndex > 0) {
                    appResults.decrementCurrentIndex();
                }
                appResults.forceActiveFocus();
                event.accepted = true;
            }
            return;
        }

        // Prevent Esc and Backspace from registering
        if (event.key === Qt.Key_Escape)
            return;

        // Handle Backspace: focus and delete character if not focused
        if (event.key === Qt.Key_Backspace) {
            if (!searchBar.searchInput.activeFocus) {
                root.focusSearchInput();
                if (event.modifiers & Qt.ControlModifier) {
                    // Delete word before cursor
                    let text = searchBar.searchInput.text;
                    let pos = searchBar.searchInput.cursorPosition;
                    if (pos > 0) {
                        // Find the start of the previous word
                        let left = text.slice(0, pos);
                        let match = left.match(/(\s*\S+)\s*$/);
                        let deleteLen = match ? match[0].length : 1;
                        searchBar.searchInput.text = text.slice(0, pos - deleteLen) + text.slice(pos);
                        searchBar.searchInput.cursorPosition = pos - deleteLen;
                    }
                } else {
                    // Delete character before cursor if any
                    if (searchBar.searchInput.cursorPosition > 0) {
                        searchBar.searchInput.text = searchBar.searchInput.text.slice(0, searchBar.searchInput.cursorPosition - 1) + searchBar.searchInput.text.slice(searchBar.searchInput.cursorPosition);
                        searchBar.searchInput.cursorPosition -= 1;
                    }
                }
                // Always move cursor to end after programmatic edit
                searchBar.searchInput.cursorPosition = searchBar.searchInput.text.length;
                event.accepted = true;
            }
            // If already focused, let TextField handle it
            return;
        }

        // Only handle visible printable characters (ignore control chars, arrows, etc.)
        if (event.text && event.text.length === 1 && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Return && event.key !== Qt.Key_Delete && event.text.charCodeAt(0) >= 0x20) // ignore control chars like Backspace, Tab, etc.
        {
            if (!searchBar.searchInput.activeFocus) {
                root.focusSearchInput();
                // Insert the character at the cursor position
                searchBar.searchInput.text = searchBar.searchInput.text.slice(0, searchBar.searchInput.cursorPosition) + event.text + searchBar.searchInput.text.slice(searchBar.searchInput.cursorPosition);
                searchBar.searchInput.cursorPosition += 1;
                event.accepted = true;
            }
        }
    }

    StyledRectangularShadow {
        target: searchWidgetContent
    }

    ClipboardPopover {
        id: clipboardPopover
        z: 50
        pointLeft: root.previewOnRight
        anchorX: root.previewOnRight ? searchWidgetContent.x + searchWidgetContent.width + 2 : searchWidgetContent.x - 2
        anchorY: root.previewAnchorY
        minY: root.previewMinY
        maxBottom: root.previewMaxBottom
    }
    Rectangle { // Background
        id: searchWidgetContent
        WindowGlass {
            anchors.fill: parent
            glassEnabled: (parent?.color.a ?? 0) > 0
            cardRadius: parent?.radius ?? 0
            tint: parent?.color ?? 'transparent'
        }
        anchors {
            top: parent.top
            horizontalCenter: parent.horizontalCenter
            topMargin: Appearance.sizes.elevationMargin
        }
        clip: true
        implicitWidth: columnLayout.implicitWidth
        implicitHeight: columnLayout.implicitHeight
        radius: searchBar.height / 2 + searchBar.verticalPadding
        color: Appearance.colors.colUiSurfaceContainer

        Behavior on implicitHeight {
            id: searchHeightBehavior
            enabled: GlobalStates.overviewOpen && root.showResults
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }

        ColumnLayout {
            id: columnLayout
            anchors {
                top: parent.top
                horizontalCenter: parent.horizontalCenter
            }
            spacing: 0

            // clip: true
            layer.enabled: true
            layer.effect: OpacityMask {
                maskSource: Rectangle {
                    width: searchWidgetContent.width
                    height: searchWidgetContent.width
                    radius: searchWidgetContent.radius
                }
            }

            Item {
                id: searchBarWrapper
                Layout.fillWidth: true
                implicitWidth: Math.max(searchBar.implicitWidth, categoryTabs.implicitWidth)
                Layout.leftMargin: 10
                Layout.rightMargin: 4
                implicitHeight: searchBar.implicitHeight + 8

                SearchBar {
                    id: searchBar
                    property real verticalPadding: 4
                    anchors.fill: parent
                    onTabKey: (shift, control) => root.handleTab(shift, control)
                    Synchronizer on searchingText {
                        property alias source: root.searchingText
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    visible: root.activeZone === "field"
                    color: "transparent"
                    border.color: ColorUtils.transparentize(Appearance.colors.colTertiary, 0.45)
                    border.width: 1
                    radius: searchBarWrapper.height / 2
                }
            }

            Item {
                id: categoryTabsWrapper
                Layout.fillWidth: true
                implicitWidth: categoryTabs.implicitWidth
                Layout.topMargin: 4
                Layout.bottomMargin: 6
                visible: GlobalStates.overviewOpen
                implicitHeight: categoryTabs.implicitHeight

                CategoryTabs {
                    id: categoryTabs
                    anchors.fill: parent
                    onActivated: root.focusSearchInput()
                }

                Rectangle {
                    anchors.fill: parent
                    visible: root.activeZone === "tabs"
                    color: "transparent"
                    border.color: ColorUtils.transparentize(Appearance.colors.colTertiary, 0.45)
                    border.width: 1
                    radius: Appearance.rounding.normal
                }
            }

            Rectangle {
                // Separator
                visible: root.showResults
                Layout.fillWidth: true
                height: 1
                color: Appearance.colors.colOutlineVariant
            }

            Item {
                id: resultsWrapper
                Layout.fillWidth: true
                implicitWidth: appResults.implicitWidth
                visible: root.showResults
                implicitHeight: Math.min(600, appResults.contentHeight + appResults.topMargin + appResults.bottomMargin)

                ListView { // App results
                id: appResults
                anchors.fill: parent
                clip: true
                topMargin: 10
                bottomMargin: 10
                spacing: 2
                activeFocusOnTab: false
                highlightMoveDuration: 100

                onFocusChanged: {
                    if (focus && appResults.currentIndex < 0)
                        appResults.currentIndex = 0;
                }
                onContentYChanged: root.updatePreviewAnchor()

                TouchpadScrollArea { flickable: appResults }

                Connections {
                    target: root
                    function onSearchingTextChanged() {
                        if (appResults.count > 0)
                            appResults.currentIndex = 0;
                    }
                }

                // A model replacement can leave currentIndex stale (or -1), so
                // reselect the first row after every update to keep keyboard
                // navigation anchored at the top of the fresh result list.
                function resetSelection() {
                    appResults.currentIndex = 0;
                }

                Timer {
                    id: debounceTimer
                    interval: root.typingDebounceInterval
                    onTriggered: {
                        resultModel.values = LauncherSearch.tabResults ?? [];
                        appResults.resetSelection();
                    }
                }

                Connections {
                    target: LauncherSearch
                    function onTabResultsChanged() {
                        resultModel.values = LauncherSearch.tabResults.slice(0, root.typingResultLimit);
                        appResults.resetSelection();
                        debounceTimer.restart();
                    }
                }

                model: ScriptModel {
                    id: resultModel
                    objectProp: "key"
                }

                delegate: SearchItem {
                    id: searchItem
                    // The selectable item for each search result
                    required property var modelData
                    anchors.left: parent?.left
                    anchors.right: parent?.right
                    entry: modelData
                    onSelectedChanged: root.setPreviewItem(searchItem, selected)
                    onHoveredChanged: root.setPreviewItem(searchItem, searchItem.hovered)
                    Component.onDestruction: root.setPreviewItem(searchItem, false)
                    query: StringUtils.cleanOnePrefix(root.searchingText, [Config.options.search.prefix.action, Config.options.search.prefix.app, Config.options.search.prefix.clipboard, Config.options.search.prefix.emojis, Config.options.search.prefix.symbols, Config.options.search.prefix.math, Config.options.search.prefix.shellCommand, Config.options.search.prefix.webSearch])

                }
            }
            Rectangle {
                anchors.fill: parent
                visible: root.activeZone === "results"
                color: "transparent"
                border.color: ColorUtils.transparentize(Appearance.colors.colTertiary, 0.45)
                border.width: 1
                radius: Appearance.rounding.normal
            }
            }
        }
    }
}
