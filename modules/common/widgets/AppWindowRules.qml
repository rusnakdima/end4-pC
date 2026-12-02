import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * The per-app half of the window mode: a list of window classes that
 * always stack, always tile, or always stretch over every monitor, no
 * matter which mode the session is in. A rule can also pin its window
 * (Always On Top) and/or ignore the global opacity; those two effects are
 * independent of the mode and of each other. A rule can be switched off;
 * it stays in the list with its settings intact but has no effect until
 * it is switched back on.
 *
 * The list is edited through a ListModel so a half typed class name does
 * not write itself into the config on every keystroke - the model is
 * committed back on a debounce, the way the autostart list does it.
 */
ColumnLayout {
    id: root
    Layout.fillWidth: true
    // Room enough that two blocks never read as one list.
    spacing: 10

    property bool writing: false

    // The rule list gets long once several apps have one. Only the first
    // few blocks are shown until the rest are opened, and a block keeps
    // its parameters folded until it is opened itself.
    readonly property int collapsedRows: 3
    property bool listExpanded: false
    property int expandOnCreate: -1

    function modeLabel(mode) {
        if (mode === "span") return Translation.tr("All monitors");
        return mode === "tiling" ? Translation.tr("Tiling") : Translation.tr("Stacking");
    }

    // The config can hold a rule that a newer version wrote. Keep the
    // known modes exactly as they are: rewriting a span rule to stacking
    // would silently drop the stretch on the next edit.
    function normalizeMode(mode) {
        return (mode === "tiling" || mode === "span") ? mode : "stacking";
    }

    ListModel {
        id: entries
    }

    // The windows that are open right now, so a window can be picked
    // instead of typed. Every app offers one entry for the app as a whole
    // and one entry per single window with its title: picking a single
    // window is what targets one sub-window (a browser PiP) without
    // dragging every window of the app in, and picking the app entry keeps
    // the rule on the class alone. The value carries both halves, joined
    // by a separator no window title contains.
    readonly property string windowSeparator: "\u0001"
    readonly property var runningWindows: {
        const sep = root.windowSeparator;
        const seen = new Set();
        const list = [];
        for (const win of (HyprlandData.windowList ?? [])) {
            const winClass = String(win.class ?? "");
            const winTitle = String(win.title ?? "");
            if (winClass.length === 0) continue;
            if (!seen.has(winClass + sep)) {
                seen.add(winClass + sep);
                list.push({
                    "displayName": Translation.tr("%1 (all windows)").arg(winClass),
                    "value": winClass + sep,
                    "winClass": winClass,
                    "winTitle": ""
                });
            }
            if (winTitle.length === 0 || seen.has(winClass + sep + winTitle)) continue;
            seen.add(winClass + sep + winTitle);
            list.push({
                "displayName": Translation.tr("%1 — %2").arg(winClass).arg(winTitle),
                "value": winClass + sep + winTitle,
                "winClass": winClass,
                "winTitle": winTitle
            });
        }
        // Grouped by class with the whole-app entry first, so an app and
        // its windows stay together whatever the translations say.
        list.sort((a, b) => a.winClass.localeCompare(b.winClass)
            || (a.winTitle.length === 0 ? -1 : b.winTitle.length === 0 ? 1 : 0)
            || a.winTitle.localeCompare(b.winTitle));
        return list;
    }

    // The picker entry that describes the rule of this row: the single
    // window when the rule carries a title, the whole-app entry when it
    // does not, and the placeholder when nothing running matches - a
    // typed title must never be shown as if it were a picked one.
    function currentPickerValue(winClass, winTitle) {
        if (winClass.length === 0) return "";
        const match = root.runningWindows.find(w => w.winClass === winClass && w.winTitle === winTitle);
        return match ? match.value : "";
    }

    function snapshot() {
        const list = [];
        for (let i = 0; i < entries.count; i++) {
            const entry = entries.get(i);
            list.push({ "class": String(entry.winClass), "title": String(entry.winTitle ?? ""), "mode": entry.mode, "disableOpacity": entry.disableOpacity === true, "pin": entry.pin === true, "enabled": entry.enabled === true });
        }
        return list;
    }

    function configSnapshot() {
        return (WindowMode.appRules ?? []).map(rule => ({
            "class": String(rule?.class ?? ""),
            "title": String(rule?.title ?? ""),
            "mode": root.normalizeMode(rule?.mode),
            "disableOpacity": rule?.disableOpacity === true,
            // An old config has no pin field but used the PiP marker for it.
            // Normalize once here so the switch shows the truth and the next
            // commit writes an explicit value.
            "pin": WindowMode.rulePins(rule),
            // Likewise, a rule written before the switch existed is on.
            "enabled": WindowMode.ruleEnabled(rule)
        }));
    }

    function loadFromConfig() {
        entries.clear();
        for (const rule of root.configSnapshot()) {
            entries.append({ "winClass": rule.class, "winTitle": rule.title, "mode": rule.mode, "disableOpacity": rule.disableOpacity === true, "pin": rule.pin === true, "enabled": rule.enabled === true });
        }
    }

    function commit() {
        root.writing = true;
        WindowMode.setAppRules(root.snapshot());
        root.writing = false;
    }

    function setField(index, key, value) {
        if (index < 0 || index >= entries.count || entries.get(index)[key] === value) return;
        entries.setProperty(index, key, value);
        root.commit();
    }

    function addEntry() {
        entries.append({ "winClass": "", "winTitle": "", "mode": "stacking", "disableOpacity": false, "pin": false, "enabled": true });
        // The new row opens itself, and so does the list when the row would
        // otherwise land below the fold.
        root.expandOnCreate = entries.count - 1;
        if (entries.count > root.collapsedRows) root.listExpanded = true;
        root.commit();
    }

    function removeEntry(index) {
        entries.remove(index);
        root.commit();
    }

    Component.onCompleted: root.loadFromConfig()

    Connections {
        target: Config.options.hyprland.windowMode
        function onAppRulesChanged() {
            // A commit of this widget owns the list until it is done.
            if (root.writing) return;
            if (JSON.stringify(root.snapshot()) !== JSON.stringify(root.configSnapshot())) root.loadFromConfig();
        }
    }

    NoticeBox {
        Layout.fillWidth: true
        materialIcon: "info"
        text: Translation.tr("Stacking floats every window so they overlap, tiling keeps the layout. A rule below keeps one app on the other side of that choice; All monitors also floats it, stretches it over every screen and ignores fullscreen requests. Window class plus Window subclass narrow a rule to one window of an app (a picture-in-picture, for example), and Disable opacity makes exactly that window ignore the global opacity.")
    }

    StyledText {
        Layout.fillWidth: true
        Layout.leftMargin: 8
        visible: entries.count === 0
        wrapMode: Text.Wrap
        color: Appearance.colors.colSubtext
        font.pixelSize: Appearance.font.pixelSize.small
        text: Translation.tr("No rules yet. Every app then follows the mode of the session.")
    }

    // One rule is one block: a bordered, slate-backed card whose header is
    // the spoiler bar. Shut, a block only reads what its rule decides (app
    // plus mode); open, the fields of that rule come up inside the same
    // block instead of beside it.
    Repeater {
        model: entries

        delegate: Rectangle {
            id: entryItem
            objectName: "ruleCard-" + index
            Layout.fillWidth: true

            visible: root.listExpanded || index < root.collapsedRows

            // Shut, the block is its header alone; open, the fields of the
            // rule are added below it.
            implicitHeight: entryColumn.implicitHeight
            radius: Appearance.rounding.normal
            border.width: 1
            border.color: headerButton.hovered
                ? Appearance.colors.colOutlineVariant
                : ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.55)
            color: headerButton.hovered
                ? Appearance.colors.colLayer1Hover
                : Appearance.colors.colLayer1

            Behavior on color {
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }
            Behavior on border.color {
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }

            readonly property string entryClass: model.winClass
            readonly property string entryTitle: model.winTitle ?? ""
            readonly property string entryMode: model.mode
            readonly property bool entryDisableOpacity: model.disableOpacity === true
            readonly property bool entryPin: model.pin === true
            readonly property bool entryEnabled: model.enabled === true
            property bool expanded: false

            Component.onCompleted: {
                if (index === root.expandOnCreate) {
                    expanded = true;
                    root.expandOnCreate = -1;
                }
            }

            ColumnLayout {
                id: entryColumn
                // Deliberately not anchored: the block above reads this
                // layout for its height, and an anchored child would read
                // the block back.
                width: parent.width
                spacing: 0

                RowLayout {
                    id: headerRow
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    Layout.bottomMargin: 4
                    Layout.rightMargin: 8
                    spacing: 6

                    // The header folds and unfolds this app's parameters. The
                    // mode badge stays readable while the block is shut, so
                    // the list still says what each rule decides.
                    RippleButton {
                        id: headerButton
                        Layout.fillWidth: true
                        Layout.preferredHeight: 44
                        padding: 0
                        hoverEnabled: true
                        buttonRadius: Appearance.rounding.normal
                        // The tint lives on the block itself, so the hover
                        // never paints over the rounded corners of the card.
                        colBackground: "transparent"
                        colBackgroundHover: "transparent"
                        colRipple: ColorUtils.transparentize(Appearance.colors.colOnLayer1, 0.9)
                        onClicked: entryItem.expanded = !entryItem.expanded

                        contentItem: Item {
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 6
                                spacing: 8

                                MaterialSymbol {
                                    text: entryItem.expanded ? "expand_less" : "expand_more"
                                    iconSize: Appearance.font.pixelSize.normal
                                    color: Appearance.colors.colSubtext
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    // The subclass belongs in the shut block
                                    // too: two rules of the same app differ
                                    // only by it.
                                    text: {
                                        const label = entryItem.entryClass !== ""
                                            ? entryItem.entryClass
                                            : Translation.tr("App %1").arg(index + 1);
                                        return entryItem.entryTitle !== ""
                                            ? Translation.tr("%1 — %2").arg(label).arg(entryItem.entryTitle)
                                            : label;
                                    }
                                    // A parked rule still reads as a saved
                                    // rule, but not as one that is in force.
                                    color: entryItem.entryEnabled
                                        ? Appearance.colors.colOnLayer1
                                        : Appearance.colors.colSubtext
                                    font.pixelSize: Appearance.font.pixelSize.normal
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }

                                // The pin stays legible while the block is
                                // shut: it is the one rule parameter that
                                // changes how the window sits above others.
                                // A parked rule has no live pin to show.
                                MaterialSymbol {
                                    visible: entryItem.entryPin && entryItem.entryEnabled
                                    Layout.alignment: Qt.AlignVCenter
                                    text: "keep"
                                    iconSize: Appearance.font.pixelSize.normal
                                    color: Appearance.colors.colPrimary
                                }

                                Rectangle {
                                    visible: !entryItem.expanded
                                    Layout.alignment: Qt.AlignVCenter
                                    radius: height / 2
                                    color: ColorUtils.transparentize(entryItem.entryEnabled
                                        ? Appearance.colors.colPrimary
                                        : Appearance.colors.colSubtext, 0.86)
                                    implicitHeight: modeBadge.implicitHeight + 8
                                    implicitWidth: modeBadge.implicitWidth + 16

                                    StyledText {
                                        id: modeBadge
                                        anchors.centerIn: parent
                                        text: entryItem.entryEnabled
                                            ? root.modeLabel(entryItem.entryMode)
                                            : Translation.tr("Disabled")
                                        color: entryItem.entryEnabled
                                            ? Appearance.colors.colPrimary
                                            : Appearance.colors.colSubtext
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.Medium
                                    }
                                }
                            }
                        }
                        // The header button exposes `hovered`; the icon does
                        // not, and a tooltip on a parent without it would
                        // show itself permanently.
                        StyledToolTip {
                            extraVisibleCondition: !entryItem.entryEnabled
                                || (entryItem.entryPin && entryItem.entryEnabled)
                            text: !entryItem.entryEnabled
                                ? Translation.tr("This rule is saved but not applied until you switch it back on.")
                                : Translation.tr("Pinned (Always on top)")
                        }
                    }

                    // The switch is a sibling of the header button: RippleButton
                    // owns a MouseArea across its whole area, so nesting the
                    // switch inside it would also expand the card on a click.
                    StyledSwitch {
                        objectName: "ruleEnabledSwitch-" + index
                        // The visible switch has no text label; keep the
                        // setting name for assistive technology.
                        Accessible.name: Translation.tr("Enabled")
                        Layout.preferredWidth: 40
                        Layout.preferredHeight: 24
                        Layout.alignment: Qt.AlignVCenter
                        checked: entryItem.entryEnabled
                        onClicked: root.setField(index, "enabled", checked)
                        StyledToolTip {
                            text: Translation.tr("A rule that is off stays saved, but does not affect any window until you switch it back on.")
                        }
                    }

                    RippleButton {
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32
                        Layout.alignment: Qt.AlignVCenter
                        buttonRadius: width / 2
                        colBackground: ColorUtils.transparentize(Appearance.colors.colError, 0.85)
                        colBackgroundHover: ColorUtils.transparentize(Appearance.colors.colError, 0.6)
                        colRipple: ColorUtils.transparentize(Appearance.colors.colError, 0.5)
                        onClicked: root.removeEntry(index)
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            horizontalAlignment: Text.AlignHCenter
                            text: "delete"
                            iconSize: Appearance.font.pixelSize.normal
                            color: Appearance.colors.colError
                        }
                        StyledToolTip {
                            text: Translation.tr("Remove")
                        }
                    }
                }

                // The fields. Folded to nothing, so the block closes over
                // them instead of jumping.
                Item {
                    id: detail
                    Layout.fillWidth: true
                    clip: true
                    implicitHeight: entryItem.expanded ? detailColumn.implicitHeight : 0

                    Behavior on implicitHeight {
                        NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                    }

                    ColumnLayout {
                        id: detailColumn
                        width: parent.width
                        spacing: 0

                        // A hairline under the header: it marks the block as
                        // open without drawing a second frame around the
                        // fields.
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.leftMargin: 14
                            Layout.rightMargin: 14
                            Layout.bottomMargin: 6
                            implicitHeight: 1
                            color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.55)
                        }

                        GroupedList {
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            Layout.bottomMargin: 10
                            // The fields sit on their own slate panel inside
                            // the block, so the content reads apart from the
                            // header it opened from.
                            bgcolor: Appearance.colors.colLayer2
                            itemVerticalPadding: 16

                            ConfigTextArea {
                                id: classField
                                Layout.fillWidth: true
                                buttonIcon: "select_window"
                                text: Translation.tr("Window class")
                                description: Translation.tr("Regex matched against the window class, e.g. zen")
                                placeholderText: Translation.tr("e.g. firefox")
                                fieldWidth: 320
                                value: entryItem.entryClass

                                property bool ready: false
                                Component.onCompleted: ready = true

                                onValueChanged: if (ready) classDebounce.restart()
                                onConfirmClicked: {
                                    classDebounce.stop()
                                    root.setField(index, "winClass", value)
                                }
                                textArea.onActiveFocusChanged: {
                                    if (!textArea.activeFocus && ready) {
                                        classDebounce.stop()
                                        root.setField(index, "winClass", value)
                                    }
                                }

                                Timer {
                                    id: classDebounce
                                    interval: 600
                                    onTriggered: root.setField(index, "winClass", classField.value)
                                }
                            }

                            ConfigComboBox {
                                Layout.fillWidth: true
                                buttonIcon: "apps"
                                text: Translation.tr("Running window")
                                description: Translation.tr("Pick a single window to target only it, or the app entry to target every window of the app")
                                searchable: true
                                fixedWidth: true
                                fieldWidth: 260
                                // The first entry is the placeholder: the combo box
                                // falls back to the first item of its model, so a rule
                                // that matches nothing running has to say so.
                                model: [{ "displayName": Translation.tr("Choose one"), "value": "" }].concat(root.runningWindows)
                                currentValue: root.currentPickerValue(entryItem.entryClass, entryItem.entryTitle)
                                onSelected: newValue => {
                                    const picked = root.runningWindows.find(win => win.value === newValue);
                                    if (!picked) return;
                                    // Both halves come from the entry that was picked:
                                    // the app entry carries an empty title (all windows
                                    // of the class), a window entry carries its title.
                                    root.setField(index, "winClass", picked.winClass);
                                    root.setField(index, "winTitle", picked.winTitle);
                                }
                            }

                            ConfigTextArea {
                                id: titleField
                                Layout.fillWidth: true
                                buttonIcon: "title"
                                text: Translation.tr("Window subclass (title regex)")
                                description: Translation.tr("Narrows the rule to one window, e.g. Picture-in-Picture. Leave empty to match every window of the app")
                                placeholderText: Translation.tr("e.g. Picture-in-Picture (regex)")
                                fieldWidth: 320
                                value: entryItem.entryTitle

                                property bool ready: false
                                Component.onCompleted: ready = true

                                onValueChanged: if (ready) titleDebounce.restart()
                                onConfirmClicked: {
                                    titleDebounce.stop()
                                    root.setField(index, "winTitle", value)
                                }
                                textArea.onActiveFocusChanged: {
                                    if (!textArea.activeFocus && ready) {
                                        titleDebounce.stop()
                                        root.setField(index, "winTitle", value)
                                    }
                                }

                                Timer {
                                    id: titleDebounce
                                    interval: 600
                                    onTriggered: root.setField(index, "winTitle", titleField.value)
                                }
                            }

                            ConfigSelectionArray {
                                text: Translation.tr("Always")
                                icon: "swap_horiz"
                                currentValue: entryItem.entryMode
                                onSelected: newValue => root.setField(index, "mode", newValue)
                                options: [
                                    { displayName: Translation.tr("Stacking"), icon: "layers", value: "stacking" },
                                    { displayName: Translation.tr("Tiling"), icon: "grid_view", value: "tiling" },
                                    { displayName: Translation.tr("All monitors"), icon: "desktop_windows", value: "span" },
                                ]
                            }

                            ConfigSwitch {
                                Layout.fillWidth: true
                                buttonIcon: "opacity"
                                text: Translation.tr("Disable opacity (ignore global)")
                                checked: entryItem.entryDisableOpacity
                                onCheckedChanged: {
                                    if (checked === entryItem.entryDisableOpacity) return
                                    root.setField(index, "disableOpacity", checked)
                                }
                            }

                            ConfigSwitch {
                                Layout.fillWidth: true
                                buttonIcon: "keep"
                                text: Translation.tr("Pin (Always on top)")
                                checked: entryItem.entryPin
                                onCheckedChanged: {
                                    if (checked === entryItem.entryPin) return
                                    root.setField(index, "pin", checked)
                                }
                                StyledToolTip {
                                    text: Translation.tr("Keep this window above other windows, like Super + P. Independent of the mode and of Disable opacity.")
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // The rest of the list, once there is a rest.
    RippleButton {
        visible: entries.count > root.collapsedRows
        Layout.fillWidth: true
        Layout.preferredHeight: 40
        buttonRadius: Appearance.rounding.normal
        colBackground: "transparent"
        colBackgroundHover: ColorUtils.transparentize(Appearance.colors.colLayer1, 0.5)
        colRipple: ColorUtils.transparentize(Appearance.colors.colLayer1, 0.7)
        onClicked: root.listExpanded = !root.listExpanded
        contentItem: Item {
            RowLayout {
                anchors.centerIn: parent
                spacing: 6
                MaterialSymbol {
                    text: root.listExpanded ? "expand_less" : "expand_more"
                    iconSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colSubtext
                }
                StyledText {
                    text: root.listExpanded
                        ? Translation.tr("Show fewer")
                        : Translation.tr("Show all %1 apps").arg(entries.count)
                    color: Appearance.colors.colSubtext
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.Medium
                }
            }
        }
    }

    RippleButton {
        Layout.fillWidth: true
        Layout.preferredHeight: 44
        buttonRadius: Appearance.rounding.normal
        colBackground: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.88)
        colBackgroundHover: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.7)
        colRipple: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.5)
        onClicked: root.addEntry()
        contentItem: Item {
            RowLayout {
                anchors.centerIn: parent
                spacing: 8
                MaterialSymbol {
                    text: "add"
                    iconSize: Appearance.font.pixelSize.larger
                    color: Appearance.colors.colPrimary
                }
                StyledText {
                    text: Translation.tr("Add app")
                    color: Appearance.colors.colPrimary
                    font.weight: Font.Medium
                }
            }
        }
    }
}
