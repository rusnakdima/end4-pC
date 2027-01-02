import QtQuick
import Quickshell

import qs
import qs.modules.common
import qs.modules.ii.advancedPaste
import qs.modules.ii.imagePreview
import qs.modules.ii.background
import qs.modules.ii.bar
import qs.modules.ii.dock

import qs.modules.ii.equalizer
import qs.modules.ii.lock
import qs.modules.ii.mediaControls
import qs.modules.ii.notificationPopup
import qs.modules.ii.onScreenDisplay
import qs.modules.ii.onScreenKeyboard
import qs.modules.ii.overview
import qs.modules.ii.peek
import qs.modules.ii.windowSwitcher
import qs.modules.ii.polkit
import qs.modules.ii.settings
import qs.modules.ii.regionSelector
import qs.modules.ii.screenshotEditor
import qs.modules.ii.screenCorners
import qs.modules.ii.screenTranslator
import qs.modules.ii.sessionScreen
import qs.modules.ii.sidebarLeft
import qs.modules.ii.sidebarRight
import qs.modules.ii.utilities
import qs.modules.ii.overlay
import qs.modules.ii.verticalBar
import qs.modules.ii.voiceInput
import qs.modules.ii.wallpaperSelector
import qs.modules.ii.desktopMenu
import qs.modules.ii.dropover
import qs.modules.ii.frame

Scope {
    id: familyRoot

    // Wave 2 panels (popups, overlays, settings, sidebars) load slightly after
    // first paint so Bar, Background and Dock appear immediately on login.
    property bool deferredReady: false

    Timer {
        interval: 400
        running: Config.ready
        repeat: false
        onTriggered: familyRoot.deferredReady = true
    }

    // Wave 1: visible desktop chrome
    PanelLoader { extraCondition: !Config.options.bar.vertical; component: Bar {} }
    PanelLoader { extraCondition: Config.options.bar.vertical; component: VerticalBar {} }
    PanelLoader { component: Background {} }
    PanelLoader { extraCondition: Config.options.dock.enable; component: Dock {} }
    PanelLoader { component: NotificationPopup {} }
    PanelLoader { component: OnScreenDisplay {} }
    PanelLoader { component: Lock {} }
    PanelLoader { component: ScreenCorners {} }
    PanelLoader { component: NiriBackdrop {} }
    PanelLoader { component: ScreenFrame {} }

    // Wave 2: deferred until after first paint (or immediately when opened)
    PanelLoader { extraCondition: familyRoot.deferredReady || GlobalStates.advancedPasteOpen; component: AdvancedPaste {} }
    PanelLoader { extraCondition: familyRoot.deferredReady || GlobalStates.imagePreviewOpen; component: ImagePreview {} }
    PanelLoader { extraCondition: familyRoot.deferredReady || GlobalStates.peekOpen; component: Peek {} }
    PanelLoader { extraCondition: familyRoot.deferredReady || GlobalStates.equalizerOpen; component: EqualizerPopup {} }
    PanelLoader { extraCondition: familyRoot.deferredReady || GlobalStates.mediaControlsOpen; component: MediaControls {} }
    PanelLoader { extraCondition: familyRoot.deferredReady || GlobalStates.oskOpen; component: OnScreenKeyboard {} }
    PanelLoader { extraCondition: familyRoot.deferredReady || GlobalStates.overlayOpen; component: Overlay {} }
    PanelLoader { extraCondition: familyRoot.deferredReady || GlobalStates.overviewOpen; component: Overview {} }
    PanelLoader { extraCondition: familyRoot.deferredReady || GlobalStates.windowSwitcherOpen; component: WindowSwitcher {} }
    PanelLoader { extraCondition: familyRoot.deferredReady; component: Polkit {} }
    PanelLoader { extraCondition: familyRoot.deferredReady || GlobalStates.regionSelectorOpen; component: RegionSelector {} }
    PanelLoader { extraCondition: familyRoot.deferredReady; component: ScreenshotEditorOverlay {} }
    PanelLoader { extraCondition: familyRoot.deferredReady; component: ScreenTranslator {} }
    PanelLoader { extraCondition: familyRoot.deferredReady; component: FindMouseOverlay {} }
    PanelLoader { extraCondition: familyRoot.deferredReady; component: MouseClickRipple {} }
    PanelLoader { extraCondition: familyRoot.deferredReady; component: WinterSnow {} }
    PanelLoader { extraCondition: familyRoot.deferredReady; component: ScreenRuler {} }
    PanelLoader { extraCondition: familyRoot.deferredReady || GlobalStates.sessionOpen; component: SessionScreen {} }
    PanelLoader { extraCondition: familyRoot.deferredReady || GlobalStates.sidebarLeftOpen; component: SidebarLeft {} }
    PanelLoader { extraCondition: familyRoot.deferredReady || GlobalStates.sidebarRightOpen; component: SidebarRight {} }
    PanelLoader { extraCondition: familyRoot.deferredReady; component: VoiceInputOverlay {} }
    PanelLoader { extraCondition: familyRoot.deferredReady || GlobalStates.wallpaperSelectorOpen; component: WallpaperSelector {} }
    PanelLoader { extraCondition: familyRoot.deferredReady || GlobalStates.settingsOpen; component: Settings {} }
    PanelLoader { extraCondition: familyRoot.deferredReady; component: DesktopMenu {} }
    PanelLoader { extraCondition: GlobalStates.dropShelfOpen; component: DropShelfPanel {} }
}
