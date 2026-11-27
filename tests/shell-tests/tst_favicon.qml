import QtQuick
import QtTest
import qs.modules.common
import qs.modules.common.widgets

/**
 * A favicon that is already cached must be usable immediately. Spawning a
 * Process just to confirm the file exists leaks file descriptors when many
 * delegates are created (the overview search repeater), so the cached path
 * has to be selected synchronously.
 */
TestCase {
    id: testCase
    name: "Favicon"
    when: true

    Component {
        id: faviconFactory
        Favicon {}
    }

    function test_a_cached_favicon_does_not_start_a_download_process() {
        const favicon = faviconFactory.createObject(null, {
            "url": "https://accounts.google.com/",
            "faviconDownloadPath": Directories.favicons,
            "size": 32
        });
        verify(favicon !== null);
        compare(favicon.domainName, "accounts.google.com");
        tryCompare(favicon, "urlToLoad", favicon.faviconFilePath, 2000);
        // A cache hit must not spawn a shell: hundreds of delegates sharing a
        // cached domain exhausted the shell's file descriptors at startup.
        compare(favicon.downloadStarted, false);
        favicon.destroy();
    }
}
