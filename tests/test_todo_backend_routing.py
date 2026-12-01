"""Static pins for Todo multi-backend routing."""

from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
TODO = ROOT / "services" / "Todo.qml"


class TodoBackendRoutingTest(unittest.TestCase):
    def test_todo_declares_secondary_backend_and_active_selection(self):
        text = TODO.read_text(encoding="utf-8")
        self.assertIn("property var secondaryBackend: MongoTasks", text)
        self.assertIn("readonly property var activeBackend:", text)
        self.assertIn("root.backend !== null && root.backend.connected === true", text)
        self.assertIn("root.secondaryBackend !== null && root.secondaryBackend.connected === true", text)

    def test_todo_routes_mutations_to_active_backend(self):
        text = TODO.read_text(encoding="utf-8")
        self.assertIn("root.activeBackend.addTask(item.content ?? \"\")", text)
        self.assertIn("root.activeBackend.addTask(desc)", text)
        self.assertIn("root.activeBackend.setDone(index, done)", text)
        self.assertIn("root.activeBackend.deleteTask(index)", text)
        self.assertIn("root.activeBackend.currentListTasks", text)