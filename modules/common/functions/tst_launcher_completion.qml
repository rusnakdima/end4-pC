import QtQuick
import QtTest
import "LauncherCompletion.js" as Completion

TestCase {
    id: testCase
    name: "LauncherCompletion"
    when: windowShown

    function test_whole_query() {
        compare(Completion.replaceToken("nvi", { start: 0, end: 3, prefix: "", text: "nvim" }), "nvim");
    }

    function test_last_token_preserves_prefix_text() {
        compare(Completion.replaceToken("nvim ~/Do", { start: 5, end: 9, prefix: "", text: "~/Documents/" }), "nvim ~/Documents/");
    }

    function test_shell_prefix_preserved() {
        compare(Completion.replaceToken("$nvi", { start: 1, end: 4, prefix: "$", text: "nvim" }), "$nvim");
    }

    function test_trailing_text_preserved() {
        compare(Completion.replaceToken("nv foo", { start: 0, end: 2, prefix: "", text: "nvim" }), "nvim foo");
    }
}
