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
        MoeWalls.page = 1;
        MoeWalls.results = [];
        MoeWalls.loading = false;
        MoeWalls.error = "";
    }

    function test_the_service_defaults() {
        compare(MoeWalls.query, "");
        compare(MoeWalls.page, 1);
        compare(MoeWalls.results.length, 0);
        compare(MoeWalls.loading, false);
        compare(MoeWalls.error, "");
    }

    function test_paging_guards() {
        MoeWalls.page = 3;
        MoeWalls.prevPage();
        compare(MoeWalls.page, 2);
        MoeWalls.page = 5;
        MoeWalls.nextPage();
        compare(MoeWalls.page, 5);
    }
}
