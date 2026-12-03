import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * The settings panel promises that an idle timeout you set is still the one
 * that applies after a restart, so the value has to reach the config file
 * and not just the in-memory adapter. The panel writes the value with
 * `Config.options.hyprland.idle.<key> = seconds`; this test drives exactly
 * that assignment against a sandbox merged file and user-override file.
 *
 * Like tst_config, everything happens against a sandbox file, so the real
 * ~/.config/illogical-impulse/config.json is never written.
 */
TestCase {
    id: testCase
    name: "IdlePersistence"
    when: true

    property string sandboxPath: "/tmp/end4-pc-shell-test-idle-overrides.json"
    property string overridesPath: "/tmp/end4-pc-shell-test-idle-overrides.json"
    property string originalPath: ""
    property string originalOverridesPath: ""
    property bool readerLoaded: false

    // A plain reader: it shows what is actually on disk after each write.
    FileView {
        id: reader
        preload: true
        onLoaded: testCase.readerLoaded = true
    }

    function enterSandbox() {
        if (testCase.originalPath === "") {
            testCase.originalPath = Directories.mergedConfigPath;
            testCase.originalOverridesPath = Directories.userOverridePath;
        }
        Directories.mergedConfigPath = testCase.sandboxPath;
        Directories.userOverridePath = testCase.overridesPath;
        Config.applyLayers();
        wait(600);
        reader.path = testCase.overridesPath;

        // Wait until the generated merged file is readable before writing.
        for (let i = 0; i < 100; ++i) {
            testCase.readerLoaded = false;
            reader.reload();
            tryVerify(() => testCase.readerLoaded, 2000, "sandbox never became readable");
            try { JSON.parse(reader.text()); break; } catch (e) { wait(100); }
        }
        wait(300);
    }

    function leaveSandbox() {
        Directories.mergedConfigPath = testCase.originalPath;
        Directories.userOverridePath = testCase.originalOverridesPath;
        Config.applyLayers();
    }

    function diskIdle() {
        testCase.readerLoaded = false;
        reader.reload();
        tryVerify(() => testCase.readerLoaded, 2000, "sandbox reload timed out");
        const data = JSON.parse(reader.text());
        return (data.hyprland?.idle ?? {});
    }

    function test_idle_values_reach_the_config_file() {
        enterSandbox();
        const original = {
            lock: Config.options.hyprland.idle.lock,
            screenOff: Config.options.hyprland.idle.screenOff,
            suspend: Config.options.hyprland.idle.suspend
        };

        try {
            // Seed a known baseline first: a value only counts as saved when
            // it shows up in the file, not in the adapter.
            Config.options.hyprland.idle.lock = 301;
            Config.options.hyprland.idle.screenOff = 602;
            Config.options.hyprland.idle.suspend = 903;
            wait(200);
            tryVerify(() => {
                try { return diskIdle().lock === 301; } catch (e) { return false; }
            }, 3000, "the seeded idle baseline never reached the file");

            // The assignment the settings rows make on edit.
            Config.options.hyprland.idle.lock = 321;
            wait(200);
            tryVerify(() => {
                try { return diskIdle().lock === 321; } catch (e) { return false; }
            }, 3000, "lock=321 never reached the config file");

            // One adapter write carries the whole section: the siblings must
            // not be dropped on the way.
            const idle = diskIdle();
            compare(idle.screenOff, 602);
            compare(idle.suspend, 903);
        } finally {
            Config.options.hyprland.idle.lock = original.lock;
            Config.options.hyprland.idle.screenOff = original.screenOff;
            Config.options.hyprland.idle.suspend = original.suspend;
            tryVerify(() => {
                try { return diskIdle().lock === undefined || diskIdle().lock === original.lock; } catch (e) { return false; }
            }, 3000, "the original idle values were not written back");
            leaveSandbox();
        }
    }

    // "Never" in the settings page is a stored 0, not a separate flag: the
    // configurator removes the listener for a timeout of 0.
    function test_idle_never_reaches_the_config_file_as_zero() {
        enterSandbox();
        const original = Config.options.hyprland.idle.lock;

        try {
            Config.options.hyprland.idle.lock = 301;
            tryVerify(() => {
                try { return diskIdle().lock === 301; } catch (e) { return false; }
            }, 3000, "the seeded idle lock never reached the file");

            Config.options.hyprland.idle.lock = 0;
            wait(200);
            tryVerify(() => {
                try { return diskIdle().lock === 0; } catch (e) { return false; }
            }, 3000, "lock=0 (Never) never reached the config file");
        } finally {
            Config.options.hyprland.idle.lock = original;
            tryVerify(() => {
                try { return diskIdle().lock === undefined || diskIdle().lock === original; } catch (e) { return false; }
            }, 3000, "the original idle lock value was not written back");
            leaveSandbox();
        }
    }
}
