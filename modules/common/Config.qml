pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common.functions
import "functions/ConfigLayers.js" as Layers

Singleton {
    id: root
    property alias options: configOptionsJsonAdapter
    property bool ready: false
    // Incremented each time a merged apply completes; `ready` is latched
    // publish-once, `revision` is the signal for consumers that must
    // re-apply config values on later cycles.
    property int revision: 0
    property int readWriteDelay: 50 // milliseconds
    property bool blockWrites: false
    // Non-persistent overrides applied on top of the user config for the
    // current runtime only (for example a VNC-adapted portrait layout).
    // They are reapplied after every config layer apply and stripped before
    // diffing the user file, so they never get saved to disk.
    property var runtimeOverrides: ({})
    property var runtimeOverrideBackups: ({})

    // Layered config: system defaults from the checkout, user overrides from
    // a separate JSON file, and a generated merged file for the JsonAdapter.
    property var systemTree: ({})
    property var userTree: ({})
    property int overrideDriftCount: 0
    property bool applyingLayers: false
    // Text this shell itself just wrote to the user file. A reload that
    // returns exactly this text is our own write and needs no re-apply; a
    // reload with anything else is an external edit and must be applied.
    property string pendingUserWrite: ""
    property string userFileStamp: ""
    property bool userFileStampKnown: false
    property bool migrating: false
    property bool needMigration: false
    property bool layersInitialised: false
    property bool systemReady: false
    property bool userReady: false
    // True only while the adapter holds the fully merged system+user tree.
    // A write to the user file must never be driven by an adapter that is
    // still showing system defaults: diffing that state against the system
    // tree yields an empty diff and would erase every user choice.
    property bool mergedApplied: false

    function applyValues(tree, prefix) {
        // Dynamic maps declared as `property var` cannot be merged key by key:
        // a new key has no leaf in the typed adapter yet, so the recursion
        // would drop it. Assign these maps whole, like an array.
        const wholesale = ["keybinds.overrides", "keybinds.seriesOverrides"];
        for (const key of Object.keys(tree ?? {})) {
            const value = tree[key];
            const path = prefix ? `${prefix}.${key}` : key;
            // A committed @runtime: marker stands for a typed QML default that
            // is resolved at runtime; writing it would replace a live path with
            // a literal marker string.
            if (typeof value === "string" && value.startsWith("@runtime:")) continue;
            if (wholesale.includes(path)) {
                root.setNestedValue(path, value);
            } else if (value !== null && typeof value === "object" && !Array.isArray(value)) {
                applyValues(value, path);
            } else {
                root.setNestedValue(path, value);
            }
        }
    }

    // Returns true when any leaf in `userTree` differs from `snapshot`
    // (a plain JSON clone of the live adapter), ignoring @runtime: markers,
    // keys absent from the typed adapter, and paths currently owned by
    // transient runtimeOverrides.
    function hasUserOverrideDrift(tree, snapshot, prefix, activeRuntime) {
        if (!tree || typeof tree !== "object" || Array.isArray(tree)) return false;
        const wholesale = ["keybinds.overrides", "keybinds.seriesOverrides"];
        for (const key of Object.keys(tree)) {
            const value = tree[key];
            const path = prefix ? `${prefix}.${key}` : key;
            if (typeof value === "string" && value.startsWith("@runtime:")) continue;
            if (activeRuntime.has(path)) continue;
            if (wholesale.includes(path) || value === null || typeof value !== "object" || Array.isArray(value)) {
                const live = root.nestedValue(snapshot, path);
                if (live === undefined) continue;
                if (!Layers.deepEqual(live, value)) return true;
            } else if (hasUserOverrideDrift(value, snapshot, path, activeRuntime)) {
                return true;
            }
        }
        return false;
    }

    // Reapply user-overrides.json onto the live adapter and regenerated mirror
    // files if drift is detected (for example after a hot-reload, racing file
    // load, or an external edit to config.json/merged.json).
    function reapplyUserOverrides(force = false) {
        if (!root.layersInitialised || root.applyingLayers) return false;
        if (applyTimer.running || mergedReloadTimer.running || fileWriteTimer.running) return false;
        const activeRuntime = new Set(root.runtimeOverridePaths());
        if (!force) {
            const snapshot = Layers.stripMeta(
                JSON.parse(JSON.stringify(configOptionsJsonAdapter)));
            if (!root.hasUserOverrideDrift(root.userTree, snapshot, "", activeRuntime))
                return false;
        }
        root.overrideDriftCount += 1;
        root.mergedApplied = false;
        root.applyLayers();
        return true;
    }

    function applyLayers() {
        // Both layers have been read (or are known to be absent), so the
        // merge can be trusted. An empty system tree is a valid layer too:
        // requiring a non-empty one used to leave `ready` false forever when
        // defaults/system-config.json was missing.
        if (root.systemReady && root.userReady)
            root.layersInitialised = true;
        applyTimer.restart();
    }

    // @runtime: markers in the system snapshot stand for these typed QML
    // defaults, resolved on this machine. Kept in sync with the marker map
    // in scripts/generate-system-config.py. diffFromSystem compares against
    // them: the untouched default is omitted from the user file, an explicit
    // user choice for these paths is kept.
    function runtimeMarkerDefaults() {
        const videos = FileUtils.trimFileProtocol(Directories.videos);
        const pictures = FileUtils.trimFileProtocol(Directories.pictures);
        return {
            "@runtime:Directories.videos": videos,
            "@runtime:Directories.videos/Screencasts": `${videos}/Screencasts`,
            "@runtime:Directories.pictures/Screenshots": `${pictures}/Screenshots`
        };
    }

    function nestedValue(tree, path) {
        let obj = tree;
        for (const key of path.split(".")) {
            if (obj === undefined || obj === null) return undefined;
            obj = obj[key];
        }
        return obj;
    }

    function setNestedInObject(tree, path, value) {
        const keys = path.split(".");
        let obj = tree;
        for (let i = 0; i < keys.length - 1; ++i) {
            if (!obj[keys[i]] || typeof obj[keys[i]] !== "object") obj[keys[i]] = {};
            obj = obj[keys[i]];
        }
        if (obj && typeof obj === "object") obj[keys[keys.length - 1]] = value;
    }

    function runtimeOverridePaths() {
        const paths = [];
        for (const map of Object.values(root.runtimeOverrides ?? {}))
            for (const path of Object.keys(map ?? {}))
                if (!paths.includes(path)) paths.push(path);
        return paths;
    }

    function applyRuntimeOverrideValues() {
        for (const map of Object.values(root.runtimeOverrides ?? {}))
            for (const [path, value] of Object.entries(map ?? {}))
                root.setNestedValue(path, value);
    }

    // Apply a set of runtime-only overrides owned by `owner`. Values stay
    // active until clearRuntimeOverrides(owner) is called.
    function applyRuntimeOverrides(owner, values) {
        const next = JSON.parse(JSON.stringify(root.runtimeOverrides ?? {}));
        next[owner] = values ?? {};
        const backups = JSON.parse(JSON.stringify(root.runtimeOverrideBackups ?? {}));
        for (const path of Object.keys(next[owner])) {
            if (!(path in backups))
                backups[path] = root.nestedValue(root.options, path);
        }
        const active = new Set();
        for (const map of Object.values(next))
            for (const path of Object.keys(map ?? {})) active.add(path);
        for (const path of Object.keys(backups)) {
            if (!active.has(path)) {
                root.setNestedValue(path, backups[path]);
                delete backups[path];
            }
        }
        root.runtimeOverrides = next;
        root.runtimeOverrideBackups = backups;
        root.applyRuntimeOverrideValues();
    }

    function clearRuntimeOverrides(owner) {
        if (!(owner in (root.runtimeOverrides ?? {}))) return;
        const next = JSON.parse(JSON.stringify(root.runtimeOverrides ?? {}));
        delete next[owner];
        const backups = JSON.parse(JSON.stringify(root.runtimeOverrideBackups ?? {}));
        const active = new Set();
        for (const map of Object.values(next))
            for (const path of Object.keys(map ?? {})) active.add(path);
        for (const path of Object.keys(backups)) {
            if (!active.has(path)) {
                root.setNestedValue(path, backups[path]);
                delete backups[path];
            }
        }
        root.runtimeOverrides = next;
        root.runtimeOverrideBackups = backups;
        root.applyRuntimeOverrideValues();
    }

    function writeUserOverrides() {
        if (!root.layersInitialised || root.applyingLayers || root.blockWrites) return;
        // The adapter can only be diffed once it holds system+user. During a
        // startup or hot-reload apply it still carries system defaults for a
        // short window; writing then would store the empty diff (system ==
        // adapter) and delete the user's file. Skip and let the apply finish.
        if (!root.mergedApplied) return;
        // A pending layer apply would re-apply the old userTree over this
        // in-flight value; defer it until the new tree is stored.
        applyTimer.stop();
        const current = Layers.stripMeta(JSON.parse(JSON.stringify(configOptionsJsonAdapter)));
        // Runtime-only layout overrides must never leak into the user file.
        for (const [path, backup] of Object.entries(root.runtimeOverrideBackups ?? {}))
            root.setNestedInObject(current, path, backup);
        const diff = Layers.diffFromSystem(root.systemTree, current, root.runtimeMarkerDefaults());
        // The diff is authoritative: restoring a system default removes the
        // key from the user file instead of leaving a stale override behind.
        const complete = diff;
        const nextText = JSON.stringify(complete);
        // Do not rewrite the file when the tree did not change. The merged
        // reload at the end of every apply re-diffs the same tree, and a
        // needless setText() would race the next apply.
        const unchanged = nextText === JSON.stringify(root.userTree);
        root.userTree = complete;
        if (!unchanged) {
            root.pendingUserWrite = nextText;
            userView.setText(nextText);
        }
        // The suppressed watcher load must not be the only path back to the
        // merged file; regenerate it explicitly after the user write.
        applyTimer.restart();
    }

    function migrateLegacy() {
        if (root.migrating) return;
        root.migrating = true;
        legacyView.reload();
    }

    // Sets a nested config value by dotted path.
    // Returns false when the path does not exist or an intermediate segment is not an
    // object, so a typo can never inject a plain {} into a typed JsonObject property.
    function setNestedValue(nestedKey, value) {
        if (typeof nestedKey !== "string" || nestedKey.length === 0) {
            return false;
        }

        let keys = nestedKey.split(".");
        let obj = root.options;

        // Traverse to the parent of the target key
        for (let i = 0; i < keys.length - 1; ++i) {
            if (!obj[keys[i]] || typeof obj[keys[i]] !== "object") {
                return false;
            }
            obj = obj[keys[i]];
        }

        const lastKey = keys[keys.length - 1];
        if (lastKey === "" || !(lastKey in obj)) {
            return false;
        }

        // Only coerce boolean strings; numeric/text strings must stay as-is
        // to avoid corrupting text fields that happen to contain digits.
        let convertedValue = value;
        if (typeof value === "string") {
            let trimmed = value.trim();
            if (trimmed === "true" || trimmed === "false") {
                convertedValue = trimmed === "true";
            } else if (trimmed === "null") {
                convertedValue = null;
            }
        }

        obj[lastKey] = convertedValue;
        return true;
    }

    Timer {
        id: fileReloadTimer
        interval: root.readWriteDelay
        repeat: false
        onTriggered: mergedView.reload()
    }

    Timer {
        id: userFileReloadTimer
        interval: root.readWriteDelay
        repeat: false
        onTriggered: userView.reload()
    }

    Timer {
        id: systemFileReloadTimer
        interval: root.readWriteDelay
        repeat: false
        onTriggered: systemView.reload()
    }

    Timer {
        id: fileWriteTimer
        interval: root.readWriteDelay
        repeat: false
        onTriggered: root.writeUserOverrides()
    }

    Timer {
        id: applyTimer
        interval: 60
        repeat: false
        onTriggered: {
            root.applyingLayers = true;
            root.mergedApplied = false;
            const merged = Layers.deepMerge(root.systemTree, root.userTree);
            root.blockWrites = true;
            root.applyValues(merged, "");
            // Mirror the applied tree, not the raw system tree: the system
            // snapshot carries @runtime: markers for machine-derived values,
            // and scripts that read the merged/legacy JSON need the real
            // value the adapter resolved (e.g. screenRecord.savePath).
            const applied = Layers.stripMeta(
                JSON.parse(JSON.stringify(configOptionsJsonAdapter)));
            // Release blockWrites before writing mergedView so FileView never
            // drops the updated merged.json; applyingLayers remains true until
            // mergedReloadTimer finishes, keeping onAdapterUpdated suppressed.
            root.blockWrites = false;
            mergedView.setText(JSON.stringify(applied));
            legacyOutView.setText(JSON.stringify(applied));
            // Refresh the pre-override values from the merged user layers so
            // clearing an override always restores the real configured state.
            if (Object.keys(root.runtimeOverrideBackups ?? {}).length > 0) {
                const backups = JSON.parse(JSON.stringify(root.runtimeOverrideBackups));
                for (const path of Object.keys(backups))
                    backups[path] = root.nestedValue(merged, path);
                root.runtimeOverrideBackups = backups;
            }
            // Transient overrides sit above the file-backed layers; apply
            // them after the snapshot is mirrored so they never reach disk.
            root.applyRuntimeOverrideValues();
            mergedReloadTimer.restart();
        }
    }

    Timer {
        id: mergedReloadTimer
        interval: 60
        repeat: false
        onTriggered: {
            mergedView.reload();
            root.applyingLayers = false;
        }
    }

    FileView {
        id: systemView
        path: Directories.systemDefaultsPath
        watchChanges: true
        onFileChanged: systemFileReloadTimer.restart()
        onLoaded: {
            try { root.systemTree = JSON.parse(text() ?? "{}"); }
            catch (e) { root.systemTree = {}; }
            root.systemReady = true;
            root.applyLayers();
        }
        onLoadFailed: {
            root.systemTree = {};
            root.systemReady = true;
            root.applyLayers();
        }
    }

    FileView {
        id: userView
        path: Directories.userOverridePath
        watchChanges: true
        blockWrites: root.blockWrites
        onFileChanged: userFileReloadTimer.restart()
        onLoaded: {
            const firstLoad = !root.userReady;
            root.userReady = true;
            const loadedText = text() ?? "";
            // A reload that returns exactly what this shell just wrote is its
            // own write: the tree is already in memory, re-applying it would
            // only race the pending apply. Any other text is an external edit
            // (hand edit, preset, PIN setup, wallpaper script) and is applied.
            if (root.pendingUserWrite !== "") {
                const pending = root.pendingUserWrite;
                root.pendingUserWrite = "";
                if (loadedText === pending) return;
            }
            let tree = {};
            try { tree = JSON.parse(loadedText); }
            catch (e) {
                // Never silently discard the user's file: keep a raw copy so
                // the values can be recovered, then fall back to no overrides.
                const stamp = new Date().toISOString().replace(/[:.]/g, "-");
                const backupDir = `${FileUtils.trimFileProtocol(Directories.config)}/settings-backups`;
                const corruptBackup = `${backupDir}/${stamp}-corrupt.json`;
                const sourcePath = FileUtils.trimFileProtocol(Directories.userOverridePath);
                Quickshell.execDetached([
                    "bash", "-c", 'mkdir -p "$0" && cp "$1" "$2"',
                    backupDir, sourcePath, corruptBackup
                ]);
                tree = {};
            }
            // The identity poll below reloads after every external replace,
            // and the file often still holds exactly what is already applied.
            // Re-applying it would only open a window in which a settings
            // write (blocked while applying) is silently dropped.
            if (!firstLoad && JSON.stringify(tree) === JSON.stringify(root.userTree)) return;
            root.userTree = tree;
            root.applyLayers();
        }
        onLoadFailed: error => {
            root.userReady = true;
            // A failed reload must not leave a pending write behind.
            root.pendingUserWrite = "";
            if (error == FileViewError.FileNotFound) {
                root.needMigration = true;
                root.migrateLegacy();
                return;
            }
            root.userTree = {};
            root.applyLayers();
        }
    }

    // FileView's change watcher follows the file's inode. A writer that
    // replaces the file instead of editing it in place (jq > tmp && mv -
    // config_json_update in scripts/lib/config.sh, the wallpaper scripts,
    // presets, the PIN helpers) leaves the watcher on a dead inode, and every
    // later edit of the user config stays invisible until the shell restarts.
    // Worse, the next settings write then persists the stale in-memory tree
    // over those edits, which is the "my user config keeps resetting" loop.
    // Poll the file identity and reload through the path when it changes.
    Process {
        id: userFileStampProc
        command: ["stat", "-c", "%i:%Y:%s", Directories.userOverridePath]
        stdout: StdioCollector {
            onStreamFinished: {
                const stamp = text.trim();
                if (stamp === "" || stamp === root.userFileStamp) return;
                const known = root.userFileStampKnown;
                root.userFileStamp = stamp;
                root.userFileStampKnown = true;
                if (known) userView.reload();
            }
        }
    }

    Timer {
        interval: 3000
        repeat: true
        running: true
        onTriggered: {
            userFileStampProc.running = true;
            // Override guard: catch any drift between user-overrides.json and
            // the live adapter (even without an external file event).
            root.reapplyUserOverrides(false);
        }
    }

    Component.onCompleted: userFileStampProc.running = true

    FileView {
        id: legacyView
        path: Directories.legacyConfigPath
        onLoaded: {
            if (!root.needMigration) return;
            root.needMigration = false;
            let legacy = {};
            try { legacy = JSON.parse(text() ?? "{}"); } catch (e) { legacy = {}; }
            root.userTree = Layers.diffFromSystem(root.systemTree, legacy, root.runtimeMarkerDefaults());
            const nextText = JSON.stringify(root.userTree);
            root.pendingUserWrite = nextText;
            userView.setText(nextText);
            root.applyLayers();
        }
        onLoadFailed: {
            if (!root.needMigration) return;
            root.needMigration = false;
            root.userTree = {};
            root.applyLayers();
        }
    }

    // Compatibility mirror: scripts and tools that still read the legacy
    // config.json path see the fully merged config.
    FileView {
        id: legacyOutView
        path: Directories.legacyConfigPath
        blockWrites: true
    }

    FileView {
        id: mergedView
        path: Directories.mergedConfigPath
        watchChanges: true
        blockWrites: root.blockWrites
        onFileChanged: fileReloadTimer.restart()
        onAdapterUpdated: {
            if (!root.applyingLayers && !root.blockWrites && root.mergedApplied)
                fileWriteTimer.restart();
        }
        onLoaded: {
            root.applyingLayers = false;
            // Only a load that follows a completed layer apply reflects the
            // merged tree. The first load of the persisted merged.json
            // happens before the system and user files are merged, so it
            // must not arm user-file writes; neither may a load that races
            // the reload this apply just queued.
            const wasMergedApplied = root.mergedApplied;
            root.mergedApplied = root.layersInitialised
                && !applyTimer.running && !mergedReloadTimer.running;
            // `ready` means the adapter holds the merged system+user tree,
            // not merely that a file was read. Consumers read Config.options
            // once when ready flips (HyprlandConfig applies the compositor,
            // Brightness configures the keyboard backlight, ...). Publishing
            // the persisted file before the merge let them latch system
            // defaults that a later user layer never re-applied.
            // `ready` is published once (when the merged tree is first
            // applied) and never cleared again in this engine: clearing it
            // mid-cycle unloads every panel gated on it. A load racing a
            // pending apply leaves ready latched while the pending
            // mergedReloadTimer reload settles mergedApplied/revision.
            // Order matters: ready=true BEFORE revision++ (signals are
            // synchronous; revision consumers guard on Config.ready).
            if (root.mergedApplied) {
                // Verify no user override was clobbered by a racing/stale
                // merged.json load before publishing the revision signal.
                if (root.reapplyUserOverrides(false)) return;
                root.ready = true;
                if (!wasMergedApplied) root.revision++;
            }
        }
        onLoadFailed: error => {
            if (error == FileViewError.FileNotFound)
                root.applyLayers();
        }

        JsonAdapter {
            id: configOptionsJsonAdapter

            property string panelFamily: "ii" // "ii", "waffle"

            // Whole keybind overlay, migrated from the legacy JSON file.
            property JsonObject keybinds: JsonObject {
                property var overrides: ({})
                property var adds: []
                property var disabled: []
                property var seriesOverrides: ({})
            }

            property JsonObject hotspot: JsonObject {
                property string ssid: "archpc-ap"
                property string passphrase: "aic8800ap" // 9 chars, satisfies hostapd's 8..63
                property int channel: 0 // 0 = follow the STA channel (fallback 6)
                property bool notifyClientChanges: true // notify when an AP client connects or disconnects
            }

            property JsonObject policies: JsonObject {
                property int ai: 1 // 0: No | 1: Yes | 2: Local
                property int weeb: 1 // 0: No | 1: Open | 2: Closet
            }

            property JsonObject ai: JsonObject {
                property string systemPrompt: "## Style\n- Use casual tone, don't be formal!\n- Always be brief and to the point, unless asked otherwise\n- Don't repeat the user's question\n- Be approachable: Avoid using overly complicated, domain-specific terms and provide analogies when asked to explain a concept\n\n## Context (ignore when irrelevant)\n- You are a helpful and inspiring sidebar assistant on a {DISTRO} Linux system\n- Desktop environment: {DE}\n- Current date & time: {DATETIME}\n- Focused app: {WINDOWCLASS}\n\n## Presentation\n- Use Markdown features in your response: \n  - **Bold** text to **highlight keywords** in your response\n  - **Split long information into small sections** with h2 headers and a relevant emoji at the start of it (for example `## 🐧 Linux`). Bullet points are preferred over long paragraphs, unless you're offering writing support or instructed otherwise by the user.\n- Asked to compare different options? You should firstly use a table to compare the main aspects, then elaborate or include relevant comments from online forums *after* the table. Make sure to provide a final recommendation for the user's use case!\n- Use LaTeX formatting for mathematical and scientific notations whenever appropriate. Enclose all LaTeX '$$' delimiters. NEVER generate LaTeX code in a latex block unless the user explicitly asks for it. DO NOT use LaTeX for regular documents (resumes, letters, essays, CVs, etc.).\n\nThanks!\n"
                property string tool: "functions" // search, functions, or none
                property int ollamaNumCtx: 32768
                property string vllmEndpoint: "http://localhost:8000"
                property string ollamaEndpoint: "http://localhost:11434"
                property string lmStudioEndpoint: "http://localhost:1234"
                property string defaultProvider: "auto" // auto, gemini, mistral, ollama, lmstudio, vllm
                property list<var> extraModels: [
                    {
                        "api_format": "openai", // Most of the time you want "openai". Use "gemini" for Google's models
                        "description": "This is a custom model. Edit the config to add more! | Anyway, this is DeepSeek R1 Distill LLaMA 70B",
                        "endpoint": "https://openrouter.ai/api/v1/chat/completions",
                        "homepage": "https://openrouter.ai/deepseek/deepseek-r1-distill-llama-70b:free", // Not mandatory
                        "icon": "spark-symbolic", // Not mandatory
                        "key_get_link": "https://openrouter.ai/settings/keys", // Not mandatory
                        "key_id": "openrouter",
                        "model": "deepseek/deepseek-r1-distill-llama-70b:free",
                        "name": "Custom: DS R1 Dstl. LLaMA 70B",
                        "requires_key": true
                    }
                ]
            }

            property JsonObject stt: JsonObject {
                property bool enabled: false
                property string engine: "parakeet" // parakeet (T3 Code default), faster-whisper
                property string model: "base" // tiny, base, small, medium, large-v3 (faster-whisper)
                property string parakeetModelPath: "" // optional override; empty uses T3 Code's downloaded model
                property string vadModelPath: "" // optional override; empty uses T3 Code's downloaded Silero VAD
                property string language: "auto" // auto or an ISO 639-1 code
                property string device: "auto" // inference device: auto, vulkan, cuda, cpu
                property string computeType: "int8" // int8, float16 (faster-whisper)
                property string source: "" // Pipewire node name; empty uses the default source
                property int maxSeconds: 120 // auto-stop safety net
                property string output: "both" // type, clipboard, both or chat
                property bool streaming: true // type each phrase while speaking
            }

            property JsonObject voiceAssistant: JsonObject {
                property bool enabled: true
                property int windowWidth: 420
                property int windowHeight: 520
                property bool autoStop: true // send the phrase after a pause, Android-style
                property int autoStopPauseMs: 1200 // pause after the last phrase before sending
            }

            property JsonObject appearance: JsonObject {
                property string uiBackground: "themed"
                property bool extraBackgroundTint: true
                property int fakeScreenRounding: 2 // 0: None | 1: Always | 2: When not fullscreen
                property JsonObject icons: JsonObject {
                    property string theme: "Tela"
                    property bool followScheme: true
                    property bool dynamicColor: true
                    property bool preventBreezeOverride: true
                    property int keepGenerated: 6
                    property string lightVariant: "" // Optional explicit override, empty = auto
                    property string darkVariant: ""
                }
                property JsonObject fonts: JsonObject {
                    property string main: "Google Sans Flex"
                    property string numbers: "Google Sans Flex"
                    property string title: "Google Sans Flex"
                    property string iconNerd: "JetBrains Mono NF"
                    property string monospace: "JetBrains Mono NF"
                    property string reading: "Readex Pro"
                    property string expressive: "Space Grotesk"
                }
                property JsonObject transparency: JsonObject {
                    property bool enable: true
                    property bool automatic: true
                    property real backgroundTransparency: 0.11
                    property real contentTransparency: 0.57
                }
                property JsonObject wallpaperTheming: JsonObject {
                    property bool enableAppsAndShell: true
                    property bool enableQtApps: true
                    property bool lockKonsoleColors: true
                    property bool enableTerminal: true
                    property JsonObject terminalGenerationProps: JsonObject {
                        property real harmony: 0.6
                        property real harmonizeThreshold: 100
                        property real termFgBoost: 0.35
                        property bool forceDarkMode: false
                    }
                }
                // App window theming: push the Material You palette to external
                // GTK/Qt apps so their windows follow the shell's light/dark mode.
                property JsonObject appTheming: JsonObject {
                    property bool enable: true
                    property bool gtk: true
                    property bool qt: true
                    // Take over Kvantum's active theme + qt6ct palette. Without
                    // this, Qt apps ignore the palette when QT_STYLE_OVERRIDE=breeze.
                    property bool manageQtStyle: true
                    property JsonObject perApp: JsonObject {
                        property bool thunar: true // GTK3 reference app
                        property bool dolphin: true // Qt/KDE reference app
                    }
                    property bool refreshRunningApps: true
                    // Qt Quick/Kirigami apps (KDE Connect) need the generated
                    // qtquickcontrols2.conf plus its env vars to follow the
                    // shell's light/dark mode instead of defaulting to Light.
                    property bool qtQuick: true
                    // Re-detect installed theme families on apply/install only;
                    // wallpaper switches must never install packages.
                    property bool provision: true
                    // "auto" picks the best available family. A concrete value
                    // pins a family (adw-gtk3, Colloid) when more than one fits.
                    property string preferredFamily: "auto"
                }
                property JsonObject palette: JsonObject {
                    property string type: "auto" // Allowed: auto, scheme-content, scheme-expressive, scheme-fidelity, scheme-fruit-salad, scheme-monochrome, scheme-neutral, scheme-rainbow, scheme-rose-water
                    property string accentColor: ""
                    property string namedScheme: "" // "" = from wallpaper. Allowed: any file name in scripts/colors/schemes (gruvbox)
                    property string namedSchemePrimary: ""
                    property string namedSchemeSecondary: ""
                }
                // Material You components that must not be recoloured by matugen.
                property list<string> matugenDisabled: []
            }

            property JsonObject audio: JsonObject {
                // Values in %
                property JsonObject protection: JsonObject {
                    // Prevent sudden bangs
                    property bool enable: false
                    property real maxAllowedIncrease: 10
                    property real maxAllowed: 99
                }
            }

            property JsonObject profile: JsonObject {
                property string avatarPath: ""
                property string avatarPicture: ""
                // Avatars removed from the pickers. Recorded, not deleted:
                // the files stay on disk and can be restored from the UI.
                property list<string> hiddenAvatars: []
                property string descriptionText: "::distro::"
                property string displayName: ""
                property bool onlinePresets: false
                property bool uploadGuideSeen: false

            }

            property JsonObject hyprland: JsonObject {
                property JsonObject animations: JsonObject {
                    property string animation: "normal"
                    property bool enable: true
                }
                property JsonObject autostartApps: JsonObject {
                    property bool enable: false
                    property list<var> apps: []
                }
                property JsonObject decoration: JsonObject {
                    property int rounding: 22
                    property real activeOpacity: 1.0
                    property real inactiveOpacity: 0.9
                    property JsonObject blur: JsonObject {
                        property bool enabled: true
                        property int size: 1
                        property int passes: 3
                        // Keep the compositor blur on the shell's own windows
                        // and off for every other toplevel. Applied by
                        // services/NativeBlur.qml, not by a Hyprland option.
                        property bool nativeOnly: false
                    }
                }
                property JsonObject general: JsonObject {
                    property int borderSize: 1
                    property int gapsIn: 2
                    property int gapsOut: 5
                    property string layout: "dwindle"
                    // Window border colors. Disabled by default so the colors
                    // generated by matugen in hyprland/colors.lua keep applying.
                    property JsonObject borderColor: JsonObject {
                        property bool enable: false
                        // Palette roles, resolved by Appearance.getColorFromName()
                        property string activeRole: "layer0Border"
                        property string inactiveRole: "layer0Border"
                        property real activeOpacity: 0.47
                        property real inactiveOpacity: 0.2
                    }
                }
                property JsonObject idle: JsonObject {
                    property int lock: 300
                    property int screenOff: 600
                    property int suspend: 10800
                }
                // Tiling vs stacking window mode. "stacking" floats every
                // window so they overlap like a classic stacking WM; "tiling"
                // is the normal dwindle/master/scrolling behaviour.
                // appRules overrides the mode per app: { class, title, mode,
                // disableOpacity, pin, enabled }. mode is "stacking" (always
                // float), "tiling" (always tile) or "span" (always float,
                // stretched over the bounding box of every enabled monitor;
                // fullscreen requests are ignored). disableOpacity ignores the
                // global opacity, pin keeps the window "Always On Top"
                // (Super + P); both are independent of the mode and of each
                // other. enabled: false keeps the rule saved but inactive;
                // a rule without the field is enabled.
                property JsonObject windowMode: JsonObject {
                    property string mode: "tiling"
                    property list<var> appRules: []
                }
                property JsonObject input: JsonObject {
                    property string kbLayout: "us"
                    property bool numlock: true
                    property int repeatDelay: 250
                    property int repeatRate: 35
                    property int followMouse: 1
                    property JsonObject touchpad: JsonObject {
                        property bool naturalScroll: false
                        property bool disableWhileTyping: true
                        property bool clickfingerBehavior: false
                        property real scrollFactor: 0.7
                    }
                }
                property JsonObject misc: JsonObject {
                    property bool focusOnActivate: false
                }
                // Mirror of the live compositor options managed by services/HyprlandOptions.qml.
                // Each entry is { "key": "<hyprland option key>", "value": <scalar> }.
                property list<var> hyprOptions: []
            }

            property JsonObject apps: JsonObject {
                // The Plasma KCMs are not installed on this machine, so every
                // launcher points at an application that actually exists.
                property string bluetooth: "blueman-manager"
                property string changePassword: "kitty -1 --hold=yes fish -i -c 'passwd'"
                property string network: "nm-connection-editor"
                property string manageUser: "kitty -1 --hold=yes fish -i -c 'passwd'"
                property string networkEthernet: "nm-connection-editor"
                property string taskManager: "missioncenter"
                property string terminal: "kitty -1" // This is only for shell actions
                property string update: "kitty -1 --hold=yes fish -i -c 'pkexec pacman -Syu'"
                property string volumeMixer: `~/.config/hypr/hyprland/scripts/launch_first_available.sh "pavucontrol-qt" "pavucontrol"`
            }

            property JsonObject settings: JsonObject {
                property string style: "default" // default - minimal - dashboard - categories
                property string sidebarDensity: "default" // default - compact
                property real borderSize: 1
                property real animationSpeed: 1
                property string borderColor: "layer0Border"
                property list<string> collapsedSections: []
            }

            property JsonObject background: JsonObject {
                property string lockWall: ""
                property bool widgetsLocked: false
                property JsonObject collage: JsonObject {
                    property bool enable: false
                    property int gap: 30
                    property int margin: 30
                    property int radius: 30
                    property int primaryId: 1
                    property int nextId: 2
                    property string tree: "{\"t\":\"leaf\",\"id\":1,\"img\":\"\"}"
                }
                property bool showGrid: true
                property bool showBlur: false
                property real blurRadius: 32
                property string splitRatio: "100" // 25 50 100
                property string splitSide: "left"
                property bool showSnapLines: true
                property JsonObject widgets: JsonObject {
                    property bool blurWidgets: false
                    property real blurRadius: 32
                    property JsonObject glass: JsonObject {
                        property bool enable: false
                        property string tint: "transparent"
                        property real tintStrength: 0.3
                        property real rimWidth: 16
                        property real pull: 26
                        property real split: 0.06
                        property real haze: 3
                        property real vividness: 1.3
                        property real sheen: 0.55
                    }
                    property bool shadow: true
                    property list<string> menuHidden: []
                    property JsonObject clock: JsonObject {
                        property bool enable: true
                        property bool showOnlyWhenLocked: false
                        property string placementStrategy: "leastBusy" // "free", "leastBusy", "mostBusy"
                        property real x: 100
                        property real y: 100
                        property real z: 0
                        property string style: "cookie"        // Options: "cookie", "digital", "daily", "pixel"
                        property string color: ""
                        property string styleLocked: "cookie"  // Options: "cookie", "digital", "daily", "pixel"
                        property JsonObject cookie: JsonObject {
                            property bool aiStyling: false
                            property int sides: 14
                            property string dialNumberStyle: "full"   // Options: "dots" , "numbers", "full" , "none"
                            property string hourHandStyle: "fill"     // Options: "classic", "fill", "hollow", "hide"
                            property string minuteHandStyle: "medium" // Options "classic", "thin", "medium", "bold", "hide"
                            property string secondHandStyle: "dot"    // Options: "dot", "line", "classic", "hide"
                            property string dateStyle: "bubble"       // Options: "border", "rect", "bubble" , "hide"
                            property bool timeIndicators: true
                            property bool hourMarks: false
                            property bool constantlyRotate: false
                            property bool useSineCookie: false
                        }
                        property JsonObject digital: JsonObject {
                            property bool adaptiveAlignment: true
                            property bool showDate: true
                            property bool animateChange: true
                            property bool vertical: false
                            property JsonObject font: JsonObject {
                                property string family: "Google Sans Flex"
                                property real weight: 350
                                property real width: 100
                                property real size: 90
                                property real roundness: 0
                            }
                        }
                        property JsonObject daily: JsonObject {
                            property string variant: "badge" // Options: "badge", "morning", "script", "bold"
                        }
                        property JsonObject pixel: JsonObject {
                            property string orientation: "vertical"
                        }
                        property JsonObject quote: JsonObject {
                            property bool enable: false
                            property string text: ""
                            property bool followClock: false
                        }
                    }
                    property JsonObject weather: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free" // "free", "leastBusy", "mostBusy"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string sizeMode: "1x3"
                    }

                    property JsonObject calendar: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free" // "free", "leastBusy", "mostBusy"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string sizeMode: "2x2"
                    }
                    property JsonObject worldClock: JsonObject {
                        property bool enable: false
                        property list<string> timezones: ["Australia/Sydney", "Asia/Tokyo", "Europe/London", "America/New_York"]
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string sizeMode: "2x2"
                        property bool vertical: false
                        property int clockCount: 4 
                    }

                    property JsonObject notes: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                    }

                    property JsonObject todo: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                    }

                    property JsonObject userCard: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string sizeMode: "1x2" 
                    }

                    property JsonObject images: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                    }

                    property JsonObject visualizer: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 0
                        property real y: 0
                        property real z: -1000
                        property string style: "bars" // "bars", "mirror", "aurora", "ring", "dots"
                        property string colorSource: "theme" // "theme", "cover"
                        property real sensitivity: 1
                        property int height: 260 // mirror, aurora and dots
                        property int ringSize: 380
                    }

                    property JsonObject customImage: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string path: ""
                        property string shape: "Cookie4Sided"
                        property real size: 200
                    }

                    property JsonObject imageCard: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string path: ""
                        property string sizeMode: "1x2"
                    }

                    property JsonObject sticker: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property string path: ""
                        property real size: 200
                        property real rotation: 0
                        property string outlineColor: "#ffffff" //dont work =(
                        property real outlineWidth: 8
                    }

                    property JsonObject resources: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property bool vertical: false
                    }

                    property JsonObject timers: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 100
                        property real z: 0
                        property bool vertical: false
                    }

                    property JsonObject media: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free" // "free", "leastBusy", "mostBusy"
                        property real x: 800
                        property real y: 500
                        property real z: 0
                        property string sizeMode: "1x3" 
                    }

                    property JsonObject customText: JsonObject {
                        property bool enable: false
                        property string placementStrategy: "free"
                        property real x: 400
                        property real y: 300
                        property real z: 0
                        property string content: "Hello world"
                        property string fontFamily: "Caveat"
                        property int fontSize: 72
                        property string color: "" // "" = automatic, otherwise an Appearance color name
                        property string alignment: "center" // "left", "center", "right"
                        property bool shadow: true
                    }
                }
                property JsonObject liveWallpaper: JsonObject {
                    property bool pauseOnBattery: false // Pause as soon as the charger is out
                    property real pauseBelowPercent: 0 // Or only under this charge, 0 to ignore
                }
                property JsonObject vnc: JsonObject {
                    // While a VNC client is connected, hide the desktop image,
                    // pause the video, and suppress the centered and lock
                    // wallpapers. Controlled from Settings -> VNC -> Behaviour.
                    property bool disableWallpaper: true
                }
                property list<string> screenList: [] 
                property string wallpaperPath: ""
                // Play the clip through the external mpvpaper supervisor by
                // default: the shell keeps the poster and the player owns the
                // decode, which keeps the QML main thread and the iGPU free
                // for UI work. Set true to decode the clip inside the shell
                // (WallpaperMedia) when a single shared video surface matters
                // more than responsiveness.
                property bool inShellVideo: false
                property bool centeredWallpaper: false
                property string centeredWallpaperShape: "Cookie7Sided"
                property int centeredWallpaperSize: 400
                property string centeredWallpaperColor: "primaryContainer"
                property bool centeredWallpaperOnlyWhenLocked: false
                property bool centeredWallpaperShapeCycle: true
                property string centeredWallpaperImage: ""
                property string wallpaperAnimation: "magic"
                property bool enableWallpaperPreview: false
                property string thumbnailPath: ""
                property bool hideWhenFullscreen: true
            }

            property JsonObject bar: JsonObject {
                property JsonObject autoHide: JsonObject {
                    property bool enable: false
                    property int hoverRegionWidth: 2
                    property bool pushWindows: false
                    property JsonObject showWhenPressingSuper: JsonObject {
                        property bool enable: true
                        property int delay: 140
                    }
                }
                property bool showFrame: false
                property real frameThickness: 4
                property string frameColor: "black"
                property bool followFrameColor: false
                property bool centerOnlyReserveFrame: false
                property bool bottom: false // Instead of top
                property int cornerStyle: 0 // 0: Hug | 1: Float | 2: Plain rectangle | 3: M3 | 4: M3 Hug | 5: Panel | 6: Split Hug
                property string groupColor: "layer1"
                property string borderless: "pills"
                property list<var> widgetStyles: []
                property bool showBackground: true
                property bool verbose: true
                property bool vertical: false
                property JsonObject resources: JsonObject {
                    property string style: "filled"
                    property bool showValue: false
                    property bool alwaysShowSwap: false
                    property bool alwaysShowZram: false
                    property bool alwaysShowCpu: true
                    property bool alwaysShowCpuTemp: false
                    property bool alwaysShowGpu: true
                    property bool alwaysShowDisk: false
                    property bool alwaysShowRam: true
                    property int memoryWarningThreshold: 95
                    property int swapWarningThreshold: 85
                    property int zramWarningThreshold: 85
                    property int cpuWarningThreshold: 90
                    property int gpuWarningThreshold: 90
                }

                property JsonObject aiUsage: JsonObject {
                    property bool claudeEnabled: true
                    property bool codexEnabled: true
                    property int tokenLimit: 1000000
                    property int updateInterval: 60
                }
                // Legacy schema kept only so existing user config files still load; carries no behaviour.
                property JsonObject dynamicIsland: JsonObject {
                    property string visualizerStyle: "dots" // "dots", "wave", "none"
                    property bool showMediaControls: false
                    property string leftWidget: "none"
                    property string rightWidget: "none"
                    property string idleContent: "auto" // "auto", "clock", "weather"
                    property bool suppressNotificationPopup: true
                    property bool expandedIsland: true
                    property list<string> expandedProviders: ["recording", "media", "audio", "song", "stt", "clipboard", "battery", "timer"]
                }
                property JsonObject divider: JsonObject {
                    property string style: "rect" // rect - dot - space
                    property int spacing: 20
                }

                property JsonObject layouts: JsonObject {
                    property list<string> leftLayout: ["launcherButton", "workspaces", "activeWindow", "windowControls"]
                    property list<string> middleLayout: ["clockWidget"]
                    property list<string> rightLayout: ["sysTray", "utilButtons", "systemIcons", "powerButton"]
                }
                
                property list<string> screenList: [] // List of names, like "eDP-1", find out with 'hyprctl monitors' command
                property JsonObject battery: JsonObject {
                    property string style: "bar"
                    property bool showPercentage: true
                    property bool showCharging: true
                }
                property JsonObject utilButtons: JsonObject {
                    property bool showScreenSnip: true
                    property bool showColorPicker: true
                    property bool showMicToggle: false
                    property bool showKeyboardToggle: false
                    property bool showWallpaperToggle: true
                    property bool showDarkModeToggle: false
                    property bool showPerformanceProfileToggle: false
                    property bool showWinterToggle: true
                    property bool showScreenRecord: false
                    property bool showSttToggle: false
                    property bool showVoiceAssistantToggle: true
                }

                property JsonObject workspaces: JsonObject {
                    property bool monochromeIcons: true
                    property int shown: 10
                    property bool showAppIcons: false
                    property string indicatorStyle: "dot" // "dot" or "icon"
                    property string style: "default" // "default", "gnome", "dots", "ticks"
                    property bool alwaysShowNumbers: true
                    property list<string> numberMap: ["1", "2"] // Characters to show instead of numbers on workspace indicator
                    property bool useNerdFont: false
                }
                property JsonObject weather: JsonObject {
                    property bool enableGPS: true // gps based location
                    property string city: "" // When 'enableGPS' is false
                    property bool useUSCS: false // Instead of metric (SI) units
                    property int fetchInterval: 10 // minutes
                }
                property JsonObject indicators: JsonObject {
                    property JsonObject notifications: JsonObject {
                        property bool showUnreadCount: false
                    }
                    property JsonObject hotspot: JsonObject {
                        property bool showClientCount: true // AP connected-client badge in the bar
                    }
                }
                property JsonObject tooltips: JsonObject {
                    property bool enable: true
                    property bool clickToShow: false
                    property string style: "default"
                }
                property JsonObject media: JsonObject {
                    property string preferredPlayer: ""
                    property bool alwaysVisible: false
                    property bool onlyTitle: false
                    property int maxWidth: 280
                    property int minWidth: 100
                }
            }

            property JsonObject battery: JsonObject {
                property int low: 20
                property int critical: 5
                property int full: 101
                property bool automaticSuspend: true
                property int suspend: 3
                property int peripheralLow: 20
                property int peripheralCritical: 5
                property bool peripheralNotify: true
            }

            property JsonObject calendar: JsonObject {
                property string locale: "en-GB"
            }

            property JsonObject cheatsheet: JsonObject {
                property string superKey: ""
                property bool useMacSymbol: false
                property bool splitButtons: false
                property bool useMouseSymbol: false
                property bool useFnSymbol: false
                property JsonObject fontSize: JsonObject {
                    property int key: 0 // 0 = auto
                    property int comment: 0 // 0 = auto
                }
            }

            property JsonObject conflictKiller: JsonObject {
                property bool autoKillNotificationDaemons: false
                property bool autoKillTrays: false
            }

            property JsonObject crosshair: JsonObject {
                // Valorant crosshair format. Use https://www.vcrdb.net/builder
                property string code: "0;P;d;1;0l;10;0o;2;1b;0"
            }

            property JsonObject dock: JsonObject {
                property bool enable: false
                property bool showBackground: true
                property string style: "float" // float | hug
                property string position: "bottom" // bottom | left | right
                property bool showBorder: true
                property real borderWidth: 1
                property string borderColor: "layer0Border"
                property string backgroundColor: "layer0"
                property real radius: 23
                property bool followFrameColor: false
                property bool showPreviews: true
                property bool showTooltips: true // App name on hover; shown in the preview header when previews open
                property bool scrollToCycleWindows: false // Scroll on an app icon to focus its next/previous window
                property real iconSize: 33
                property real iconSpacing: 0
                property bool showPinButton: true
                property bool showAppsButton: true
                property bool showMedia: true
                property bool monochromeIcons: true
                property real height: 60
                property real magnification: 1.2
                property bool magnify: false
                property real hoverRegionHeight: 2
                property bool pinnedOnStartup: false
                property bool hoverToReveal: true // When false, only reveals on empty workspace
                property list<string> pinnedApps: [ // IDs of pinned entries
                    "org.kde.dolphin", "kitty",]
                property list<string> ignoredAppRegexes: []
            }

            property JsonObject interactions: JsonObject {
                // Percent per wheel notch shared by brightness, keyboard
                // backlight and volume value scrolling.
                property real valueScrollStep: 5
                property JsonObject scrolling: JsonObject {
                    property bool fasterTouchpadScroll: true // Apply shared touchpad sensitivity to scrollable views

                    // Both values multiply direct pixel movement and the angle fallback.
                    property real touchpadSensitivity: 3.5
                    property real touchpadScrollFactor: 1.0
                    // Legacy factors > 10 are divided by 450 to preserve relative
                    // preferences and per-list ratios, not the old absolute speed.

                    // Legacy fling/bounce options retained for config compatibility;
                    // direct touchpad tracking no longer adds inertia after release.
                    property real flingFriction: 0.002
                    property real flingStopThreshold: 0.01
                    property real bounceDamping: 0.3

                    // Legacy mouse options retained for config compatibility only.
                    // Native Qt scrolling does not use these or per-list boosts.
                    property int wheelScrollAmount: 100
                    property int wheelDurationMin: 200
                    property int wheelDurationMax: 400
                    property int mouseScrollDeltaThreshold: 120
                    property real mouseScrollFactor: 1.0
                }
                property JsonObject deadPixelWorkaround: JsonObject { // Hyprland leaves out 1 pixel on the right for interactions
                    property bool enable: false
                }
            }

            property JsonObject language: JsonObject {
                property string ui: "auto" // UI language. "auto" for system locale, or specific language code like "zh_CN", "en_US"
                property JsonObject translator: JsonObject {
                    property string engine: "auto" // Run `trans -list-engines` for available engines. auto should use google
                    property string targetLanguage: "auto" // Run `trans -list-all` for available languages
                    property string sourceLanguage: "auto"
                }
            }

            property JsonObject launcher: JsonObject {
                property list<string> pinnedApps: [ "org.kde.dolphin", "kitty", "cmake-gui"]
            }

            property JsonObject light: JsonObject {
                property JsonObject night: JsonObject {
                    property bool automatic: true
                    property string from: "19:00" // Format: "HH:mm", 24-hour time
                    property string to: "06:30"   // Format: "HH:mm", 24-hour time
                    property int colorTemperature: 5000
                }
                property JsonObject antiFlashbang: JsonObject {
                    property bool enable: false
                }
                // Keyboard backlight colour, stored as hex because kbd-color
                // takes channels. followWallpaper takes it from
                // Appearance.colPrimary instead, which matugen already derives
                // from the wallpaper. Brightness.kbMonitor applies both.
                property JsonObject keyboardColor: JsonObject {
                    property bool followWallpaper: false
                    property string color: "#ffffff"
                    // Which of Appearance.colors to follow. All of these are
                    // rewritten by MaterialThemeLoader alongside every other
                    // dynamic surface, so following one of them keeps the
                    // keyboard on the same mechanism as the rest of the shell.
                    // "primaryActive" is the default because plain primary is a
                    // pale tone meant for a UI surface and reads as washed out
                    // on a keyboard.
                    property string role: "primaryActive"
                }
            }

            property JsonObject lock: JsonObject {
                property bool useHyprlock: false
                property bool launchOnStartup: false
                property bool showWidgets: false
                property bool showMedia: true
                property bool showToolbars: true
                property bool showSwitchUser: true
                property bool showAllAccounts: false
                property JsonObject blur: JsonObject {
                    property bool enable: true
                    property real radius: 100
                    property real extraZoom: 1.1
                    property int size: 20
                }
                property bool centerClock: true
                property bool showLockedText: true
                property JsonObject security: JsonObject {
                    property bool unlockKeyring: true
                    property bool requirePasswordToPower: false
                    property bool phoneUnlock: true
                    property bool phoneProximity: false
                    property bool phoneHandsFree: false
                    property bool phoneAwayLock: false
                    property int phoneAwayDelay: 10
                    property int phoneLossDelay: 20
                    property JsonObject pin: JsonObject {
                        property bool enabled: false
                    }
                }
                property bool materialShapeChars: true
            }

            property JsonObject media: JsonObject {
                // Attempt to remove dupes (the aggregator playerctl one and browsers' native ones when there's plasma browser integration)
                property bool filterDuplicatePlayers: true
            }

            property JsonObject polkit: JsonObject {
                property bool pinForLowRisk: false
            }

            property JsonObject networking: JsonObject {
                property string userAgent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36"
            }

            property JsonObject notifications: JsonObject {
                property int timeout: 7000
                property string position: "top_right"
            }

            property JsonObject osd: JsonObject {
                property int timeout: 1000
            }

            property JsonObject osk: JsonObject {
                property string layout: "qwerty_full"
                property bool pinnedOnStartup: false
            }

            property JsonObject overlay: JsonObject {
                property bool openingZoomAnimation: true
                property bool darkenScreen: true
                // PowerToys-style ripple on every left/right click. The two
                // defaults are deliberately different hues (green/blue) with
                // alpha, like PowerToys Mouse Highlighter.
                property bool mouseClickRipple: false
                property string mouseClickRipplePrimaryColor: "#A6BFFF00"
                property string mouseClickRippleSecondaryColor: "#A600BFFF"
                property string mouseClickRippleFinger3Color: "#A6FFD600"
                property string mouseClickRippleFinger4Color: "#A6FF6BD5"
                property string mouseClickRippleFinger5Color: "#A6B388FF"
                property real clickthroughOpacity: 0.8
                property JsonObject floatingImage: JsonObject {
                    property string imageSource: "https://media.tenor.com/H5U5bJzj3oAAAAAi/kukuru.gif"
                    property real scale: 0.5
                }
            }

            property JsonObject overview: JsonObject {
                property bool enable: true
                property string style: "default"
                property real scale: 0.18 // Relative to screen size
                property real rows: 2
                property real columns: 5
                property bool orderRightLeft: false
                property bool orderBottomUp: false
                property bool centerIcons: true
            }

            property JsonObject windowSwitcher: JsonObject {
                property bool enable: true
                property int cardWidth: 400 // Width of the focused card in px
                // workspace: current workspace first; monitor: all windows on
                // the focused monitor; all: every mapped window on every
                // monitor (default).
                property string scope: "all"
                // Widen the scope when the chosen one has fewer than two
                // windows, instead of making Alt+Tab do nothing.
                property bool fallback: true
                // list: the coverflow deck; grid: every window as a tile.
                property string viewMode: "list"
                // 0 = pick a square-ish grid from the window count.
                property int gridColumns: 0
                // monitor: only this monitor's workspace range (1-10 on the
                // first monitor, 11-20 on the second); all: every workspace.
                property string workspaceScope: "monitor"
                // How many workspace ids each monitor owns.
                property int workspacesPerMonitor: 10
            }

            // Overview Windows: an Alt+Tab-style deck narrowed to windows that
            // share the focused window's class name. Keys live in the frozen
            // keybind catalog so they stay rebindable in Settings → Keyboard.
            property JsonObject overviewWindows: JsonObject {
                property bool enable: true
            }

            property JsonObject regionSelector: JsonObject {
                property JsonObject targetRegions: JsonObject {
                    property bool windows: true
                    property bool layers: false
                    property bool content: true
                    property bool showLabel: false
                    property real opacity: 0.3
                    property real contentRegionOpacity: 0.8
                    property int selectionPadding: 5
                }
                property JsonObject rect: JsonObject {
                    property bool showAimLines: true
                }
                property JsonObject circle: JsonObject {
                    property int strokeWidth: 6
                    property int padding: 10
                }
                property JsonObject annotation: JsonObject {
                    // native: the in-shell annotation editor (end4-pC).
                    // satty / swappy: external annotation apps.
                    property string backend: "native"
                    property bool useSatty: false // legacy; backend wins when set
                }
            }

            property JsonObject screenshotEditor: JsonObject {
                property string defaultTool: "pen"
                property int brushSize: 4
                property int maxHistory: 200
                property int recentColorLimit: 8
            }

            property JsonObject resources: JsonObject {
                property int updateInterval: 3000
                property int historyLength: 60
            }

            property JsonObject tray: JsonObject {
                property bool monochromeIcons: true
                property bool showItemId: false
                property bool invertPinnedItems: true // Makes the below a whitelist for the tray and blacklist for the pinned area
                property list<var> pinnedItems: [ "Fcitx" ]
                property bool filterPassive: true
            }

            property JsonObject musicRecognition: JsonObject {
                property int timeout: 16
                property int interval: 4
            }

            property JsonObject advancedPaste: JsonObject {
                property bool showAi: true // Offer the AI transform (falls back offline without an API key)
                property string defaultTransform: "plain" // Selected transform when the popup opens
                property string aiPrompt: "Rewrite this text clearly and concisely."
                property string pasteCommand: "ydotool key -d 1 29:1 47:1 47:0 29:0"
                property real pasteDelay: 0.08
                property bool ocrOpensPopup: true // Hand screen-snip OCR text to Advanced Paste
                property string ocrLanguages: "auto" // "auto" = all installed tesseract languages, or e.g. "rus+eng"
                property bool colorPickerOpensPopup: true // Offer HEX/RGB/HSL/CSS/Flutter after picking a color
            }

            property JsonObject imagePreview: JsonObject {
                property int maxWidth: 960
                property int maxHeight: 720
                property string filePickerCommand: "zenity --file-selection --title='Select an image' --file-filter='Images | *.png *.jpg *.jpeg *.gif *.bmp *.webp *.tiff'"
            }

            property JsonObject search: JsonObject {
                property bool enableCompletions: true
                property int nonAppResultDelay: 30 // This prevents lagging when typing
                property string engineBaseUrl: "https://www.google.com/search?q="
                property list<string> excludedSites: ["quora.com", "facebook.com"]
                property list<var> clipboardPins: []
                property bool clipboardPreviewPopup: true
                property bool sloppy: false // Uses levenshtein distance based scoring instead of fuzzy sort. Very weird.
                property JsonObject prefix: JsonObject {
                    property bool showDefaultActionsWithoutPrefix: true
                    property string action: "/"
                    property string app: ">"
                    property string clipboard: ";"
                    property string emojis: ":"
                    property string keybinds: "<"
                    property string symbols: "."
                    property string math: "="
                    property string shellCommand: "$"
                    property string webSearch: "?"
                }
                // Commands used by global search to open found paths and media.
                // Empty means the system MIME default (xdg-open).
                property JsonObject openWith: JsonObject {
                    property string folders: ""
                    property string files: ""
                    property string images: ""
                    property string video: ""
                    property string audio: ""
                }
                property JsonObject imageSearch: JsonObject {
                    property string imageSearchEngineBaseUrl: "https://lens.google.com/uploadbyurl?url="
                    property string openCommand: "" // Empty = xdg-open. e.g. "zen-browser --new-tab" or another browser
                    property bool useCircleSelection: false
                }
                property JsonObject tabs: JsonObject {
                    property string defaultCategory: "all"
                    property list<string> enabledCategories: ["apps", "links", "commands", "emojis", "clipboard", "folders", "media", "settings"]
                    property bool linksInAll: false
                    property JsonObject media: JsonObject {
                        property list<string> folders: []
                    }
                }
                property JsonObject omni: JsonObject {
                    property bool enableFileSearch: true
                    property bool enableBrowserHistory: true
                    property bool enableDirectUrl: true
                    property bool enableAiShortcuts: false // Opt-in: gpt / chatgpt / claude / ai prefixes
                    property bool enableSpotify: false // Opt-in: p <song> / q <song> prefixes + queue daemon
                }
            }

            property JsonObject sidebar: JsonObject {
                property list<string> sectionOrder: ["banner", "quickToggles", "sliders", "media", "notifications", "bottom"]
                property bool banner: true
                property bool bottomGroup: true
                property bool mediaPlayer: false
                property string bannerImage: ""
                property real bannerFocusX: 0.5
                property real bannerFocusY: 0.5
                property bool keepRightSidebarLoaded: true
                property string leftLastPage: "home"
                property bool leftRememberPage: true
                property JsonObject translator: JsonObject {
                    property bool enable: false
                    property int delay: 300 // Delay before sending request. Reduces (potential) rate limits and lag.
                }
                property JsonObject football: JsonObject {
                    property bool enable: false
                    property int legs: 4
                    property list<string> markets: ["result", "goals", "corners"]
                    property bool alerts: false
                    property string alertsScope: "parlay"
                    property bool goalSound: false
                    property string goalSoundPath: ""
                    property bool cornerSound: false
                    property string cornerSoundPath: ""
                    property int soundVolume: 100
                    property bool notify: true
                }
                property JsonObject media: JsonObject {
                    property bool enable: true
                    property bool artColors: false
                    property string artShape: "Oval"
                    property bool shapeArt: false
                    property bool blurredBackground: false
                }
                
                property JsonObject ai: JsonObject {
                    property bool textFadeIn: false
                }
                property JsonObject booru: JsonObject {
                    property int limit: 20
                    property JsonObject zerochan: JsonObject {
                        property string username: "[unset]"
                    }
                }
                property JsonObject cornerOpen: JsonObject {
                    property bool enable: true
                    property bool bottom: false
                    property bool valueScroll: true
                    property bool clickless: false
                    property int cornerRegionWidth: 250
                    property int cornerRegionHeight: 5
                    property string bottomLeftAction: "sidebarLeftOpen"
                    property string bottomRightAction: "sidebarRightOpen"
                    property bool visualize: false
                    property bool clicklessCornerEnd: true
                    property int clicklessCornerVerticalOffset: 1
                }

                property JsonObject quickToggles: JsonObject {
                    property string style: "android" // Options: classic, android
                    property JsonObject android: JsonObject {
                        property int columns: 5
                        property list<var> toggles: [
                            { "size": 2, "type": "network" },
                            { "size": 2, "type": "bluetooth"  },
                            { "size": 1, "type": "idleInhibitor" },
                            { "size": 1, "type": "mic" },
                            { "size": 2, "type": "audio" },
                            { "size": 2, "type": "nightLight" },
                            { "size": 1, "type": "liveWallpaper" },
                            { "size": 1, "type": "waydroid" }
                        ]
                    }
                    property JsonObject classic: JsonObject {
                        property list<string> toggles: ["network", "bluetooth", "hotspot", "nightLight", "liveWallpaper", "gameMode", "idleInhibitor", "easyEffects", "cloudflareWarp"]
                    }
                }

                property JsonObject quickSliders: JsonObject {
                    property bool enable: true
                    property bool showVolume: true
                    property bool showBrightness: true
                    property bool showKeyboardBrightness: false
                }
            }

            property JsonObject custom: JsonObject {
                property string distroIcon: "google-gemini-symbolic"
                property bool colorizeIcon: true
                property string iconColor: "onLayer0"
                property string iconsPath: ""
            }

            property JsonObject screenRecord: JsonObject {
                property string savePath: `${Directories.videos.replace("file://","")}/Screencasts` // strip "file://"
                property bool systemAudio: false
                property bool microphone: false
            }

            property JsonObject screenSnip: JsonObject {
                property string savePath: `${Directories.pictures.replace("file://","")}/Screenshots` // strip "file://"; leave empty in settings to only copy
            }

            property JsonObject sounds: JsonObject {
                property bool battery: false
                property bool pomodoro: false
                property string theme: "freedesktop"
            }

            property JsonObject time: JsonObject {
                // https://doc.qt.io/qt-6/qtime.html#toString
                property string format: "hh:mm"
                property int firstDayOfWeek: 0 // 0 = Monday, 6 = Sunday
                property bool showDate: true
                property string shortDateFormat: "dd/MM"
                property string dateWithYearFormat: "dd/MM/yyyy"
                property string dateFormat: "ddd, dd/MM"
                property JsonObject pomodoro: JsonObject {
                    property int breakTime: 300
                    property int cyclesBeforeLongBreak: 4
                    property int focus: 1500
                    property int longBreak: 900
                }
                property bool secondPrecision: false
            }

            property JsonObject updates: JsonObject {
                property bool enableCheck: true
                property int checkInterval: 120 // minutes
                property int adviseUpdateThreshold: 75 // packages
                property int stronglyAdviseUpdateThreshold: 200 // packages
            }
            
            property JsonObject wallpaperSelector: JsonObject {
                property bool useSystemFileDialog: false
                property bool showHomePath: true
                property string userPath: "" // This can be set to any path and it will show up as a quick access in the wallpaper selector"
                property string liveWallpapersPath: ""
                property bool showSearchbar: true
                property int columns: 4
                property bool closeAfterSelection: true
                property int changeInterval: 0 
                property string sortMode: "time"
                property string wallhavenApiKey: "" // fallback; keyring ("/wallhaven <key>") takes precedence
                property string wallhavenCategories: "111"
                property string wallhavenPurity: "100"
                property string wallhavenSorting: "relevance"
                property string wallhavenOrder: "desc"
                property string wallhavenRatios: ""
                property string wallhavenColors: ""
                property string wallhavenQuery: ""
                property string wallhavenTopRange: "1y"
            }

            property JsonObject windows: JsonObject {
                property bool showTitlebar: true // Client-side decoration for shell apps
                property bool centerTitle: true

                // Shell-drawn window controls (services/WindowControls.qml).
                // Native buttons are toolkit-side and disabled by default by
                // install.sh, so these live in the shell instead.
                property JsonObject controls: JsonObject {
                    property bool enable: true
                    // "overlay" follows the active window, "bar" is the
                    // fallback inside the bar's ActiveWindow widget, "off"
                    // disables the cluster entirely.
                    property string placement: "overlay"
                    property string reveal: "always" // visible by default; "hover" for a quieter bar
                    property int buttonSize: 36
                    // Rendered in this order in both placements.
                    property list<string> buttons: ["minimize", "maximize", "close", "type"]
                }
            }

            property JsonObject hacks: JsonObject {
                property int arbitraryRaceConditionDelay: 20 // milliseconds
            }

            property JsonObject workSafety: JsonObject {
                property JsonObject enable: JsonObject {
                    property bool wallpaper: false
                    property bool clipboard: false
                }
                property JsonObject triggerCondition: JsonObject {
                    property list<string> networkNameKeywords: ["airport", "cafe", "college", "company", "eduroam", "free", "guest", "public", "school", "university"]
                    property list<string> fileKeywords: ["anime", "booru", "ecchi", "hentai", "yande.re", "konachan", "breast", "nipples", "pussy", "nsfw", "spoiler", "girl"]
                    property list<string> linkKeywords: ["hentai", "sukebei", "hitomi.la", "rule34", "fanbox", "dlsite"]
                }
            }

            // Settings of the "waffle" panel family (Windows 11 style).
            property JsonObject waffles: JsonObject {
                property JsonObject tweaks: JsonObject {
                    property bool switchHandlePositionFix: true
                    property bool smootherMenuAnimations: true
                    property bool smootherSearchBar: true
                }
                property JsonObject bar: JsonObject {
                    property bool bottom: true
                    property bool leftAlignApps: false
                    property bool keyboardLayoutButton: true
                    property string keyboardLayouts: "us,ru"
                }
                property JsonObject actionCenter: JsonObject {
                    property list<string> toggles: ["network", "bluetooth", "easyEffects", "powerProfile", "idleInhibitor", "nightLight", "darkMode", "antiFlashbang", "cloudflareWarp", "mic", "musicRecognition", "notifications", "onScreenKeyboard", "gameMode", "screenSnip", "colorPicker"]
                }
                property JsonObject calendar: JsonObject {
                    property bool force2CharDayOfWeek: true
                }
            }
        }
    }
}
