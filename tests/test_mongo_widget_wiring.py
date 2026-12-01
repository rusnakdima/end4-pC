import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
WIDGET = ROOT / "modules" / "ii" / "sidebarRight" / "todo" / "TodoWidget.qml"
ROW = ROOT / "modules" / "ii" / "sidebarRight" / "todo" / "MongoTasksAccountRow.qml"


class MongoWidgetWiringTest(unittest.TestCase):
    def test_account_row_has_mongo_tasks_object_names(self):
        text = ROW.read_text(encoding="utf-8")
        for name in (
            "mongoTasksStatusLabel",
            "mongoTasksConnectButton",
            "mongoTasksDisconnectButton",
            "mongoTasksListCombo",
        ):
            with self.subTest(name=name):
                self.assertIn(f'objectName: "{name}"', text)

    def test_widget_embeds_mongo_account_row_and_row_binds_to_todo(self):
        widget = WIDGET.read_text(encoding="utf-8")
        row = ROW.read_text(encoding="utf-8")
        self.assertIn("MongoTasksAccountRow {", widget)
        self.assertIn("Todo.secondaryBackend", row)
        self.assertIn("Todo.currentListId", row)
        self.assertIn("Todo.lists", row)
        self.assertIn("Todo.loginSecondary()", row)
        self.assertIn("Todo.logoutSecondary()", row)