import QtQuick
import QtTest
import Quickshell
import qs.services

TestCase {
    id: testCase
    name: "MoeWalls"
    when: true

    // Hosted tests share one singleton instance; each test starts from the
    // documented defaults so their order cannot make a later one fail.
    function init() {
        MoeWalls.query = "";
        MoeWalls.category = "anime";
        MoeWalls.page = 1;
        MoeWalls.lastPage = 1;
        MoeWalls.results.clear();
        MoeWalls._seenUrls = ({});
        MoeWalls.loading = false;
        MoeWalls.error = "";
    }

    function test_the_service_defaults() {
        compare(MoeWalls.query, "");
        compare(MoeWalls.category, "anime");
        verify(MoeWalls.categories.length >= 10);
        compare(MoeWalls.page, 1);
        compare(MoeWalls.lastPage, 1);
        compare(MoeWalls.results.count, 0);
        compare(MoeWalls.loading, false);
        compare(MoeWalls.error, "");
    }

    function test_results_append_without_resetting_the_model() {
        MoeWalls.results.append({
            id: "a",
            thumb: "https://example.test/a-thumb.jpg",
            video: "https://example.test/a-preview.webm",
            title: "a",
            url: "https://example.test/a-live-wallpaper/",
            source: ""
        });
        MoeWalls.results.append({
            id: "b",
            thumb: "https://example.test/b-thumb.jpg",
            video: "https://example.test/b-preview.webm",
            title: "b",
            url: "https://example.test/b-live-wallpaper/",
            source: ""
        });
        compare(MoeWalls.results.count, 2);
        compare(MoeWalls.results.get(0).title, "a");
        compare(MoeWalls.results.get(1).title, "b");
    }

    function test_duplicate_lines_are_ignored() {
        MoeWalls.loading = true;
        const line = JSON.stringify({
            id: "dup",
            thumb: "https://example.test/dup-thumb.jpg",
            video: "https://example.test/dup-preview.webm",
            title: "dup",
            url: "https://example.test/dup-live-wallpaper/",
            source: ""
        });
        MoeWalls._acceptLine(MoeWalls._requestSerial, line);
        MoeWalls._acceptLine(MoeWalls._requestSerial, line);
        compare(MoeWalls.results.count, 1);
        MoeWalls.loading = false;
    }

    function test_meta_sets_the_site_last_page_without_adding_a_card() {
        MoeWalls.loading = true;
        MoeWalls._acceptLine(MoeWalls._requestSerial,
            JSON.stringify({ meta: { page: 1, lastPage: 319 } }));
        compare(MoeWalls.lastPage, 319);
        compare(MoeWalls.results.count, 0);
        MoeWalls.loading = false;
    }
}
