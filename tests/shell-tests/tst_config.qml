import QtQuick
import QtTest
import Quickshell
import qs.modules.common

/**
 * The config module reads the user configuration into a typed adapter and
 * offers setNestedValue(), which writes a single leaf by its dotted path.
 *
 * The suite runs with END4PC_CONFIG_ROOT pointing at a disposable tree (see
 * tests/run-shell-tests.sh), so the writes these tests make land there and
 * the real ~/.config/illogical-impulse/user-overrides.json is never touched.
 * The harness refuses to start without that variable.
 */
TestCase {
    id: testCase
    name: "Config"
    when: true

    function waitForConfig() {
        for (let i = 0; i < 100; ++i) {
            if (Config.ready) return true;
            wait(100);
        }
        return false;
    }

    function test_the_options_are_the_typed_adapter() {
        verify(waitForConfig());
        verify(Config.options !== undefined);
        compare(typeof Config.options.appearance, "object");
        compare(typeof Config.options.appearance.uiBackground, "string");
        compare(typeof Config.options.appearance.extraBackgroundTint, "boolean");
    }

    function test_value_scroll_step_default() {
        verify(waitForConfig());
        compare(typeof Config.options.interactions.valueScrollStep, "number");
        compare(Config.options.interactions.valueScrollStep, 5);
    }

    function test_set_nested_value_writes_an_existing_leaf() {
        verify(waitForConfig());
        const original = Config.options.appearance.palette.accentColor;
        verify(Config.setNestedValue("appearance.palette.accentColor", "shell-test"));
        compare(Config.options.appearance.palette.accentColor, "shell-test");
        verify(Config.setNestedValue("appearance.palette.accentColor", original));
        compare(Config.options.appearance.palette.accentColor, original);
    }

    function test_set_nested_value_refuses_a_missing_leaf() {
        verify(waitForConfig());
        verify(!Config.setNestedValue("appearance.noSuchKey", "x"));
        verify(!("noSuchKey" in Config.options.appearance));
    }

    function test_set_nested_value_refuses_a_missing_intermediate() {
        verify(waitForConfig());
        verify(!Config.setNestedValue("noSuchSection.noSuchKey", "x"));
    }

    function test_set_nested_value_refuses_an_empty_path() {
        verify(waitForConfig());
        verify(!Config.setNestedValue("", "x"));
    }

    function test_a_boolean_string_is_coerced_to_a_boolean() {
        verify(waitForConfig());
        const original = Config.options.appearance.extraBackgroundTint;
        verify(Config.setNestedValue("appearance.extraBackgroundTint", "false"));
        compare(Config.options.appearance.extraBackgroundTint, false);
        verify(Config.setNestedValue("appearance.extraBackgroundTint", "true"));
        compare(Config.options.appearance.extraBackgroundTint, true);
        verify(Config.setNestedValue("appearance.extraBackgroundTint", original));
        compare(Config.options.appearance.extraBackgroundTint, original);
    }

    function test_a_numeric_string_is_coerced_to_a_number() {
        verify(waitForConfig());
        const original = Config.options.appearance.transparency.backgroundTransparency;
        verify(Config.setNestedValue("appearance.transparency.backgroundTransparency", "0.42"));
        compare(Config.options.appearance.transparency.backgroundTransparency, 0.42);
        verify(Config.setNestedValue("appearance.transparency.backgroundTransparency", original));
        compare(Config.options.appearance.transparency.backgroundTransparency, original);
    }

    function test_a_text_value_stays_text() {
        verify(waitForConfig());
        const original = Config.options.appearance.uiBackground;
        verify(Config.setNestedValue("appearance.uiBackground", "oled"));
        compare(Config.options.appearance.uiBackground, "oled");
        verify(Config.setNestedValue("appearance.uiBackground", original));
        compare(Config.options.appearance.uiBackground, original);
    }

    function test_the_null_string_is_not_stored_as_text() {
        verify(waitForConfig());
        const original = Config.options.appearance.palette.accentColor;
        verify(Config.setNestedValue("appearance.palette.accentColor", "null"));
        // The string "null" is turned into the null value, which the typed
        // string property stores as the empty string.
        verify(Config.options.appearance.palette.accentColor !== "null");
        compare(Config.options.appearance.palette.accentColor, "");
        verify(Config.setNestedValue("appearance.palette.accentColor", original));
        compare(Config.options.appearance.palette.accentColor, original);
    }

    function test_the_user_file_lives_in_the_test_sandbox() {
        const sandbox = Quickshell.env("END4PC_CONFIG_ROOT") ?? "";
        verify(sandbox.length > 0,
               "END4PC_CONFIG_ROOT must be set; run tests/run-shell-tests.sh");
        verify(Directories.userOverridePath.startsWith(sandbox),
               "the user file is outside the sandbox: " + Directories.userOverridePath);
        verify(Directories.mergedConfigPath.startsWith(sandbox),
               "the merged file is outside the sandbox: " + Directories.mergedConfigPath);
    }
}
