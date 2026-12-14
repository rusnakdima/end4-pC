import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs.modules.common
import "modules/common/functions/ConfigLayers.js" as Layers

/**
 * The user config layer must survive a settings write, and a half-loaded
 * adapter must never be allowed to erase it.
 *
 * The harness runs with END4PC_CONFIG_ROOT pointing at a disposable tree
 * (see tests/run-shell-tests.sh), so these writes never reach the real
 * ~/.config/illogical-impulse/user-overrides.json. If that variable is not
 * set, the harness refuses to start for the same reason.
 */
TestCase {
    id: testCase
    name: "ConfigPersist"
    when: true

    property var reader: null
    property bool readerLoaded: false
    property string readerText: ""

    // Replaces the user file the way external writers do it (jq > tmp && mv):
    // the inode changes, so FileView's own watcher follows a dead inode.
    Process {
        id: atomicReplaceProc
        property string payload: ""
        property string target: ""
        property bool done: false
        command: ["bash", "-c",
            'tmp="$2.atomic-test"; printf %s "$1" > "$tmp" && mv "$tmp" "$2"',
            "_", atomicReplaceProc.payload, atomicReplaceProc.target]
        onExited: atomicReplaceProc.done = true
    }

    Component {
        id: readerComponent
        FileView {
            preload: true
            onLoaded: {
                testCase.readerText = text() ?? "";
                testCase.readerLoaded = true;
            }
        }
    }

    function readFile(path) {
        if (testCase.reader !== null) {
            testCase.reader.destroy();
            testCase.reader = null;
        }
        testCase.readerLoaded = false;
        testCase.readerText = "";
        testCase.reader = readerComponent.createObject(testCase, { "path": path });
        tryCompare(testCase, "readerLoaded", true, 5000, "could not read " + path);
        return testCase.readerText;
    }

    function waitForConfig() {
        for (let i = 0; i < 100; ++i) {
            if (Config.ready && Config.layersInitialised && Config.mergedApplied) return true;
            wait(100);
        }
        return false;
    }

    function sandboxRoot() {
        return Quickshell.env("END4PC_CONFIG_ROOT") ?? "";
    }

    function rulesInFile() {
        let data = null;
        try { data = JSON.parse(readFile(Directories.userOverridePath)); } catch (e) {}
        return data?.hyprland?.windowMode?.appRules ?? [];
    }

    function waitForFileRule(className) {
        for (let i = 0; i < 50; ++i) {
            if (rulesInFile().some(rule => rule.class === className)) return true;
            wait(100);
        }
        return false;
    }

    function userFileTree() {
        try { return JSON.parse(readFile(Directories.userOverridePath)); }
        catch (e) { return {}; }
    }

    function userLeaf(path) {
        let node = userFileTree();
        for (const part of String(path).split(".")) {
            if (node === null || typeof node !== "object" || !(part in node)) return undefined;
            node = node[part];
        }
        return node;
    }

    function waitForUserLeaf(path, expected) {
        for (let i = 0; i < 50; ++i) {
            if (JSON.stringify(userLeaf(path)) === JSON.stringify(expected)) return true;
            wait(100);
        }
        return false;
    }

    function test_the_user_config_is_a_disposable_sandbox() {
        const root = sandboxRoot();
        verify(root.length > 0,
               "END4PC_CONFIG_ROOT must be set; run tests/run-shell-tests.sh");
        verify(Directories.userOverridePath.startsWith(root),
               "the user config must live inside the test sandbox: "
               + Directories.userOverridePath);
        verify(Directories.mergedConfigPath.startsWith(root),
               "the merged config must live inside the test sandbox: "
               + Directories.mergedConfigPath);
        // The real user file must not be in play at all.
        verify(Directories.userOverridePath.indexOf(Quickshell.env("HOME") + "/.config/illogical-impulse") !== 0,
               "the harness is pointed at the real user config");
    }

    function test_an_app_rule_round_trips_through_the_user_file() {
        verify(waitForConfig());
        const original = Config.options.hyprland.windowMode.appRules ?? [];
        const sentinel = {
            "class": "config-persist-probe",
            "title": "",
            "mode": "stacking",
            "disableOpacity": false,
            "pin": false,
            "enabled": true
        };
        try {
            Config.options.hyprland.windowMode.appRules = [sentinel];
            Config.writeUserOverrides();
            verify(waitForFileRule("config-persist-probe"),
                   "the rule was not written to " + Directories.userOverridePath
                   + ": " + JSON.stringify(rulesInFile()));
            const live = Config.options.hyprland.windowMode.appRules ?? [];
            compare(live.length, 1);
            compare(live[0].class, "config-persist-probe");
        } finally {
            Config.options.hyprland.windowMode.appRules = original;
            Config.writeUserOverrides();
            wait(400);
        }
    }

    function test_a_stale_adapter_never_wipes_the_user_file() {
        verify(waitForConfig());
        const original = Config.options.hyprland.windowMode.appRules ?? [];
        const sentinel = {
            "class": "config-persist-keep",
            "title": "",
            "mode": "stacking",
            "disableOpacity": false,
            "pin": false,
            "enabled": true
        };
        try {
            // Persist a known rule first and let the apply cycle finish, so
            // the adapter is no longer in flight when the guard is tested.
            Config.options.hyprland.windowMode.appRules = [sentinel];
            Config.writeUserOverrides();
            verify(waitForFileRule("config-persist-keep"));
            wait(400);
            verify(Config.mergedApplied);

            // Simulate the startup/hot-reload window: the adapter holds
            // system defaults (no rules) while the user file still has them.
            // A write must be rejected instead of storing the empty diff.
            Config.mergedApplied = false;
            Config.options.hyprland.windowMode.appRules = [];
            Config.writeUserOverrides();
            wait(200);
            verify(rulesInFile().some(rule => rule.class === "config-persist-keep"),
                   "a stale adapter erased the user file");

            // A real edit after the apply completes is still written.
            Config.mergedApplied = true;
            const second = {
                "class": "config-persist-second",
                "title": "",
                "mode": "tiling",
                "disableOpacity": false,
                "pin": false,
                "enabled": true
            };
            Config.options.hyprland.windowMode.appRules = [second];
            Config.writeUserOverrides();
            verify(waitForFileRule("config-persist-second"),
                   "a genuine edit was not persisted after the reload");
        } finally {
            Config.mergedApplied = true;
            Config.options.hyprland.windowMode.appRules = original;
            Config.writeUserOverrides();
            wait(400);
        }
    }

    function test_system_defaults_apply_and_only_the_changed_key_is_saved() {
        verify(waitForConfig());
        const defaults = Config.systemTree;
        // The system layer now carries the multi-line list defaults too.
        verify((defaults.ai?.extraModels ?? []).length > 0,
               "ai.extraModels is missing from the system layer");
        verify((defaults.dock?.pinnedApps ?? []).length > 0,
               "dock.pinnedApps is missing from the system layer");
        verify((defaults.sidebar?.quickToggles?.android?.toggles ?? []).length > 0,
               "the quick-toggle list is missing from the system layer");
        compare(JSON.stringify(Config.options.dock.pinnedApps),
                JSON.stringify(defaults.dock.pinnedApps));

        const systemBefore = readFile(Directories.systemDefaultsPath);
        // Consumers read the merged mirror, so machine-derived defaults must
        // appear there as their resolved value, never as the @runtime: marker.
        for (const path of [Directories.mergedConfigPath, Directories.legacyConfigPath]) {
            const mirror = JSON.parse(readFile(path));
            verify(!String(mirror.screenRecord?.savePath ?? "").startsWith("@runtime:"),
                   "the merged mirror at " + path + " still contains a runtime marker");
            compare(JSON.stringify(mirror.dock.pinnedApps),
                    JSON.stringify(defaults.dock.pinnedApps));
        }
        const original = Config.options.appearance.palette.type;
        try {
            Config.options.appearance.palette.type = "scheme-fidelity";
            Config.writeUserOverrides();
            verify(waitForUserLeaf("appearance.palette.type", "scheme-fidelity"),
                   "the user change was not saved");

            // The system defaults are read-only to the shell.
            compare(readFile(Directories.systemDefaultsPath), systemBefore,
                    "the system defaults file was written by a settings change");

            // A list that the user did not touch must not be copied into the
            // user file just because it is typed in Config.qml.
            for (const path of ["ai.extraModels", "dock.pinnedApps",
                                "launcher.pinnedApps",
                                "sidebar.quickToggles.android.toggles"]) {
                const stored = userLeaf(path);
                if (stored === undefined) continue;
                const fallback = path.split(".").reduce(
                    (node, part) => node?.[part], defaults);
                verify(JSON.stringify(stored) !== JSON.stringify(fallback),
                       path + " was saved as a user override although it equals the system default");
            }
        } finally {
            Config.options.appearance.palette.type = original;
            Config.writeUserOverrides();
            wait(400);
        }
    }

    function test_dynamic_keybind_overrides_are_applied_wholesale() {
        verify(waitForConfig());
        const originalOverrides = JSON.parse(
            JSON.stringify(Config.options.keybinds.overrides ?? {}));
        const originalSeries = JSON.parse(
            JSON.stringify(Config.options.keybinds.seriesOverrides ?? {}));
        try {
            Config.applyValues({ "keybinds": {
                "overrides": { "bind-17": { "combo": "SUPER + Escape" } },
                "seriesOverrides": { "series-1": { "mods": "SUPER" } }
            } }, "");
            compare(Config.options.keybinds.overrides["bind-17"].combo,
                    "SUPER + Escape");
            compare(Config.options.keybinds.seriesOverrides["series-1"].mods,
                    "SUPER");
        } finally {
            Config.applyValues({ "keybinds": {
                "overrides": originalOverrides,
                "seriesOverrides": originalSeries
            } }, "");
            Config.writeUserOverrides();
            wait(300);
        }
    }

    function test_a_user_override_wins_after_a_simulated_reload() {
        verify(waitForConfig());
        const original = Config.options.search.prefix.clipboard;
        try {
            Config.options.search.prefix.clipboard = "!";
            Config.writeUserOverrides();
            verify(waitForUserLeaf("search.prefix.clipboard", "!"),
                   "the user override was not saved");

            // Startup path: adapter starts from system defaults, then the
            // layer merge is applied. The user value must win.
            Config.options.search.prefix.clipboard = ";";
            const merged = Layers.deepMerge(Config.systemTree, userFileTree());
            Config.applyValues(merged, "");
            compare(Config.options.search.prefix.clipboard, "!",
                    "the system default overrode the user value");
        } finally {
            Config.options.search.prefix.clipboard = original;
            Config.writeUserOverrides();
            wait(400);
        }
    }

    // A writer that replaces the file (wallpaper scripts, presets, PIN setup,
    // a hand edit saved atomically) leaves FileView's watcher on a dead inode.
    // The config must still reload it, or the next settings write persists the
    // stale in-memory tree over the user's choices.
    function test_an_atomically_replaced_user_file_is_reloaded() {
        verify(waitForConfig());
        const original = Config.options.appearance.palette.type;
        const marker = original === "scheme-fidelity" ? "scheme-content" : "scheme-fidelity";
        try {
            let tree = {};
            try { tree = JSON.parse(readFile(Directories.userOverridePath)); } catch (e) {}
            tree.appearance = tree.appearance ?? {};
            tree.appearance.palette = tree.appearance.palette ?? {};
            tree.appearance.palette.type = marker;
            atomicReplaceProc.payload = JSON.stringify(tree);
            atomicReplaceProc.target = Directories.userOverridePath;
            atomicReplaceProc.done = false;
            atomicReplaceProc.running = true;
            tryCompare(atomicReplaceProc, "done", true, 5000);
            // The inode poll runs every 3 s; allow a couple of rounds.
            tryCompare(Config.options.appearance.palette, "type", marker, 12000);
        } finally {
            Config.options.appearance.palette.type = original;
            Config.writeUserOverrides();
            wait(400);
        }
    }
}
