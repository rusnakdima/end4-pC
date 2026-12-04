"""Keybind keycode emission: binds must follow the physical key on any layout."""
import json
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GENERATOR = ROOT / "scripts/hyprland/generate_keybinds.py"
CATALOG = ROOT / "defaults/hyprland/keybinds.json"
AUDIT = ROOT / "scripts/diagnostics/keybind-audit.py"

sys.path.insert(0, str(ROOT / "scripts/hyprland"))
import generate_keybinds as gen  # noqa: E402

LAYOUT_DEPENDENT = (
    set("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    | set("0123456789")
    | {"Period", "Comma", "Slash", "Equal", "Minus", "BracketLeft",
       "BracketRight", "Backslash", "Semicolon", "Apostrophe", "Grave"}
)


def generated_lua():
    tmp = tempfile.mkdtemp(prefix="keybind-keycodes-")
    try:
        main = Path(tmp) / "main.lua"
        custom = Path(tmp) / "custom.lua"
        commands = Path(tmp) / "commands.json"
        subprocess.run(
            [sys.executable, str(GENERATOR), "--catalog", str(CATALOG),
             "--main-out", str(main), "--custom-out", str(custom),
             "--commands-out", str(commands)],
            check=True, capture_output=True, text=True,
        )
        return main.read_text() + custom.read_text()
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def first_args(lua):
    """Emitted (non-comment) bind combos, including raw statements."""
    out = []
    for line in lua.splitlines():
        stripped = line.strip()
        if stripped.startswith("--") or not stripped.startswith("hl.bind("):
            continue
        match = re.match(r'hl\.bind\("([^"]+)"', stripped)
        if match:
            out.append(match.group(1))
    return out


def final_token(combo):
    return [part.strip() for part in combo.split("+") if part.strip()][-1]


class KeycodeMapTests(unittest.TestCase):
    def test_letters_and_digits_use_xkb_keycodes(self):
        self.assertEqual(gen.keycode_combo("SUPER + E"), "SUPER + code:26")
        self.assertEqual(gen.keycode_combo("SUPER + SHIFT + S"), "SUPER + SHIFT + code:39")
        self.assertEqual(gen.keycode_combo("SUPER + 1"), "SUPER + code:10")
        self.assertEqual(gen.keycode_combo("SUPER + 0"), "SUPER + code:19")

    def test_punctuation_uses_xkb_keycodes(self):
        self.assertEqual(gen.keycode_combo("SUPER + BracketLeft"), "SUPER + code:34")
        self.assertEqual(gen.keycode_combo("SUPER + Equal"), "SUPER + code:21")
        self.assertEqual(gen.keycode_combo("SUPER + Apostrophe"), "SUPER + code:48")

    def test_layout_independent_keys_are_untouched(self):
        for combo in ("ALT + SPACE", "SUPER + Return", "XF86AudioRaiseVolume",
                      "mouse:273", "SUPER + code:82", "CTRL + Print"):
            self.assertEqual(gen.keycode_combo(combo), combo)


class GeneratedLuaTests(unittest.TestCase):
    def test_letter_bind_is_emitted_as_a_keycode(self):
        lua = generated_lua()
        self.assertIn('hl.bind("SUPER + code:26", hl.dsp.global("quickshell:runCommand:apps-4")', lua)
        self.assertNotIn('hl.bind("SUPER + E"', lua)

    def test_raw_letter_and_digit_binds_are_emitted_as_keycodes(self):
        lua = generated_lua()
        self.assertIn('hl.bind("CTRL + SUPER + code:27"', lua)
        # The workspace-focus keysym series is shadowed by the later
        # workspace-switch code series; the active digit binds are keycodes.
        self.assertIn('hl.bind("SUPER + code:" .. 10', lua)
        self.assertIn('hl.bind("SUPER + ALT + code:10"', lua)

    def test_workspace_focus_uses_physical_digit_keycodes(self):
        lua = generated_lua()
        for keycode in range(10, 20):
            self.assertIn(f'hl.bind("SUPER + code:{keycode}", function()', lua)
        self.assertNotIn('hl.bind("SUPER + " .. (1 % 10)', lua)

    def test_no_layout_dependent_keysyms_remain_in_generated_binds(self):
        lua = generated_lua()
        offenders = []
        for combo in first_args(lua):
            token = final_token(combo)
            if token in LAYOUT_DEPENDENT:
                offenders.append(combo)
        self.assertEqual(offenders, [], f"layout-dependent combos emitted: {offenders}")


class AuditKeycodeTests(unittest.TestCase):
    def test_combo_key_maps_latin_keys_to_live_keycodes(self):
        import importlib.util
        spec = importlib.util.spec_from_file_location("keybind_audit", AUDIT)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        self.assertEqual(module.combo_key("SUPER + E"), (64, 26))
        self.assertEqual(module.combo_key("SUPER + SHIFT + S"), (65, 39))
        self.assertEqual(module.live_key({"modmask": 64, "key": "", "keycode": 26}), (64, 26))


if __name__ == "__main__":
    unittest.main()
