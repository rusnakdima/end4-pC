import QtQuick
import QtTest

// The Timer tab of the right sidebar's bottom card. Its sibling components
// live in the same directory, which is not implicitly importable when the
// shell maps files through its own URL scheme: without an explicit directory
// import the widget fails to load and the tab renders empty.
TestCase {
    id: testCase
    name: "PomodoroWidgetUi"
    when: true

    function test_pomodoro_widget_component_loads() {
        var component = Qt.createComponent("modules/ii/sidebarRight/pomodoro/PomodoroWidget.qml");
        compare(component.status, Component.Ready,
            "PomodoroWidget must load: " + component.errorString());
    }
}
