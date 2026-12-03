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
    }
}
