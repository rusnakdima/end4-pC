import QtQuick
import QtTest
import "LauncherTabs.js" as LauncherTabs

TestCase {
    name: "LauncherTabs"
    when: true

    readonly property var allCategories: ["apps", "links", "commands", "emojis", "clipboard", "folders", "media", "settings"]
    readonly property var caps: ({ apps: 6, commands: 3, folders: 3, media: 3, links: 2 })

    property var fixture: {
        const entries = [];
        for (const id of [...allCategories, "math"]) {
            for (let i = 0; i < 8; i++)
                entries.push({ category: id, name: id + "-" + i });
        }
        return entries;
    }

    function countCategory(entries, category) {
        return entries.filter(entry => entry.category === category).length;
    }

    function test_prefix_consumed() {
        const parsed = LauncherTabs.parsePrefix("apps:fire");
        verify(parsed.matched);
        compare(parsed.category, "apps");
        compare(parsed.query, "fire");
    }

    function test_prefix_aliases() {
        compare(LauncherTabs.parsePrefix("web:rust").category, "links");
        compare(LauncherTabs.parsePrefix("files:Download").category, "folders");
        compare(LauncherTabs.parsePrefix("commands:ls").category, "commands");
        compare(LauncherTabs.parsePrefix("settings:theme").category, "settings");
    }

    function test_no_prefix() {
        const parsed = LauncherTabs.parsePrefix("nvim");
        verify(!parsed.matched);
        compare(parsed.query, "nvim");
    }

    function test_empty_remainder() {
        const parsed = LauncherTabs.parsePrefix("media:");
        verify(parsed.matched);
        compare(parsed.query, "");
    }

    function test_all_excludes_links_by_default() {
        const capsNoLinks = Object.assign({}, caps, { links: 0 });
        const results = LauncherTabs.selectTabResults(fixture, "all", capsNoLinks, allCategories, 15);
        compare(countCategory(results, "links"), 0);
        compare(results[0].category, "apps");
    }

    function test_caps_priority_and_global_limit() {
        const results = LauncherTabs.selectTabResults(fixture, "all", caps, allCategories, 15);
        verify(results.length <= 15);
        compare(countCategory(results, "apps"), 6);
        compare(countCategory(results, "commands"), 3);
        compare(countCategory(results, "folders"), 3);
        compare(countCategory(results, "media"), 3);
        compare(countCategory(results, "links"), 0);
    }

    function test_dedicated_tab_uses_full_limit() {
        const results = LauncherTabs.selectTabResults(fixture, "apps", caps, allCategories, 15);
        compare(results.length, 8);
        compare(countCategory(results, "commands"), 0);
    }

    function test_disabled_category_removed() {
        const results = LauncherTabs.selectTabResults(fixture, "all", caps, ["apps"], 15);
        compare(results.length, 6);
        compare(countCategory(results, "apps"), 6);
    }

    function test_invalid_category() {
        verify(!LauncherTabs.isValidCategory("nope"));
        verify(LauncherTabs.isValidCategory("media"));
        verify(LauncherTabs.isValidCategory("all"));
    }

    function test_new_categories_are_valid() {
        for (const id of ["emojis", "clipboard", "settings"])
            verify(LauncherTabs.isValidCategory(id), id + " must be a tab category");
    }

    function test_new_categories_have_dedicated_tabs() {
        const capsWithNew = Object.assign({}, caps, { settings: 2, emojis: 2, clipboard: 2 });
        for (const id of ["emojis", "clipboard", "settings"]) {
            const results = LauncherTabs.selectTabResults(fixture, id, capsWithNew, allCategories, 15);
            verify(results.length > 0, id + " tab must return its own results");
            verify(results.every(entry => entry.category === id));
        }
    }

    function toArrayLike(items) {
        const arrayLike = { length: items.length };
        items.forEach((item, index) => arrayLike[index] = item);
        return arrayLike;
    }

    function test_qml_list_like_inputs() {
        // QML `list<var>` and `list<string>` are array-like, but Array.isArray
        // returns false for them.
        const results = LauncherTabs.selectTabResults(
            toArrayLike(fixture), "apps", caps, toArrayLike(allCategories), 15);
        compare(results.length, 8);
        compare(countCategory(results, "apps"), 8);
        verify(LauncherTabs.isCategoryEnabled(toArrayLike(allCategories), "media"));
        verify(!LauncherTabs.isCategoryEnabled(toArrayLike(["apps"]), "media"));
    }
}
