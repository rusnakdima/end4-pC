import importlib.util
import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "defaults/hyprland/keybinds.json"
GENERATOR = ROOT / "scripts/hyprland/generate_keybinds.py"
SERVICE = ROOT / "services/GeneratedCommandShortcuts.qml"


class Xf86RepeatMetadataTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.binds = {
            b["id"]: b for b in json.loads(CATALOG.read_text())["binds"]
        }
        cls.service = SERVICE.read_text()

    def test_xf86_commands_are_marked_repeatable(self):
        for cid in ("bind-19", "bind-20", "bind-21", "bind-22"):
            with self.subTest(cid=cid):
                self.assertIs(self.binds[cid]["dispatch"].get("repeatable"), True)

    def test_brightness_binds_do_not_fall_back_to_global_brightnessctl(self):
        for cid in ("bind-19", "bind-20"):
            with self.subTest(cid=cid):
                self.assertNotIn(
                    "brightnessctl", self.binds[cid]["dispatch"]["command"]
                )

    def test_generator_propagates_repeatable_into_commands_json(self):
        spec = importlib.util.spec_from_file_location(
            "generate_keybinds", str(GENERATOR)
        )
        generator = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(generator)
        commands = {}
        generator.render_bind(dict(self.binds["bind-19"]), commands)
        self.assertIs(commands["bind-19"].get("repeatable"), True)

    def test_reload_preserves_repeatable_metadata(self):
        start = self.service.index("const parsed = {};")
        end = self.service.index("const signature", start)
        block = self.service[start:end]
        self.assertIn("repeatable: entry.repeatable === true", block)

    def test_repeatable_ids_derive_from_command_metadata(self):
        line = self._repeatable_ids_line()
        self.assertIn("Object.keys", line)
        self.assertIn("repeatable === true", line)

    def _repeatable_ids_line(self):
        return next(
            line for line in self.service.splitlines() if "repeatableIds" in line
        )

    def test_repeatable_ids_keep_safety_net_when_commands_are_stale(self):
        # A checked-in/stale generated-commands.json has no `repeatable` flag,
        # so metadata alone would silently disable hold-to-repeat. The four
        # XF86 bridges must stay repeatable regardless of the file version.
        line = self._repeatable_ids_line()
        for cid in ("bind-19", "bind-20", "bind-21", "bind-22"):
            with self.subTest(cid=cid):
                self.assertIn('"' + cid + '"', line)
        self.assertIn("Object.keys", line)
        self.assertIn("repeatable === true", line)

    def test_repeat_timer_stops_when_held_id_is_cleared(self):
        start = self.service.index("id: repeatTimer")
        block = self.service[start:self.service.index("\n        }", start)]
        self.assertIn('root.heldRepeatId === ""', block)
        self.assertIn("repeatTimer.stop()", block)
