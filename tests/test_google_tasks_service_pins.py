"""Static pins for GoogleTasks service boot and local task import wiring."""

import pathlib
import unittest

SERVICE = (
    pathlib.Path(__file__).resolve().parents[1]
    / "services"
    / "GoogleTasks.qml"
)


class GoogleTasksServicePinsTest(unittest.TestCase):
    def test_service_refreshes_on_startup(self):
        text = SERVICE.read_text(encoding="utf-8")
        self.assertIn("Component.onCompleted: root.refresh()", text)

    def test_sync_passes_local_todo_path(self):
        text = SERVICE.read_text(encoding="utf-8")
        self.assertIn('property string localTodoPath:', text)
        self.assertIn('"--local-todo", root.localTodoPath', text)


if __name__ == "__main__":
    unittest.main()
