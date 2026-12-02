import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
INDICATOR = ROOT / "modules" / "ii" / "bar" / "HyprlandXkbIndicator.qml"
HYPR_CONFIG = ROOT / "services" / "HyprlandConfig.qml"
LAYOUTS = ROOT / "services" / "KeyboardLayouts.qml"


class KeyboardLayoutWheelWiring(unittest.TestCase):
    def test_indicator_cycles_layouts_on_mouse_wheel(self):
        text = INDICATOR.read_text()
        self.assertIn('import "../../common/functions/KeyboardLayoutCycle.js"', text)
        self.assertIn("onWheel:", text, "layout chip must react to the mouse wheel")
        self.assertIn("angleDelta.y < 0", text, "scroll down must advance to the next layout")
        self.assertIn("KeyboardLayoutCycle.nextCode(", text)
        self.assertIn("root.applyLayout(", text, "wheel must use the same selector as the menu")

    def test_layout_switch_forces_the_active_group(self):
        text = HYPR_CONFIG.read_text()
        self.assertIn("--set input:kb_layout", text, "the new order must still be persisted")
        self.assertIn("&& hyprctl switchxkblayout", text, (
            "a reorder keeps the old group active by name, so the group must be forced after it"
        ))

    def test_keyboard_layouts_exposes_the_main_keyboard_name(self):
        text = LAYOUTS.read_text()
        self.assertIn("property string mainDeviceName", text)
        self.assertIn("active.name", text, "the device name comes from the main keyboard in devices -j")
