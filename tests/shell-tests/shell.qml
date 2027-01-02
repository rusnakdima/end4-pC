//@ pragma UseQApplication
//
// Quickshell-hosted test harness for the end4-pC config.
//
// The services of this config can only be loaded inside a live Quickshell
// process: qmltestrunner cannot resolve "import Quickshell". So the tests
// run here, in a real shell, and this file aggregates their results.
//
// The shell prints one machine readable line per test file
//
//   TESTFILE <file> passed=<n> failed=<n> skipped=<n>
//
// and exactly one summary line
//
//   SHELL_TEST_RESULT passed=<n> failed=<n> skipped=<n> total=<n>
//
// then exits with 1 when a file failed. tests/run-shell-tests.sh reads the
// summary line and decides the exit code of the run, so a shell that exits
// without printing the line is a failure and never a pass.
//
// Two details of the QtTest module matter here:
//
//   * The test cases are created with Qt.createComponent() and not with a
//     Loader. ShellRoot is not an Item, so a Loader below it never creates
//     its delegate and the test file would silently never run.
//
//   * TestCase quits the whole application as soon as the last registered
//     test case is done, which would kill the shell before the summary is
//     printed. The keeper below stays registered with the test logger and
//     is never queued, so the logger never runs out of test cases.
//
import QtQuick
import QtTest
import Quickshell
import "modules/ii/bar"
import "modules/ii/sidebarRight"

