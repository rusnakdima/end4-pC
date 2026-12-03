import QtQuick
import QtTest
import qs.services
import qs.modules.common

TestCase {
    id: testCase
    name: "ManagedKeybindsUserConfig"
    when: true

    function test_overlay_adopts_into_user_config_once() {
        ManagedKeybinds.adoptOverlay({
            overrides: { "apps-4": { dispatch: { kind: "command", id: "apps-4", command: "thunar" } } },
            adds: [{ id: "custom-1", name: "Custom", combo: "SUPER + ALT + Y" }],
            disabled: [], seriesOverrides: {}
        });
        compare(Config.options.keybinds.overrides["apps-4"].dispatch.command, "thunar");
        compare(Config.options.keybinds.adds.length, 1);
    }

    function test_generator_uses_user_config() {
        const command = ManagedKeybinds.generatorCommand();
        verify(command.includes("--user-config"));
        verify(command.includes("user-overrides.json"));
    }
}
