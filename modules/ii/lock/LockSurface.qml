import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell.Services.UPower
import Quickshell.Services.Mpris
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.common.panels.lock
import qs.modules.ii.bar as Bar
import Quickshell
import Quickshell.Services.SystemTray
import "."

MouseArea {
    id: root
    required property LockContext context
    property bool active: false
    readonly property bool pinMode: context.authMethod === LockContext.AuthMethodEnum.Pin
    property bool showInputField: active || context.currentText.length > 0 || context.pinText.length > 0
    readonly property bool requirePasswordToPower: Config.options.lock.security.requirePasswordToPower
    readonly property MprisPlayer activePlayer: {
        const preferred = Config.options.bar.media.preferredPlayer.trim().toLowerCase()
        if (preferred.length === 0) return MprisController.activePlayer
        const _ = MprisController.players.count
        for (const p of MprisController.players) {
            if ((p.identity ?? "").toLowerCase().includes(preferred) ||
                (p.desktopEntry ?? "").toLowerCase().includes(preferred))
                return p
        }
        return MprisController.activePlayer
    }

    property var    artUrl:      activePlayer?.trackArtUrl ?? ""
    // Source list opened by clicking the media pill in the left toolbar.
    property bool mediaPopupOpen: false
    readonly property color toolbarColor: Config.options.appearance.uiBackground === "oled" ? "#000000" : Appearance.m3colors.m3surfaceContainer

    // Force focus on entry
    function forceFieldFocus() {
        passwordBox.forceActiveFocus();
    }

    // One submit path for Enter and the on-screen button, so they cannot
    // disagree on which PAM method to use.
    function submit() {
        console.log("[Lock] submit() called, pinMode =", root.pinMode);
        if (root.pinMode) root.context.tryPinUnlock(root.ctrlHeld);
        else root.context.tryUnlock(root.ctrlHeld);
    }

    function togglePhone() {
        if (root.context.phonePending) root.context.cancelPhone();
        else root.context.requestPhone();
        forceFieldFocus();
    }

    function setMethod(method) {
        root.context.authMethod = method;
        root.context.clearText();
        root.context.pinText = "";
        passwordBox.text = "";
        passwordBox.forceActiveFocus();
    }
    Connections {
        target: context
        function onShouldReFocus() {
            forceFieldFocus();
        }
    }
    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            if (!GlobalStates.screenLocked) {
                userList.closePopup();
                root.mediaPopupOpen = false;
            }
        }
    }
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton
    onPressed: mouse => {
        userList.closePopup();
        root.mediaPopupOpen = false;
        forceFieldFocus();
    }
    onPositionChanged: mouse => {
        forceFieldFocus();
    }

    // Toolbar appearing animation
    property real toolbarScale: 0.9
    property real toolbarOpacity: 0
    Behavior on toolbarScale {
        NumberAnimation {
            duration: Appearance.animation.elementMove.duration
            easing.type: Appearance.animation.elementMove.type
            easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
        }
    }
    Behavior on toolbarOpacity {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }

    // Init
    Component.onCompleted: {
        forceFieldFocus();
        toolbarScale = 1;
        toolbarOpacity = 1;
    }

    // Key presses
    property bool ctrlHeld: false
    Keys.onPressed: event => {
        if (event.key === Qt.Key_F8 && phoneButton.enabled && phoneButton.visible) {
            if (!event.isAutoRepeat) root.togglePhone();
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Escape) root.context.cancelPhone();
        root.context.resetClearTimer();
        if (event.key === Qt.Key_Control) {
            root.ctrlHeld = true;
        }
        if (event.key === Qt.Key_Escape && root.mediaPopupOpen) {
            root.mediaPopupOpen = false;
            return;
        }
        if (event.key === Qt.Key_Escape && userList.popupOpen) {
            userList.closePopup();
            return;
        }
        if (event.key === Qt.Key_Escape) { // Esc to clear
            root.context.currentText = "";
        }
        forceFieldFocus();
    }
    Keys.onReleased: event => {
        if (event.key === Qt.Key_Control) {
            root.ctrlHeld = false;
        }
        forceFieldFocus();
    }

    // RippleButton {
    //     anchors {
    //         top: parent.top
    //         left: parent.left
    //         leftMargin: 10
    //         topMargin: 10
    //     }
    //     implicitHeight: 40
    //     colBackground: Appearance.colors.colLayer2
    //     onClicked: {
    //         context.unlocked(LockContext.ActionEnum.Unlock);
    //         GlobalStates.screenLocked = false;
    //     }
    //     contentItem: StyledText {
    //         text: "[[ DEBUG BYPASS ]]"
    //     }
    // }

    Loader {
        anchors.fill: parent
        z: -1
        active: WM.compositor === "niri"

        sourceComponent: Item {
            anchors.fill: parent

            Image {
                id: lockBgSource
                anchors.fill: parent
                source: Wallpapers.displayPathFor(Config.options.background.wallpaperPath)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                visible: false
            }
            FastBlur {
                anchors.fill: parent
                source: lockBgSource
                radius: 0 // fixme
            }
        }
    }

    // Clicking the centered wallpaper (a square around the screen center
    // matching its locked size) plays the heartbeat thump on the background.
    // Keeps the password field focused like any other lock-screen press.
    MouseArea {
        id: centeredWallpaperThumpArea
        z: 1
        width: Math.max(1, Config.options.background.centeredWallpaperSize)
        height: width
        anchors.centerIn: parent
        visible: Config.options.background.centeredWallpaper
        onClicked: {
            root.forceFieldFocus()
            GlobalStates.centeredWallpaperThumpRequested()
        }
        // Scroll cycles the centered wallpaper shape (up = next, down = previous),
        // same cooldown as the desktop so fast scrolling can't skip shapes.
        onWheel: (wheel) => {
            if (!Config.options.background.centeredWallpaperShapeCycle) return
            if (shapeCycleCooldown.running) return
            root.forceFieldFocus()
            GlobalStates.cycleCenteredWallpaperShape(wheel.angleDelta.y > 0 ? 1 : -1)
            shapeCycleCooldown.restart()
            wheel.accepted = true
        }
        Timer {
            id: shapeCycleCooldown
            interval: 400
        }
    }

    // Main toolbar: password box
    Toolbar {
        id: mainIsland
        colBackground: root.toolbarColor
        glass: true
        glassFullscreen: true
        anchors {
            horizontalCenter: parent.horizontalCenter
            bottom: parent.bottom
            bottomMargin: 20
        }
        Behavior on anchors.bottomMargin {
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }

        scale: root.toolbarScale
        opacity: root.toolbarOpacity

        IconToolbarButton {
            id: phoneButton
            visible: root.context.phoneAvailable
            enabled: root.context.phoneEligible && (!root.context.phoneBusy || root.context.phonePending)
            toggled: root.context.phonePending
            text: toggled ? "close" : "smartphone"
            Accessible.name: toggled ? Translation.tr("Cancel phone approval (F8)")
                : Translation.tr("Unlock with phone (F8)")
            onClicked: root.togglePhone()
            StyledToolTip {
                visible: phoneButton.hovered
                text: phoneButton.Accessible.name
            }
        }

        // Fingerprint
        Loader {
            Layout.leftMargin: 10
            Layout.rightMargin: 6
            Layout.alignment: Qt.AlignVCenter
            active: root.context.fingerprintsConfigured
            visible: active

            sourceComponent: MaterialSymbol {
                id: fingerprintIcon
                fill: 1
                text: "fingerprint"
                iconSize: Appearance.font.pixelSize.hugeass
                color: Appearance.colors.colOnSurfaceVariant
            }
        }

        // One rounded block holds the password/PIN field, the cyclic
        // Password/PIN toggle and the submit arrow (mirrors the SDDM ii
        // login field): the field has no inner background pill of its own,
        // so they read as one control.
        Rectangle {
            id: passwordBlock
            Layout.leftMargin: 2
            Layout.fillHeight: true
            implicitWidth: passwordRow.implicitWidth
            radius: height / 2
            color: Appearance.colors.colLayer1
            border.width: GlobalStates.screenUnlockFailed ? 1 : 0
            border.color: Appearance.colors.colError
            clip: true

            RowLayout {
                id: passwordRow
                anchors.fill: parent
                spacing: 0

                ToolbarTextField {
                    id: passwordBox
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 200
                    Layout.leftMargin: 8
                    Layout.rightMargin: 2
                    // The block above is the single background.
                    background: Item {}
                    placeholderText: {
                        if (root.context.phonePending) return Translation.tr("Approve on your phone");
                        if (root.context.phoneFailed) return Translation.tr("Phone unlock failed");
                        if (root.pinMode) return GlobalStates.screenUnlockFailed ? Translation.tr("Incorrect PIN") : Translation.tr("Enter PIN");
                        return GlobalStates.screenUnlockFailed ? Translation.tr("Incorrect password") : Translation.tr("Enter password");
                    }
                    validator: root.pinMode ? pinValidator : null

                    // Style
                    clip: true
                    font.pixelSize: Appearance.font.pixelSize.small
                    selectedTextColor: materialShapeChars ? "transparent" : Appearance.colors.colOnSecondaryContainer
                    selectionColor: materialShapeChars ? "transparent" : Appearance.colors.colSecondaryContainer

                    // Password
                    enabled: !root.context.unlockInProgress
                    echoMode: TextInput.Password
                    inputMethodHints: root.pinMode ? (Qt.ImhSensitiveData | Qt.ImhDigitsOnly) : Qt.ImhSensitiveData

                    RegularExpressionValidator {
                        id: pinValidator
                        regularExpression: /^[0-9]*$/
                    }

                    // Synchronizing (across monitors) and unlocking
                    onTextChanged: {
                        if (root.pinMode) root.context.pinText = this.text;
                        else root.context.currentText = this.text;
                    }
                    onAccepted: root.submit()
                    Connections {
                        target: root.context
                        function onCurrentTextChanged() {
                            if (!root.pinMode) passwordBox.text = root.context.currentText;
                        }
                        function onPinTextChanged() {
                            if (root.pinMode) passwordBox.text = root.context.pinText;
                        }
                    }

                    Keys.onPressed: event => {
                        if (root.context.phonePending && (event.text.length > 0 || event.key === Qt.Key_Escape))
                            root.context.cancelPhone();
                        root.context.resetClearTimer();
                    }

                    // Shake when wrong password
                    ErrorShakeAnimation {
                        id: wrongPasswordShakeAnim
                        target: passwordBox
                    }
                    Connections {
                        target: GlobalStates
                        function onScreenUnlockFailedChanged() {
                            if (GlobalStates.screenUnlockFailed) wrongPasswordShakeAnim.restart();
                        }
                    }

                    // We're drawing dots manually
                    property bool materialShapeChars: Config.options.lock.materialShapeChars
                    color: ColorUtils.transparentize(Appearance.colors.colOnLayer1, materialShapeChars ? 1 : 0)
                    Loader {
                        active: passwordBox.materialShapeChars
                        anchors {
                            fill: parent
                            leftMargin: passwordBox.padding
                            rightMargin: passwordBox.padding
                        }
                        sourceComponent: PasswordChars {
                            length: root.pinMode ? root.context.pinText.length : root.context.currentText.length
                            selectionStart: passwordBox.selectionStart
                            selectionEnd: passwordBox.selectionEnd
                            cursorPosition: passwordBox.cursorPosition
                        }
                    }
                }

                // Cyclic Password/PIN toggle, inside the same pill block as
                // the field and submit arrow like the SDDM greeter. Icon-only:
                // it shows the mode a click switches to, and the selector is
                // never gated on pin.enabled so a fresh profile can reach PIN.
                ToolbarButton {
                    id: modeToggle
                    implicitWidth: 32
                    implicitHeight: 32
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    Layout.alignment: Qt.AlignVCenter
                    Layout.fillHeight: false
                    Layout.rightMargin: 2
                    hoverEnabled: true
                    Accessible.name: root.pinMode
                        ? Translation.tr("Switch to password")
                        : Translation.tr("Switch to PIN")

                    MouseArea {
                        anchors.fill: parent
                        onPressed: modeToggle.down = true
                        onReleased: {
                            modeToggle.down = false;
                            root.setMethod(root.pinMode
                                ? LockContext.AuthMethodEnum.Password
                                : LockContext.AuthMethodEnum.Pin);
                        }
                        onCanceled: modeToggle.down = false
                    }

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        iconSize: 22
                        text: root.pinMode ? "password" : "pin"
                        color: modeToggle.hovered
                            ? Appearance.colors.colOnSurface
                            : Appearance.colors.colOnSurfaceVariant
                        animateChange: true
                    }
                }

                ToolbarButton {
                    id: confirmButton
                    implicitWidth: 32
                    implicitHeight: 32
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    Layout.alignment: Qt.AlignVCenter
                    Layout.rightMargin: 4
                    Layout.fillHeight: false
                    toggled: true
                    enabled: !root.context.unlockInProgress
                    colBackgroundToggled: Appearance.colors.colPrimary

                    // RippleButton's own MouseArea consumes clicks and its click()
                    // path has proven unreliable here. An explicit overlay guarantees
                    // the submit action fires; it still drives Button.down for feedback.
                    MouseArea {
                        anchors.fill: parent
                        onPressed: confirmButton.down = true
                        onReleased: {
                            confirmButton.down = false;
                            root.submit();
                        }
                        onCanceled: confirmButton.down = false
                    }

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        iconSize: 24
                        text: {
                            if (root.context.targetAction === LockContext.ActionEnum.Unlock) {
                                return root.ctrlHeld ? "coffee" : "arrow_right_alt";
                            } else if (root.context.targetAction === LockContext.ActionEnum.Poweroff) {
                                return "power_settings_new";
                            } else if (root.context.targetAction === LockContext.ActionEnum.Reboot) {
                                return "restart_alt";
                            } else if (root.context.targetAction === LockContext.ActionEnum.SwitchUser) {
                                return "switch_account";
                            }
                        }
                        color: confirmButton.enabled ? Appearance.colors.colOnPrimary : Appearance.colors.colSubtext
                    }
                }
            }
        }
    }

    // Left toolbar
    Toolbar {
        id: leftIsland
        // Above the centered wallpaper hit area (z: 1), so the user dropdown
        // can receive clicks even when it opens over the screen centre.
        z: 2
        colBackground: root.toolbarColor
        glass: true
        glassFullscreen: true
        visible: Config.options.lock.showToolbars
        anchors {
            right: mainIsland.left
            top: mainIsland.top
            bottom: mainIsland.bottom
            rightMargin: 10
        }
        scale: root.toolbarScale
        opacity: root.toolbarOpacity

        // SDDM-style user dropdown. Selecting another user keeps this
        // session locked and hands authentication to the SDDM greeter.
        UserList {
            id: userList
            Layout.leftMargin: 8
            Layout.alignment: Qt.AlignVCenter
            visible: Config.options.lock.showSwitchUser
            onPopupOpenChanged: root.context.cancelPhone()
            z: 3
            onOwnUserClicked: root.forceFieldFocus()
        }

        // Media player info 
        Loader {
            Layout.leftMargin: 2
            Layout.rightMargin: 2
            Layout.alignment: Qt.AlignVCenter
            active: MprisController.activePlayer !== null
            visible: active && Config.options.lock.showMedia
            onActiveChanged: {
                if (!active) root.mediaPopupOpen = false;
            }

            sourceComponent: Item {
                implicitWidth: mediaRow.implicitWidth
                implicitHeight: mediaRow.implicitHeight
                
                readonly property MprisPlayer activePlayer: MprisController.activePlayer
                readonly property string cleanedTitle: StringUtils.cleanMusicTitle(activePlayer?.trackTitle) || ""
                readonly property bool playing: activePlayer?.playbackState === MprisPlaybackState.Playing

                Timer {
                    running: playing
                    interval: Config.options.resources.updateInterval
                    repeat: true
                    onTriggered: activePlayer.positionChanged()
                }

                // Clicking the pill (outside its buttons) opens the source list.
                MouseArea {
                    anchors.fill: mediaRow
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.mediaPopupOpen = !root.mediaPopupOpen
                }

                RowLayout {
                    id: mediaRow
                    spacing: 8
                    anchors.centerIn: parent
                    
                    Rectangle {
                        id: artRect
                        implicitWidth: 40
                        implicitHeight: 40
                        radius: Appearance.rounding.full
                        color: Appearance.colors.colPrimaryContainer
                        Layout.alignment: Qt.AlignVCenter
                        clip: true 

                        layer.enabled: true
                        layer.effect: OpacityMask {
                            maskSource: Rectangle {
                                width: artRect.width
                                height: artRect.height
                                radius: artRect.radius
                            }
                        }

                        StyledImage {
                            anchors.centerIn: parent
                            width: artRect.width
                            height: artRect.height
                            source: {
                                if (!root.artUrl || root.artUrl.length === 0) return ""
                                if (root.artUrl.startsWith("/")) return "file://" + root.artUrl
                                return root.artUrl
                            }
                            fillMode: Image.PreserveAspectCrop
                            cache: false
                            antialiasing: true
                            sourceSize.width: artRect.width * 2
                            sourceSize.height: artRect.height * 2
                            visible: root.artUrl !== ""
                        }

                        MaterialSymbol {
                            anchors.centerIn: parent
                            fill: 1
                            text: "music_note"
                            iconSize: Appearance.font.pixelSize.normal
                            color: Appearance.colors.colOnSecondaryContainer
                            visible: root.artUrl === ""
                        }
                    }
                    
                    Column {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: -2
                        
                        StyledText {
                            horizontalAlignment: Text.AlignLeft
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            width: Math.min(implicitWidth, 180) 
                            color: Appearance.colors.colOnSurfaceVariant
                            text: {
                                var artist = activePlayer?.trackArtist || " ";
                                return artist.length > 25 ? artist.substring(0, 25) + "..." : artist;
                            }
                            font.pixelSize: Appearance.font.pixelSize.smaller
                        }
                        
                        StyledText {
                            horizontalAlignment: Text.AlignLeft
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            width: Math.min(implicitWidth, 180) 
                            color: Appearance.colors.colOnSurfaceVariant
                            text: {
                                var title = cleanedTitle;
                                return title.length > 30 ? title.substring(0, 30) + "..." : title;
                            }
                            font.weight: Font.Medium
                            font.pixelSize: Appearance.font.pixelSize.small
                        }
                    }
                    
                    ClippedFilledCircularProgress {
                        id: mediaCircProg
                        Layout.alignment: Qt.AlignVCenter
                        lineWidth: Appearance.rounding.unsharpen
                        value: activePlayer?.position / activePlayer?.length
                        implicitSize: 24
                        colPrimary: Appearance.colors.colOnSurfaceVariant
                        enableAnimation: false
                        
                        Item {
                            anchors.centerIn: parent
                            width: mediaCircProg.implicitSize
                            height: mediaCircProg.implicitSize
                            
                            MaterialSymbol {
                                anchors.centerIn: parent
                                fill: 1
                                // Reflect the real playback state: equalizer bars
                                // while audio is actually playing, a plain note
                                // when the player is paused.
                                text: activePlayer?.playbackState === MprisPlaybackState.Playing ? "graphic_eq" : "music_note"
                                iconSize: Appearance.font.pixelSize.normal
                                color: Appearance.colors.colOnSurfaceVariant
                                animateChange: true
                            }
                        }
                    }

                    IconToolbarButton {
                        Layout.alignment: Qt.AlignVCenter
                        Layout.fillHeight: false
                        implicitWidth: 30
                        implicitHeight: 30
                        text: "skip_previous"
                        enabled: activePlayer?.canGoPrevious ?? false
                        onClicked: activePlayer?.previous()
                    }

                    IconToolbarButton {
                        Layout.alignment: Qt.AlignVCenter
                        Layout.fillHeight: false
                        implicitWidth: 30
                        implicitHeight: 30
                        text: activePlayer?.playbackState === MprisPlaybackState.Playing ? "pause" : "play_arrow"
                        enabled: activePlayer?.canTogglePlaying ?? false
                        onClicked: activePlayer?.togglePlaying()
                    }

                    IconToolbarButton {
                        Layout.alignment: Qt.AlignVCenter
                        Layout.fillHeight: false
                        implicitWidth: 30
                        implicitHeight: 30
                        text: "skip_next"
                        enabled: activePlayer?.canGoNext ?? false
                        onClicked: activePlayer?.next()
                    }
                }

                // Source list: the same Player cards the theme's media popup
                // uses, rendered inside the lock surface because layer-shell
                // popups cannot appear above a locked session.
                Item {
                    id: mediaPopup
                    visible: root.mediaPopupOpen
                    z: 4
                    width: Math.min(Appearance.sizes.mediaControlsWidth, root.width - 24)
                    height: Math.min(mediaFlickable.contentHeight, root.height * 0.5)
                    anchors {
                        bottom: parent.top
                        bottomMargin: 6
                        left: parent.left
                    }

                    Flickable {
                        id: mediaFlickable
                        anchors.fill: parent
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        contentWidth: width
                        contentHeight: mediaCards.implicitHeight
                        flickableDirection: Flickable.VerticalFlick

                        Column {
                            id: mediaCards
                            width: mediaFlickable.width
                            spacing: -Appearance.sizes.elevationMargin

                            Repeater {
                                model: ScriptModel {
                                    values: MprisController.players
                                }
                                delegate: Player {
                                    required property MprisPlayer modelData
                                    width: mediaCards.width
                                    height: Appearance.sizes.mediaControlsHeight
                                    radius: Appearance.rounding.screenRounding - Appearance.sizes.hyprlandGapsOut + 1
                                    growFrom: "top"
                                    player: modelData
                                }
                            }
                        }
                    }
                }
            }
        }

        // Keyboard layout (Xkb)
        Loader {
            Layout.rightMargin: 8
            Layout.fillHeight: true
            visible: !Config.options.lock.showMedia || MprisController.activePlayer === null

            sourceComponent: Row {
                spacing: 8

                MaterialSymbol {
                    id: keyboardIcon
                    anchors.verticalCenter: parent.verticalCenter
                    fill: 1
                    text: "keyboard_alt"
                    iconSize: Appearance.font.pixelSize.huge
                    color: Appearance.colors.colOnSurfaceVariant
                }
                Loader {
                    anchors.verticalCenter: parent.verticalCenter
                    sourceComponent: StyledText {
                        text: HyprlandXkb.currentLayoutCode
                        color: Appearance.colors.colOnSurfaceVariant
                        animateChange: true
                    }
                }
            }
        }

        // Keyboard layout (Fcitx)
        Bar.SysTray {
            Layout.rightMargin: 10
            Layout.alignment: Qt.AlignVCenter
            showSeparator: false
            showOverflowMenu: false
            pinnedItems: SystemTray.items.values.filter(i => i.id == "Fcitx")
            visible: pinnedItems.length > 0
        }
    }

    // Right toolbar
    Toolbar {
        id: rightIsland
        colBackground: root.toolbarColor
        glass: true
        glassFullscreen: true
        visible: Config.options.lock.showToolbars
        anchors {
            left: mainIsland.right
            top: mainIsland.top
            bottom: mainIsland.bottom
            leftMargin: 10
        }

        scale: root.toolbarScale
        opacity: root.toolbarOpacity

        IconAndTextPair {
            visible: Battery.available
            icon: Battery.isCharging ? "bolt" : "battery_android_full"
            text: Math.round(Battery.percentage * 100)
            color: (Battery.isLow && !Battery.isCharging) ? Appearance.colors.colError : Appearance.colors.colOnSurfaceVariant
        }

        IconToolbarButton {
            id: sleepButton
            onClicked: {
                root.context.cancelPhone();
                Session.suspend();
            }
            text: "dark_mode"
        }

        PasswordGuardedIconToolbarButton {
            id: powerButton
            text: "power_settings_new"
            targetAction: LockContext.ActionEnum.Poweroff
        }

        PasswordGuardedIconToolbarButton {
            id: rebootButton
            text: "restart_alt"
            targetAction: LockContext.ActionEnum.Reboot
        }
    }

    component PasswordGuardedIconToolbarButton: IconToolbarButton {
        id: guardedBtn
        required property var targetAction

        toggled: root.context.targetAction === guardedBtn.targetAction

        onClicked: {
            if (!root.requirePasswordToPower) {
                root.context.unlocked(guardedBtn.targetAction);
                return;
            }
            if (root.context.targetAction === guardedBtn.targetAction) {
                root.context.resetTargetAction();
            } else {
                root.context.targetAction = guardedBtn.targetAction;
                root.context.shouldReFocus();
            }
        }
    }

    component IconAndTextPair: Row {
        id: pair
        required property string icon
        required property string text
        property color color: Appearance.colors.colOnSurfaceVariant

        spacing: 4
        Layout.fillHeight: true
        Layout.leftMargin: 10
        Layout.rightMargin: 10
        

        MaterialSymbol {
            anchors.verticalCenter: parent.verticalCenter
            fill: 1
            text: pair.icon
            iconSize: Appearance.font.pixelSize.huge
            animateChange: true
            color: pair.color
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: pair.text
            color: pair.color
        }
    }
}
