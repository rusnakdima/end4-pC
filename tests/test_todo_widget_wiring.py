import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
WIDGET = ROOT / "modules" / "ii" / "sidebarRight" / "todo" / "TodoWidget.qml"
ROW = ROOT / "modules" / "ii" / "sidebarRight" / "todo" / "GoogleTasksAccountRow.qml"


class TodoWidgetWiringTest(unittest.TestCase):
    def test_account_row_has_google_tasks_object_names(self):
        text = ROW.read_text(encoding="utf-8")
        for name in (
            "googleTasksStatusLabel",
            "googleTasksLoginButton",
            "googleTasksSyncButton",
            "googleTasksListCombo",
        ):
            with self.subTest(name=name):
                self.assertIn(f'objectName: "{name}"', text)

    def test_account_row_binds_to_todo(self):
        row = ROW.read_text(encoding="utf-8")
        self.assertIn("Todo.backend", row)
        self.assertIn("root.googleConnected", row)
        self.assertIn("Todo.currentListId", row)
        self.assertIn("Todo.lists", row)
        self.assertIn("Todo.loginRemote()", row)
        self.assertIn("Todo.syncRemote()", row)

    def test_widget_no_longer_embeds_backend_account_rows(self):
        widget = WIDGET.read_text(encoding="utf-8")
        for row in ("GoogleTasksAccountRow {}", "MongoTasksAccountRow {}"):
            with self.subTest(row=row):
                self.assertNotIn(row, widget)

    def test_widget_links_to_tasks_settings_page(self):
        widget = WIDGET.read_text(encoding="utf-8")
        self.assertIn('GlobalStates.settingsTarget = { page: "tasks" }', widget)
        self.assertIn("GlobalStates.settingsOpen = true", widget)


if __name__ == "__main__":
    unittest.main()
