import QtQuick
import QtTest
import qs.services

TestCase {
    id: testCase
    name: "TasksSettingsPage"
    when: true

    property var page: null

    function init() {
        const component = Qt.createComponent("modules/ii/settings/pages/TasksConfig.qml");
        compare(component.status, Component.Ready,
            "Tasks page failed to load: " + component.errorString());
        testCase.page = component.createObject(null);
        verify(testCase.page !== null, "Tasks page failed to instantiate");
    }

    function cleanup() {
        if (testCase.page !== null) testCase.page.destroy();
        testCase.page = null;
    }

    function test_page_exposes_both_backend_account_rows() {
        verify(testCase.page.googleTasksAccountRowItem !== null && testCase.page.googleTasksAccountRowItem !== undefined,
            "the Google Tasks account row alias is missing");
        verify(testCase.page.mongoTasksAccountRowItem !== null && testCase.page.mongoTasksAccountRowItem !== undefined,
            "the MongoDB account row alias is missing");
    }

    function test_rows_are_the_real_backend_account_rows() {
        const google = testCase.page.googleTasksAccountRowItem;
        const mongo = testCase.page.mongoTasksAccountRowItem;
        verify(google !== null && google !== undefined, "the Google Tasks row is missing");
        verify(mongo !== null && mongo !== undefined, "the MongoDB row is missing");
        verify(google.googleTasksStatusLabelItem !== undefined,
            "the Google alias is not a GoogleTasksAccountRow");
        compare(google.googleTasksStatusLabelItem.objectName, "googleTasksStatusLabel");
        verify(mongo.mongoTasksStatusLabelItem !== undefined,
            "the MongoDB alias is not a MongoTasksAccountRow");
        compare(mongo.mongoTasksStatusLabelItem.objectName, "mongoTasksStatusLabel");
    }
}
