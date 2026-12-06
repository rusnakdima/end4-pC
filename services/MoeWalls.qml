pragma Singleton

import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Keyless MoeWalls live-wallpaper search.
 *
 * The Python parser prints one JSON result per line; every line is appended to
 * `results` so the picker can show a grid while later results are still arriving.
 */
Singleton {
    id: root

    property string query: ""
    property int page: 1
    property var results: []
    property bool loading: false
    property string error: ""
    property bool hasMore: false
    readonly property int maxPage: 5
    // Results accumulate across pages; hasMore must compare what THIS request
    // added, not the accumulated total (which never shrinks).
    property int _startCount: 0

    signal fetched()
    signal fetchError(string message)

    function fetch() {
        root.page = 1;
        root.results = [];
        root.hasMore = false;
        root.error = "";
        root._start();
    }

    function nextPage() {
        if (root.loading || !root.hasMore || root.results.length === 0 || root.page >= root.maxPage)
            return;
        root.page += 1;
        root._start();
    }

    function prevPage() {
        if (root.loading || root.page <= 1)
            return;
        root.page -= 1;
        // With no loaded grid there is nothing to page back through; still
        // move the page counter so callers can see where navigation landed.
        if (root.results.length > 0) root._start();
    }

    function _start() {
        root._startCount = root.results.length;
        root.loading = true;
        searchProc.command = ["python3",
            `${FileUtils.trimFileProtocol(Directories.scriptPath)}/wallpapers/moewalls-search.py`,
            root.query, String(root.page)];
        searchProc.running = false;
        searchProc.running = true;
    }

    Process {
        id: searchProc

        stdout: SplitParser {
            onRead: data => {
                try {
                    const item = JSON.parse(data);
                    if (!item.url) return;
                    const list = root.results.slice();
                    list.push(item);
                    root.results = list;
                } catch (e) {}
            }
        }

        stderr: StdioCollector {
            onStreamFinished: {
                const message = text.trim();
                if (message.length > 0) root.error = message;
            }
        }

        onExited: exitCode => {
            root.loading = false;
            // A page that produced nothing means there is nothing further to
            // page through; an empty first page still shows the grid's empty
            // state rather than a dead next-page button.
            const added = root.results.length - root._startCount;
            root.hasMore = added > 0 && root.page < root.maxPage
                && root.error.length === 0;
            if (exitCode !== 0 || root.error.length > 0)
                root.fetchError(root.error.length > 0 ? root.error : `search exited with code ${exitCode}`);
            else
                root.fetched();
        }
    }
}
