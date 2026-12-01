"""Static pins for MongoTasks service boot wiring."""

from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
SERVICE = ROOT / "services" / "MongoTasks.qml"


class MongoTasksServicePinsTest(unittest.TestCase):
    def test_service_refreshes_on_startup(self):
        text = SERVICE.read_text(encoding="utf-8")
        self.assertIn("Component.onCompleted: root.refresh()", text)

    def test_service_has_matching_seams(self):
        text = SERVICE.read_text(encoding="utf-8")
        for name in ("cliPath", "configFilePath", "mirrorFilePath"):
            self.assertIn(f"property string {name}:", text)