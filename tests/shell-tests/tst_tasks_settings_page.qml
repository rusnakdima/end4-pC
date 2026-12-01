import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs.services

TestCase {
    id: testCase
    name: "TasksSettingsPage"
    when: true

    readonly property string googleFakeCli: Quickshell.shellPath("../fixtures/google_tasks_fake_cli.py")
        .toString().replace("file://", "")
    readonly property string mongoFakeCli: Quickshell.shellPath("../fixtures/mongo_tasks_fake_cli.py")
    readonly property string tempDir: "/tmp/end4pc-shell-tests/tasks-settings-page"
    readonly property string googleMirrorPath: tempDir + "/google-mirror.json"
    readonly property string mongoMirrorPath: tempDir + "/mongo-mirror.json"

    property var page: null

    property string savedGoogleCli: ""
    property string savedGoogleClient: ""
    property string savedGoogleToken: ""
    property string savedGoogleMirror: ""
    property string savedMongoCli: ""
    property string savedMongoConfig: ""
    property string savedMongoMirror: ""

    Process {
        id: seedProc
    }

    function init() {
        testCase.savedGoogleCli = GoogleTasks.cliPath;
        testCase.savedGoogleClient = GoogleTasks.clientFilePath;
        testCase.savedGoogleToken = GoogleTasks.tokenFilePath;
        testCase.savedGoogleMirror = GoogleTasks.mirrorFilePath;
        testCase.savedMongoCli = MongoTasks.cliPath;
        testCase.savedMongoConfig = MongoTasks.configFilePath;
        testCase.savedMongoMirror = MongoTasks.mirrorFilePath;

        seedProc.command = ["sh", "-c", "mkdir -p \"$1\" && rm -f \"$2\" \"$3\"",
            "seed", testCase.tempDir, testCase.googleMirrorPath, testCase.mongoMirrorPath];
        seedProc.running = true;
        tryCompare(seedProc, "running", false, 5000);

        GoogleTasks.cliPath = testCase.googleFakeCli;
        GoogleTasks.clientFilePath = testCase.tempDir + "/google-client.json";
        GoogleTasks.tokenFilePath = testCase.tempDir + "/google-token.json";
        GoogleTasks.mirrorFilePath = testCase.googleMirrorPath;
        GoogleTasks.refresh();
        tryCompare(GoogleTasks, "syncing", false, 5000);

        MongoTasks.cliPath = testCase.mongoFakeCli;
        MongoTasks.configFilePath = testCase.tempDir + "/mongo-config.json";
        MongoTasks.mirrorFilePath = testCase.mongoMirrorPath;
        MongoTasks.refresh();
        tryCompare(MongoTasks, "syncing", false, 5000);

        const component = Qt.createComponent("modules/ii/settings/pages/TasksConfig.qml");
        compare(component.status, Component.Ready,
            "Tasks page failed to load: " + component.errorString());
        testCase.page = component.createObject(null);
        verify(testCase.page !== null, "Tasks page failed to instantiate");
    }

    function cleanup() {
        if (testCase.page !== null) testCase.page.destroy();
        testCase.page = null;

        tryCompare(GoogleTasks, "syncing", false, 5000);
        tryCompare(MongoTasks, "syncing", false, 5000);
        GoogleTasks.cliPath = testCase.savedGoogleCli;
        GoogleTasks.clientFilePath = testCase.savedGoogleClient;
        GoogleTasks.tokenFilePath = testCase.savedGoogleToken;
        GoogleTasks.mirrorFilePath = testCase.savedGoogleMirror;
        MongoTasks.cliPath = testCase.savedMongoCli;
        MongoTasks.configFilePath = testCase.savedMongoConfig;
        MongoTasks.mirrorFilePath = testCase.savedMongoMirror;
        GoogleTasks.refresh();
        tryCompare(GoogleTasks, "syncing", false, 5000);
        MongoTasks.refresh();
        tryCompare(MongoTasks, "syncing", false, 5000);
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

    function test_page_exposes_import_buttons_and_status_for_both_backends() {
        const googleButton = testCase.page.googleTasksImportButtonItem;
        const mongoButton = testCase.page.mongoTasksImportButtonItem;
        verify(googleButton !== undefined && googleButton !== null,
            "the Google Tasks import-button alias is missing");
        verify(mongoButton !== undefined && mongoButton !== null,
            "the MongoDB import-button alias is missing");
        compare(googleButton.objectName, "googleTasksImportButton");
        compare(mongoButton.objectName, "mongoTasksImportButton");
        compare(googleButton.buttonText, "Import local tasks now");
        compare(mongoButton.buttonText, "Import local tasks now");

        const googleStatus = testCase.page.googleTasksImportStatusItem;
        const mongoStatus = testCase.page.mongoTasksImportStatusItem;
        verify(googleStatus !== undefined && googleStatus !== null,
            "the Google Tasks import-status alias is missing");
        verify(mongoStatus !== undefined && mongoStatus !== null,
            "the MongoDB import-status alias is missing");
        verify(String(googleStatus.text).indexOf("Google Tasks") >= 0,
            "the Google import status must name its backend");
        verify(String(mongoStatus.text).indexOf("MongoDB") >= 0,
            "the MongoDB import status must name its backend");
    }

    function test_google_import_button_routes_import_local_with_todo_path() {
        testCase.page.googleTasksImportButtonItem.clicked();
        tryCompare(GoogleTasks, "syncing", false, 5000);

        compare(GoogleTasks.lastCommand, "import-local");
        verify(GoogleTasks.lastArgs.indexOf("--local-todo") >= 0,
            "import-local must request local import");
        verify(GoogleTasks.lastArgs.indexOf(GoogleTasks.localTodoPath) >= 0,
            "import-local must carry the configured local todo path");
    }

    function test_mongo_import_button_routes_import_local_with_todo_path() {
        testCase.page.mongoTasksImportButtonItem.clicked();
        tryCompare(MongoTasks, "syncing", false, 5000);

        compare(MongoTasks.lastCommand, "import-local");
        verify(MongoTasks.lastArgs.indexOf("--local-todo") >= 0,
            "import-local must request local import");
        verify(MongoTasks.lastArgs.indexOf(MongoTasks.localTodoPath) >= 0,
            "import-local must carry the configured local todo path");
    }
}
