//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000
//@ pragma Env QT_LOGGING_RULES=qt.text.font.db.info=false
// Remove two slashes below and adjust the value to change the UI scale
////@ pragma Env QT_SCALE_FACTOR=1
import "modules/common"
import "services"
import "panelFamilies"
import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

ShellRoot {
    id: root

    ReloadPopup {}

    Process {
        id: autostartProc
        command: ["python3", `${Directories.scriptPath}/hyprland/autostart.py`]
    }

    function applyAvatar() {
        const path = Config.options.profile.avatarPicture;
        const user = SystemInfo.username;
        if (path !== "" && user !== "" && user !== "user") {
            Quickshell.execDetached([
                `${Directories.scriptPath}/profile/apply-avatar-bg.sh`,
                path, user
            ]);
        }
    }

    Connections {
        target: Config.options.profile
        function onAvatarPictureChanged() { root.applyAvatar() }
    }

    Connections {
        target: Config
        function onReadyChanged() {
            if (!Config.ready) return

            root.applyAvatar()

            if (WM.compositor === "niri") {
                Config.options.background.lockWall = ""
                Config.options.overview.enable = false
            }

            if (Config.options.hyprland.autostartApps.enable &&
                Config.options.hyprland.autostartApps.apps.length > 0) {
                autostartProc.running = true
            }
        }
    }

    // Delay before forcing the non-visual services. Keep it short: it only
    // needs to cover one rendered frame, not a human-perceptible wait.
    property int deferredInitDelay: 100

    // Only work that decides what the first frame looks like belongs here.
    // Every call below instantiates a service singleton, so doing all of them
    // synchronously used to delay the bar and wallpaper by seconds. The rest
    // is moved to timers, which fire after the first paint and in small
    // batches so no single event-loop turn does all the heavy work.
    Component.onCompleted: {
        // Only the theme decides the first frame's colors, so only it
        // stays synchronous. Hyprsunset (night-light state) and the
        // Bluetooth restore check move to the deferred batch below:
        // instantiating those singletons here used to delay first paint.
        MaterialThemeLoader.reapplyTheme()

        wallpaperInitTimer.start()
        windowModeInitTimer.start()
        deferredInitTimer.start()
        HyprlandSessionGuard.check()
    }

    // The wallpaper image is re-applied from config on every shell start;
    // restart the clip's clock the same way so a video wallpaper is part of
    // the theme and starts playing instead of sitting on its poster.
    Timer {
        id: wallpaperInitTimer
        interval: root.deferredInitDelay
        repeat: false
        onTriggered: {
            Wallpapers.load()
            WallpaperVideo.restart()
        }
    }

    // The window mode has to be back in place before the first window is
    // looked at: the rules file covers the windows that open from now on, and
    // this brings the ones that are already open in line.
    Timer {
        id: windowModeInitTimer
        interval: root.deferredInitDelay * 2
        repeat: false
        onTriggered: WindowMode.apply()
    }

    // Services whose state is not visible in the first frame (clipboard,
    // football scores, update count, first-run dialog, conflict check).
    Timer {
        id: deferredInitTimer
        interval: root.deferredInitDelay * 2
        repeat: false
        onTriggered: {
            Hyprsunset.load()
            // Start the post-reload Bluetooth restore check in this engine too.
            BluetoothRestore.ensureLoaded()
            FirstRunExperience.load()
            ConflictKiller.load()
            Cliphist.refresh()
            Football.load()
            Updates.load()
            // Re-assert (or hand back) the native-only blur on the windows
            // that are already open when the shell comes back.
            NativeBlur.scheduleApply()
            lateInitTimer.start()
        }
    }

    // Force the lazy singletons that own global shortcuts/IPC handlers.
    // Otherwise their targets only appear after the first time the
    // corresponding window happens to be opened.
    Timer {
        id: lateInitTimer
        interval: root.deferredInitDelay * 3
        repeat: false
        onTriggered: {
            AdvancedPaste.close()
            ImagePreview.close()
            Peek.close()
            DesktopUtilities.stopFindMouse()
            // Owns the generated "quickshell:runCommand:<id>" shortcuts; reading
            // it here registers them before any Hyprland bind can dispatch one.
            GeneratedCommandShortcuts.reload()
            // Owns the sessionRestore IPC target; the bar menu is a lazy
            // Loader, so without this the target only appears after first use.
            SessionRestore.refresh()
        }
    }
    
    // Panel families
    property list<string> families: ["ii", "waffle"]
    function cyclePanelFamily() {
        const currentIndex = families.indexOf(Config.options.panelFamily)
        const nextIndex = (currentIndex + 1) % families.length
        Config.options.panelFamily = families[nextIndex]
    }

    component PanelFamilyLoader: LazyLoader {
        required property string identifier
        property bool extraCondition: true
        active: Config.ready && Config.options.panelFamily === identifier && extraCondition
    }

    PanelFamilyLoader {
        identifier: "ii"
        component: IllogicalImpulseFamily {}
    }

    PanelFamilyLoader {
        identifier: "waffle"
        component: WaffleFamily {}
    }

    // Shortcuts
    IpcHandler {
        target: "panelFamily"

        function cycle(): void {
            root.cyclePanelFamily()
        }
    }

    // Waffle family sidebars use their own flags and their own namespaced IPC
    // targets, so they never fight the end4-pC sidebars for the same state.

    CompositorGlobalShortcut {
        name: "panelFamilyCycle"
        description: "Cycles panel family"

        onPressed: root.cyclePanelFamily()
    }

    // Registered here, and not in the service, because shell.qml is the one
    // file that is always loaded. Reading SpeechToText creates the
    // singleton.
    CompositorGlobalShortcut {
        name: "sttToggle"
        description: "Toggles speech to text"

        // One gesture enables the feature when it is off and starts recording.
        onPressed: SpeechToText.toggleDictation()
    }

    // Same entry point for scripts and compositors without Hyprland global
    // shortcuts: qs ipc call stt toggle
    IpcHandler {
        target: "stt"

        function toggle(): void {
            SpeechToText.toggleDictation();
        }

        function start(): void {
            if (!SpeechToText.recording) SpeechToText.toggleDictation();
        }

        function stop(): void {
            if (SpeechToText.recording) SpeechToText.stopRecording();
        }

        function status(): string {
            return JSON.stringify(SpeechToText.status());
        }
    }

    // Voice assistant: the service owns the state, this shell owns the side
    // effects. Both entry points (GUI button, headset key, IPC) land on the
    // same toggle, so the flow is identical whichever one was pressed.
    CompositorGlobalShortcut {
        name: "voiceAssistantToggle"
        description: "Toggles the voice assistant"

        onPressed: VoiceAssistant.toggle()
    }

    Connections {
        target: VoiceAssistant

        function onDictationStartRequested(): void {
            // Local-model discovery ran once at Ai creation, possibly
            // before the local server finished starting at login.
            Ai.refreshLocalModels();
            SpeechToText.toggleDictation("assistant");
            // A muted or disabled microphone makes toggleDictation() refuse the
            // start without changing recorder state. Clear the listening flag
            // instead of leaving the bar button and chat mic stuck.
            if (!SpeechToText.recording && !SpeechToText.transcribing)
                VoiceAssistant.syncRecorderState(false, false);
        }
        function onDictationStopRequested(): void {
            if (SpeechToText.recording) SpeechToText.stopRecording();
        }
        function onAssistantRequested(text): void {
            Ai.sendUserMessage(text);
        }
    }

    Connections {
        target: SpeechToText

        function onTranscriptReady(text): void {
            if (SpeechToText.deliveryMode === "assistant")
                VoiceAssistant.acceptTranscript(text);
        }
        function onTranscriptSegment(text): void {
            if (SpeechToText.deliveryMode === "assistant")
                VoiceAssistant.appendTranscriptSegment(text);
        }
        function onRecordingChanged(): void {
            if (SpeechToText.deliveryMode === "assistant" || (!SpeechToText.recording && !SpeechToText.transcribing))
                VoiceAssistant.syncRecorderState(SpeechToText.recording, SpeechToText.transcribing);
        }
        function onTranscribingChanged(): void {
            if (SpeechToText.deliveryMode === "assistant" || (!SpeechToText.recording && !SpeechToText.transcribing))
                VoiceAssistant.syncRecorderState(SpeechToText.recording, SpeechToText.transcribing);
        }
    }

    // Created fresh on open and destroyed on close, like PeekPanel: a
    // Window created invisible at startup never maps on Wayland.
    Loader {
        active: Config.options.voiceAssistant.enabled && VoiceAssistant.chatVisible
        source: "modules/ii/voiceAssistant/VoiceAssistantWindow.qml"
    }

    IpcHandler {
        target: "voiceAssistant"

        function toggle(): void {
            VoiceAssistant.toggle();
        }
        function start(): void {
            if (VoiceAssistant.state !== "listening") VoiceAssistant.activate();
        }
        function stop(): void {
            if (VoiceAssistant.state === "listening") VoiceAssistant.toggle();
        }
        function close(): void {
            VoiceAssistant.closeChat();
        }
        function status(): string {
            return JSON.stringify(VoiceAssistant.status());
        }
    }
}
