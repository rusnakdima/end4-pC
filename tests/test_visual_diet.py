import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CONFIG = ROOT / "modules/common/Config.qml"
SYSTEM_CONFIG = ROOT / "defaults/system-config.json"


class VisualDietTest(unittest.TestCase):
    def test_config_default_uses_external_player(self):
        self.assertIn("property bool inShellVideo: false", CONFIG.read_text())

    def test_system_config_default_uses_external_player(self):
        data = json.loads(SYSTEM_CONFIG.read_text())
        self.assertIs(data["background"]["inShellVideo"], False)


if __name__ == "__main__":
    unittest.main()
