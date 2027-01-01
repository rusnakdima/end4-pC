pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    property alias states: persistentStatesJsonAdapter
    property string fileDir: Directories.state
    property string fileName: "states.json"
    property string filePath: `${root.fileDir}/${root.fileName}`

    property bool ready: false
    property string previousHyprlandInstanceSignature: ""
    property bool isNewHyprlandInstance: previousHyprlandInstanceSignature !== states.hyprlandInstanceSignature

    onReadyChanged: {
        root.previousHyprlandInstanceSignature = root.states.hyprlandInstanceSignature
        root.states.hyprlandInstanceSignature = Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || ""
    }

    Timer {
        id: fileReloadTimer
        interval: 100
        repeat: false
        onTriggered: {
            persistentStatesFileView.reload()
        }
    }

    // Periodic refresh to catch file replacements (mv) that inotify
    // might miss when the inode changes.
    Timer {
        id: periodicRefreshTimer
        interval: 500
        repeat: true
        running: true
        onTriggered: {
            persistentStatesFileView.reload()
        }
    }

    // Watch the states file with inotifywait for immediate updates when
    // the recording state changes (the record script replaces the file via mv).
    Process {
        id: inotifyWatchProcess
        running: true
        command: ["bash", "-c", `inotifywait -m -e close_write,moved_to --format '%f' '$(dirname '${root.filePath}')' 2>/dev/null | while read f; do if [ \"\$f\" = \"$(basename '${root.filePath}')\" ]; then echo 'reload'; fi; done`]
        stdout: SplitParser {
            onRead: line => {
                if (line.trim() === "reload") {
                    persistentStatesFileView.reload()
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            // Restart the watcher if it exits
            if (exitCode !== 0) {
                inotifyRestartTimer.restart()
            }
        }
    }

    Timer {
        id: inotifyRestartTimer
        interval: 2000
        repeat: false
        onTriggered: {
            inotifyWatchProcess.running = true
        }
    }

    Timer {
        id: fileWriteTimer
        interval: 100
        repeat: false
        onTriggered: {
            persistentStatesFileView.writeAdapter()
        }
    }

    FileView {
        id: persistentStatesFileView
        path: root.filePath

        watchChanges: true
        onFileChanged: fileReloadTimer.restart()
        onAdapterUpdated: fileWriteTimer.restart()
        onLoaded: root.ready = true
        onLoadFailed: error => {
            console.log("Failed to load persistent states file:", error);
            if (error == FileViewError.FileNotFound) {
                fileWriteTimer.restart();
            }
        }

        adapter: JsonAdapter {
            id: persistentStatesJsonAdapter

            property string hyprlandInstanceSignature: ""

            property JsonObject ai: JsonObject {
                property string model: "gemini-2.5-flash"
                property real temperature: 0.5
            }

            property JsonObject cheatsheet: JsonObject {
                property int tabIndex: 0
            }

            property JsonObject sidebar: JsonObject {
                property JsonObject bottomGroup: JsonObject {
                    property bool collapsed: false
                    property int tab: 0
                }

                // Spoiler state for the two collapsible right-sidebar cards.
                // Both default to expanded so a fresh session looks exactly
                // like it did before the spoilers existed; the first toggle is
                // what persists. Same store, same reasoning as bottomGroup.
                property JsonObject notifications: JsonObject {
                    property bool collapsed: false
                }
                property JsonObject sliders: JsonObject {
                    property bool collapsed: false
                }
                property JsonObject quickToggles: JsonObject {
                    property bool collapsed: false
                }
            }

            property JsonObject booru: JsonObject {
                property bool allowNsfw: false
                property string provider: "yandere"
            }

            property JsonObject idle: JsonObject {
                property bool inhibit: false
            }

            // Software brightness levels for screens without DDC/CI or a
            // sysfs backlight. Entries are {name, value}; they are saved so a
            // shell/theme reload does not snap an external monitor back to
            // 100% when its only brightness control is the shell's dim layer.
            property JsonObject brightness: JsonObject {
                property list<var> software: []
            }

            // Output device assigned to each monitor's mouse-wheel zone.
            // Entries are {screen, device}; an empty device means "follow the
            // system default". The wheel only changes that device's volume.
            property JsonObject audio: JsonObject {
                property list<var> wheelDeviceByScreen: []
                // Last output used without Bluetooth: restored as default
                // when a Bluetooth output that was default disappears.
                property string mainSinkName: ""
            }

            // Addresses of the windows services/WindowMode.qml floated
            // itself while the stacking mode was on. They are tiled again
            // when the mode goes back to tiling, so windows that float
            // because of their own rules (dialogs, pavucontrol, ...) are
            // never stolen from a rule that asked for floating.
            //
            // ownedSpans holds the windows the service stretched over every
            // monitor. They get a normal floating size back when the span
            // rule is removed.
            property JsonObject windowMode: JsonObject {
                property list<string> ownedFloats: []
                property list<string> ownedSpans: []
                // Windows whose global opacity WindowMode overrides for a
                // rule with disableOpacity (a browser PiP). Declared here so
                // the runtime reconcile can write the list back; without the
                // key the assignment throws and aborts reconcile entirely.
                property list<string> ownedOpacity: []
                // Windows WindowMode pinned for an "Always On Top" rule.
                property list<string> ownedPinned: []
                // Windows the opacity keybind made fully opaque, so a press
                // hands them back to the global opacity instead of forcing
                // 1.0 again. Kept apart from ownedOpacity (app rules).
                property list<string> manualOpacity: []
            }

            // Addresses of the windows services/NativeBlur.qml switched the
            // compositor blur off for ("blur native windows only"). Kept in
            // the session state so a shell that restarts can hand the blur
            // back when the option is switched off again.
            property JsonObject nativeBlur: JsonObject {
                property list<string> owned: []
            }

            // Windows hidden by the shell's minimize button, together with
            // the workspace they came from. The service restores them when
            // the dock or alt-tab activates them again.
            property JsonObject windowControls: JsonObject {
                property list<var> minimized: []
            }

            property JsonObject record: JsonObject {
                property bool enable: false
            }

            // Seasonal overlay mode: "auto" picks the season from the current
            // month (winter snow, spring petals, summer fireflies/pollen,
            // autumn leaves). Kept in session state so a reload preserves it.
            property JsonObject winter: JsonObject {
                property bool enable: false
                property string season: "auto"
            }

            property JsonObject overlay: JsonObject {
                property list<string> open: ["crosshair", "recorder", "volumeMixer", "resources"]
                property JsonObject crosshair: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: true
                    property real x: 827
                    property real y: 441
                    property real width: 250
                    property real height: 100
                }
                property JsonObject floatingImage: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: false
                    property real x: 1650
                    property real y: 390
                    property real width: 0
                    property real height: 0
                }
                property JsonObject fpsLimiter: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: false
                    property real x: 1570
                    property real y: 615
                    property real width: 280
                    property real height: 80
                }
                property JsonObject recorder: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: false
                    property real x: 80
                    property real y: 80
                    property real width: 350
                    property real height: 130
                }
                property JsonObject resources: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: true
                    property real x: 1500
                    property real y: 770
                    property real width: 350
                    property real height: 200
                    property int tabIndex: 0
                }
                property JsonObject volumeMixer: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: false
                    property real x: 80
                    property real y: 280
                    property real width: 350
                    property real height: 600
                    property int tabIndex: 0
                }
                property JsonObject notes: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: true
                    property real x: 1400
                    property real y: 42
                    property real width: 460
                    property real height: 330
                }
            }

            property JsonObject timer: JsonObject {
                property JsonObject pomodoro: JsonObject {
                    property bool running: false
                    property int start: 0
                    property bool isBreak: false
                    property int cycle: 0
                }
                property JsonObject stopwatch: JsonObject {
                    property bool running: false
                    property int start: 0
                    property list<var> laps: []
                }
                property JsonObject countdown: JsonObject {
                    property bool running: false
                    property int duration: 0
                    property int start: 0
                }
            }
        }
    }
}