ShellRoot {
    id: root

    // One entry per test file. tests/functional-coverage.sh keeps this list
    // and the files on disk in sync.
    property var testFiles: [
        "tst_strings.qml", "tst_numbers.qml", "tst_colors.qml", "tst_files.qml",
        "tst_surface_tokens.qml",
        "tst_dates.qml", "tst_objects.qml", "tst_notifications.qml", "tst_shapes.qml",
        "tst_fuzzy.qml", "tst_levenshtein.qml", "tst_keycombos.qml", "tst_translation.qml",
        "tst_appearance.qml", "tst_images.qml", "tst_config.qml", "tst_config_persist.qml", "tst_config_backups.qml", "tst_hyprland_config.qml",
        "tst_idle_persistence.qml",
        "tst_mpris.qml", "tst_presets.qml",
        "tst_settings_search.qml", "tst_config_layers.qml", "tst_managed_keybinds_user_config.qml", "tst_settings_option_catalog.qml", "tst_launcher_search.qml", "tst_search_item_compact.qml", "tst_search_keyboard.qml", "tst_search_app_context_menu.qml", "tst_search_open_with.qml", "tst_default_apps_media.qml", "tst_CategoryTabs.qml", "tst_online_wallpapers.qml", "tst_moewalls.qml", "tst_motionbgs.qml", "tst_ai.qml",
        "tst_speech_to_text.qml", "tst_bar_content.qml",
        "tst_thumbnail_image.qml", "tst_persistent.qml",
        "tst_directories.qml", "tst_window_mode.qml", "tst_NativeBlur.qml", "tst_window_controls.qml", "tst_polkit_agent.qml",
        "tst_screenshot_editor.qml",
        "tst_app_window_rules.qml", "tst_bind_overrides.qml",
        "tst_default_apps.qml", "tst_DefaultApps.qml",
        "tst_default_apps_rows.qml", "tst_settings_deeplink.qml",
        "tst_wifi_settings_page.qml", "tst_bluetooth_settings_page.qml", "tst_hotspot_settings_page.qml", "tst_battery_settings_page.qml", "tst_battery_glitch_guard.qml", "tst_brightness_hardening.qml",
        "tst_tasks_settings_page.qml",
        "tst_categories_settings.qml", "tst_unified_settings.qml", "tst_settings_tab.qml",
        "tst_google_tasks_service.qml", "tst_mongo_tasks_service.qml", "tst_todo_facade.qml", "tst_todo_widget_ui.qml", "tst_mongo_widget_ui.qml", "tst_pomodoro_widget_ui.qml", "tst_bottom_widget_group.qml", "tst_managed_keybinds.qml",
        "tst_keybind_disable_store.qml",
        "tst_disabled_keybinds.qml",
        "tst_keybind_conflicts.qml",
        "tst_keyboard_config_typed.qml",
        "tst_keybind_commands.qml",
        "tst_keybind_capture.qml",
        "tst_keybind_command_actions.qml",
        "tst_keybinds.qml", "tst_xkbrules.qml",
        "tst_collapsible_section_header.qml",
        "tst_ConfigMultiSelect.qml",
        "tst_dialog_search_field.qml",
        "tst_VolumeLevelMeter.qml",
        "tst_config_sync.qml",
        "tst_projection.qml",
        "tst_cast.qml",
        "tst_Vnc.qml",
        "tst_wallpaper_video.qml",
        "tst_hotspot_clients.qml",
        "tst_waydroid_service.qml",
        "tst_waydroid_toggle_click.qml",
        "tst_settings_escape.qml",
        "tst_all_settings.qml",
        "tst_navigation_rail.qml",
        "tst_favicon.qml",
        "tst_voice_assistant.qml", "tst_compositor_detect.qml", "tst_audio_sync.qml",
        "tst_audio_defaults_sync.qml", "tst_audio_devices.qml", "tst_brightness_backends.qml", "tst_mouse_click_highlight.qml",
        "tst_bluetooth_restore.qml",
        "tst_record_geometry.qml",
        "tst_image_search.qml",
        "tst_AvatarDropArea.qml", "tst_AvatarFolderModel.qml"
    ]

    property int doneCount: 0
    property int passed: 0
    property int failed: 0
    property int skipped: 0

    // The files to run. QUICKSHELL_TEST_FILES overrides the list, so a
    // single test file can be run while it is being written:
    //
    //   QUICKSHELL_TEST_FILES=tst_colors.qml qs -p tests/shell-tests
    //
    readonly property var selectedFiles: {
        const override = Quickshell.env("QUICKSHELL_TEST_FILES");
        if (!override) return root.testFiles;
        return override.split(",").map(name => name.trim()).filter(name => name.length > 0);
    }

    // name -> { pass: int, fail: int, skip: int }
    property var perFile: ({})

    // Never queued, so it never runs, but it stays registered with the test
    // logger and keeps the logger from quitting the application.
    TestCase {
        id: keeper
        name: "HarnessKeeper"
        when: false
    }

    Component.onCompleted: root.start()

    function start() {
        // The suite writes Config.options and the debounced writer would
        // persist those fixtures into the real user config. Require the
        // disposable root that tests/run-shell-tests.sh creates, so a raw
        // `qs -p tests/shell-tests` cannot clobber ~/.config/illogical-impulse.
        const sandbox = Quickshell.env("END4PC_CONFIG_ROOT") ?? "";
        const home = Quickshell.env("HOME") ?? "";
        const realConfig = Quickshell.env("XDG_CONFIG_HOME") || (home + "/.config");
        const normalise = value => String(value).replace(/\/+$/, "");
        if (sandbox.length === 0
                || normalise(sandbox) === normalise(realConfig)
                || normalise(sandbox) === normalise(home + "/.config")) {
            const message = "END4PC_CONFIG_ROOT must point at a disposable directory; "
                + "refusing to run the hosted suite against the live config. "
                + "Use tests/run-shell-tests.sh (or set END4PC_CONFIG_ROOT yourself).";
            console.log("ASSERTION_FAILED harness.qml " + message);
            console.log("TESTFILE harness.qml passed=0 failed=1 skipped=0");
            console.log("SHELL_TEST_RESULT passed=0 failed=1 skipped=0 total=1");
            Qt.exit(1);
            return;
        }
        for (let i = 0; i < root.selectedFiles.length; ++i) {
            root.loadTest(root.selectedFiles[i]);
        }
    }

    function loadTest(name) {
        const component = Qt.createComponent(Qt.resolvedUrl(name));
        if (component.status === Component.Error) {
            root.recordFailure(name, component.errorString());
            return;
        }

        const test = component.createObject(null);
        if (test === null) {
            root.recordFailure(name, "the test case could not be created");
            return;
        }

        root.captureFailures(name, test);

        test.completedChanged.connect(function() {
            root.onTestCompleted(name, test);
        });
    }

    // The test counters say how many assertions failed, but not which one.
    // The QtTest result object is wrapped in a proxy that reports every
    // failed assertion, so a failing run names the assertion instead of
    // just counting it.
    function captureFailures(name, test) {
        const results = test.qtest_results;
        if (results === null || results === undefined) return;

        const proxy = new Proxy(results, {
            get(target, property) {
                const value = target[property];

                if (property === "compare") {
                    return function(success, message, actual, expected, location, line) {
                        if (!success) {
                            root.reportAssertion(name, message, actual, expected, location, line);
                        }
                        return target.compare(success, message, actual, expected, location, line);
                    };
                }

                if (property === "verify") {
                    return function(success, message, location, line) {
                        if (!success) {
                            root.reportAssertion(name, message, "", "", location, line);
                        }
                        return target.verify(success, message, location, line);
                    };
                }

                if (property === "fail") {
                    return function(message, location, line) {
                        root.reportAssertion(name, message, "", "", location, line);
                        return target.fail(message, location, line);
                    };
                }

                return value;
            }
        });

        test.qtest_results = proxy;
    }

    function reportAssertion(name, message, actual, expected, location, line) {
        const where = location === undefined || location === null ? "" : (" " + String(location).split("/").pop() + ":" + line);
        console.log("ASSERTION_FAILED " + name + " " + (message === undefined ? "" : message)
            + " actual=" + actual + " expected=" + expected + where);
    }

    function recordFailure(name, message) {
        root.perFile[name] = { pass: 0, fail: 1, skip: 0 };
        console.log("TESTFILE " + name + " passed=0 failed=1 skipped=0 error=" + JSON.stringify(message));
        root.failed += 1;
        root.doneCount += 1;
        root.finish();
    }

    function onTestCompleted(name, test) {
        if (root.perFile[name] !== undefined) return; // already counted

        // The counters live on the result object of the test case.
        const result = test.qtest_results;
        const passed = result.passCount;
        const failed = result.failCount;
        const skipped = result.skipCount;

        root.perFile[name] = { pass: passed, fail: failed, skip: skipped };
        console.log("TESTFILE " + name + " passed=" + passed + " failed=" + failed + " skipped=" + skipped);

        if (failed > 0) {
            root.failed += 1;
        } else if (skipped > 0 && passed === 0) {
            root.skipped += 1;
        } else {
            root.passed += 1;
        }

        root.doneCount += 1;
        root.finish();
    }

    function finish() {
        if (root.doneCount < root.selectedFiles.length) return;

        console.log("SHELL_TEST_RESULT passed=" + root.passed + " failed=" + root.failed + " skipped=" + root.skipped + " total=" + root.selectedFiles.length);
        Qt.exit(root.failed > 0 ? 1 : 0);
    }
}
