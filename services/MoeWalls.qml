pragma Singleton

import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Keyless MoeWalls live-wallpaper search.
 *
 * The Python parser prints one meta line followed by one JSON card per line.
 * The meta line carries the site's real last page, so the picker can show the
 * same Page X / Y pagination as Wallhaven. A page change replaces the list;
 * rows within a page are appended to a ListModel, which keeps already-loaded
 * cells stable while the rest of the page arrives.
 */
Singleton {
    id: root

    property string query: ""
    property int page: 1
    property int lastPage: 1
    property bool loading: false
    property string error: ""

    ListModel {
        id: resultsModel
    }

    // The grid binds this model directly.
    readonly property alias results: resultsModel

    // Every request increments the serial. stdout/exit from a superseded
    // search or page must never append into the new list.
    property int _requestSerial: 0
    property var _seenUrls: ({})

    signal fetched()
    signal fetchError(string message)

    // A new search starts at page 1. The previous lastPage is discarded until
    // the new query's meta line arrives, so an old 319 cannot be shown for a
    // query that only has 2 pages.
    function fetch() {
        root.lastPage = 1;
        root.goToPage(1);
    }

    function goToPage(value) {
        const total = Math.max(1, root.lastPage);
        const target = Math.max(1, Math.min(total, Number(value) || 1));
        root._requestSerial += 1;
        root.page = target;
        root.results.clear();
        root._seenUrls = {};
        root.error = "";
        root._start();
    }

    function nextPage() {
        if (root.loading || root.page >= root.lastPage) return;
        root.goToPage(root.page + 1);
    }

    function prevPage() {
        if (root.loading || root.page <= 1) return;
        root.goToPage(root.page - 1);
    }

    function _start() {
        root.loading = true;
        root.error = "";
        searchProc.requestSerial = root._requestSerial;
        searchProc.command = ["python3",
            `${FileUtils.trimFileProtocol(Directories.scriptPath)}/wallpapers/moewalls-search.py`,
            root.query, String(root.page)];
        searchProc.running = false;
        searchProc.running = true;
    }

    function _acceptLine(serial, line) {
        if (serial !== root._requestSerial || !root.loading) return;
        try {
            const item = JSON.parse(line);
            if (item.meta) {
                root.lastPage = Math.max(1, Number(item.meta.lastPage) || 1);
                return;
            }
            if (!item.url || root._seenUrls[item.url]) return;
            root._seenUrls[item.url] = true;
            root.results.append(item);
        } catch (e) {}
    }

    Process {
        id: searchProc
        property int requestSerial: 0

        stdout: SplitParser {
            onRead: data => root._acceptLine(searchProc.requestSerial, data)
        }

        stderr: StdioCollector {
            id: searchErr
        }

        onExited: exitCode => {
            if (searchProc.requestSerial !== root._requestSerial) return;
            root.loading = false;
            const message = String(searchErr.text ?? "").trim();
            if (message.length > 0) root.error = message;
            if (exitCode !== 0 || root.error.length > 0)
                root.fetchError(root.error.length > 0 ? root.error : `search exited with code ${exitCode}`);
            else
                root.fetched();
        }
    }
}
