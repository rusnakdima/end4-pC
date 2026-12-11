import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
INDICATOR = ROOT / "modules" / "ii" / "bar" / "HyprlandXkbIndicator.qml"
WAFFLE_BUTTON = ROOT / "modules" / "waffle" / "bar" / "KeyboardLayoutButton.qml"
HYPR_CONFIG = ROOT / "services" / "HyprlandConfig.qml"
LAYOUTS = ROOT / "services" / "KeyboardLayouts.qml"
HYPR_INPUT_PAGE = ROOT / "modules" / "ii" / "settings" / "pages" / "HyprlandInput.qml"
BAR_CONFIG_PAGE = ROOT / "modules" / "ii" / "settings" / "pages" / "BarConfig.qml"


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

    def test_settings_pages_switch_layout_via_set_keyboard_layout(self):
        hypr_input = HYPR_INPUT_PAGE.read_text()
        self.assertIn("setKeyboardLayout(", hypr_input)
        self.assertNotIn('HyprlandConfig.set("input:kb_layout"', hypr_input,
                         "plain --set keeps the old active group by name")
        bar_config = BAR_CONFIG_PAGE.read_text()
        self.assertIn("setKeyboardLayout(", bar_config)

    def test_bar_apply_layout_does_not_rewrite_kb_layout_leaf(self):
        for path in (INDICATOR, WAFFLE_BUTTON):
            text = path.read_text()
            self.assertNotIn("Config.options.hyprland.input.kbLayout = applied", text,
                             f"{path.name}: setKeyboardLayout already writes both leaves")

    def test_keyboard_layouts_react_to_activelayout_events(self):
        text = LAYOUTS.read_text()
        self.assertIn("activelayout", text,
                      "indicator must refresh on the Hyprland activelayout event, not only on poll")

    def test_set_keyboard_layout_resolves_device_when_unknown(self):
        text = HYPR_CONFIG.read_text()
        self.assertIn("hyprctl devices -j", text,
                      "device must be resolved inside the switch command when not yet known")
