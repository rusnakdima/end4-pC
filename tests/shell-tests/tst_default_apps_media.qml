import QtQuick
import QtTest
import qs.services
import qs.modules.common

TestCase {
    id: testCase
    name: "DefaultAppsMedia"
    when: true

    function test_media_roles_are_in_the_catalog() {
        for (const id of ["folders", "files", "images", "video", "audio"]) {
            const role = DefaultApps.roleFor(id);
            verify(role !== null, "missing default-app role: " + id);
            compare(role.bindIds.length, 0);
            compare(role.configKey, id);
        }
    }

    function test_choosing_media_app_updates_search_open_with() {
        const saved = Config.options.search.openWith.video;
        const result = DefaultApps.choose("video", { execString: "mpv --no-config %U" });
        const command = Config.options.search.openWith.video;
        const engineCommand = LauncherSearch.openWithCommand("video");
        DefaultApps.choose("video", null);
        compare(result.ok, true);
        compare(command, "mpv --no-config");
        compare(engineCommand, "mpv --no-config");
        compare(Config.options.search.openWith.video, saved);
    }
}
