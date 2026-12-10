import QtQuick
import QtTest
import "modules/common/functions/ConfigLayers.js" as Layers

TestCase {
    id: testCase
    name: "ConfigLayers"
    when: true

    function test_merge_and_diff_through_qml() {
        const system = { search: { prefix: { clipboard: ";", math: "=" } }, pinned: ["a"] };
        const user = { search: { prefix: { clipboard: "!" } }, pinned: ["x"] };
        const merged = Layers.deepMerge(system, user);
        compare(JSON.stringify(merged.search.prefix), JSON.stringify({ clipboard: "!", math: "=" }));
        compare(JSON.stringify(merged.pinned), JSON.stringify(["x"]));
        const diff = Layers.diffFromSystem(system, merged);
        compare(JSON.stringify(diff), JSON.stringify({
            search: { prefix: { clipboard: "!" } }, pinned: ["x"]
        }));
        verify(Layers.hasPath(system, "search.prefix.clipboard"));
        verify(!Layers.hasPath(system, "search.prefix.missing"));
        // @runtime: markers: the resolved default is omitted from the diff,
        // an explicit user choice for the same key survives it.
        const markerSystem = { screenSnip: { savePath: "@runtime:Directories.pictures/Screenshots" } };
        const resolved = { "@runtime:Directories.pictures/Screenshots": "/home/u/Pictures/Screenshots" };
        compare(JSON.stringify(Layers.diffFromSystem(markerSystem,
            { screenSnip: { savePath: "/home/u/Pictures/Screenshots" } }, resolved)), "{}");
        compare(JSON.stringify(Layers.diffFromSystem(markerSystem,
            { screenSnip: { savePath: "/home/u/MyShots" } }, resolved)),
            JSON.stringify({ screenSnip: { savePath: "/home/u/MyShots" } }));
    }
}
