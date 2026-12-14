#!/usr/bin/env python3
"""Per-bind combo overrides on raw keybinds.

Raw binds emit their stored Lua verbatim, so a combo override rewrites the
combo literal of the first ``hl.bind(`` call only. Dynamic literals
(``"SUPER + ALT + code:" .. 87``) cannot be rewritten and must be rejected
during validation instead of producing broken Lua.
"""

import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GENERATOR = ROOT / "scripts/hyprland/generate_keybinds.py"
CATALOG = ROOT / "defaults/hyprland/keybinds.json"

sys.path.insert(0, str(ROOT / "scripts/hyprland"))
import generate_keybinds as gen  # noqa: E402
import validate_keybind_catalog as validator  # noqa: E402


def load_catalog():
    return json.loads(CATALOG.read_text(encoding="utf-8"))


def catalog_bind(catalog, bind_id):
    return next(b for b in catalog["binds"] if b["id"] == bind_id)


class RewriteRawComboFullTests(unittest.TestCase):
    def test_uses_layout_aware_emission_and_keeps_the_rest_byte_for_byte(self):
        code = ('hl.bind("SUPER + code:20", function() zoomfunction(-0.3) end, '
                '{ repeating = true, description = "Screen: Zoom out" })')
        out = gen.rewrite_raw_combo_full(code, "SUPER + SHIFT + X")
        self.assertEqual(
            out,
            'hl.bind("SUPER + SHIFT + code:53", function() zoomfunction(-0.3) end, '
            '{ repeating = true, description = "Screen: Zoom out" })')

    def test_layout_independent_key_is_kept_as_written(self):
        code = 'hl.bind("SUPER + Return", hl.dsp.exec_cmd("kitty"), nil)'
        self.assertEqual(
            gen.rewrite_raw_combo_full(code, "ALT + F5"),
            'hl.bind("ALT + F5", hl.dsp.exec_cmd("kitty"), nil)')

    def test_only_the_first_hl_bind_literal_is_rewritten(self):
        code = ('hl.bind("SUPER + Return", hl.dsp.exec_cmd("kitty"), nil)\n'
                'hl.bind("SUPER + T", hl.dsp.exec_cmd("foot"), nil)')
        out = gen.rewrite_raw_combo_full(code, "CTRL + Q")
        self.assertTrue(
            out.startswith('hl.bind("CTRL + code:24", hl.dsp.exec_cmd("kitty"), nil)\n'),
            out)
        self.assertIn('hl.bind("SUPER + T"', out)

    def test_dynamic_literal_is_refused(self):
        code = 'hl.bind("SUPER + ALT + code:" .. 87, function() end)'
        with self.assertRaises(ValueError) as ctx:
            gen.rewrite_raw_combo_full(code, "SUPER + SHIFT + X")
        self.assertIn("dynamic", str(ctx.exception))

    def test_code_without_a_bind_call_is_refused(self):
        with self.assertRaises(ValueError):
            gen.rewrite_raw_combo_full("-- no bind here", "SUPER + X")


class ValidateOverlayRawTests(unittest.TestCase):
    def setUp(self):
        self.catalog = load_catalog()

    def errors(self, bind_id, combo, **extra):
        overlay = {"overrides": {bind_id: dict({"combo": combo}, **extra)}}
        return gen.validate_overlay(self.catalog, overlay)

    def test_static_raw_overrides_are_accepted(self):
        # Plain literal and static series members both have a static literal.
        for bind_id in ("apps", "screen", "bind-26", "window-24", "workspace"):
            self.assertEqual(self.errors(bind_id, "SUPER + SHIFT + X"), [], bind_id)

    def test_dynamic_raw_override_is_rejected_with_a_clear_error(self):
        for bind_id in ("window-34", "workspace-11"):
            errs = self.errors(bind_id, "SUPER + SHIFT + X")
            self.assertEqual(len(errs), 1, (bind_id, errs))
            self.assertIn(bind_id, errs[0])
            self.assertIn("dynamic raw combo", errs[0])

    def test_unknown_raw_id_keeps_the_unknown_id_error(self):
        errs = self.errors("does-not-exist", "SUPER + X")
        self.assertTrue(any("unknown bind id" in e for e in errs), errs)


class MergedRawBindTests(unittest.TestCase):
    def setUp(self):
        self.catalog = load_catalog()

    def merged(self, overlay):
        return {b["id"]: b for b in gen.merged_binds(self.catalog, overlay)}

    def test_combo_override_rewrites_the_static_raw_statement(self):
        merged = self.merged({"overrides": {"apps": {"combo": "SUPER + SHIFT + X"}}})
        apps = merged["apps"]
        self.assertEqual(apps["combo"], "SUPER + SHIFT + X")
        self.assertEqual(
            apps["code"],
            'hl.bind("SUPER + SHIFT + code:53", hl.dsp.exec_cmd("kitty", '
            '{ tile = true, fullscreen = false, fullscreen_state = "0" }), '
            '{ description = "App: Terminal" })')

    def test_other_override_fields_do_not_touch_raw_code(self):
        original = catalog_bind(self.catalog, "apps")["code"]
        merged = self.merged({"overrides": {"apps": {"description": "Renamed"}}})
        self.assertEqual(merged["apps"]["code"], original)
        self.assertEqual(merged["apps"]["description"], "Renamed")

    def test_enabled_false_still_drops_the_bind(self):
        merged = self.merged(
            {"overrides": {"apps": {"combo": "SUPER + SHIFT + X", "enabled": False}}})
        self.assertNotIn("apps", merged)

    def test_combo_override_wins_over_the_series_modifier_rewrite(self):
        merged = self.merged({
            "overrides": {"window-24": {"combo": "SUPER + SHIFT + H"}},
            "seriesOverrides": {"window-send-workspace-plain": {"mods": "CTRL"}},
        })
        window = merged["window-24"]
        self.assertEqual(window["combo"], "SUPER + SHIFT + H")
        self.assertTrue(
            window["code"].startswith('hl.bind("SUPER + SHIFT + code:43", function()'),
            window["code"])
        # The function body is preserved byte-for-byte.
        self.assertIn("workspace_in_group(1)", window["code"])

    def test_series_mods_still_apply_without_a_per_bind_override(self):
        # Dynamic series member: the prefix is rewritten, the `.. 10` suffix
        # (and therefore the key) is untouched -- the pre-existing behavior.
        merged = self.merged(
            {"seriesOverrides": {"window-send-workspace": {"mods": "CTRL"}}})
        window = merged["window-56"]
        self.assertEqual(window["combo"], "CTRL + code:10")
        self.assertTrue(
            window["code"].startswith('hl.bind("CTRL + code:" .. 10, function()'),
            window["code"])

    def test_merged_validation_accepts_the_rewritten_raw_bind(self):
        overlay = {"overrides": {
            "apps": {"combo": "SUPER + SHIFT + X"},
            "window-24": {"combo": "SUPER + SHIFT + H"},
        }}
        self.assertEqual(gen.validate_overlay(self.catalog, overlay), [])
        merged = gen.merged_binds(self.catalog, overlay)
        subset = [b for b in merged if b["id"] in ("apps", "window-24")]
        errors = []
        validator.check_code(subset, errors)
        self.assertEqual(errors, [])


class GeneratedRawOverrideTests(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="keybind-raw-"))
        self.addCleanup(shutil.rmtree, self.tmp, True)

    def generate(self, overlay):
        ov_path = self.tmp / "overlay.json"
        ov_path.write_text(json.dumps(overlay), encoding="utf-8")
        main = self.tmp / "main.lua"
        custom = self.tmp / "custom.lua"
        proc = subprocess.run(
            [sys.executable, str(GENERATOR), "--catalog", str(CATALOG),
             "--overlay", str(ov_path), "--main-out", str(main),
             "--custom-out", str(custom)],
            capture_output=True, text=True)
        return proc, main, custom

    def test_generated_lua_has_the_new_combo_and_parses(self):
        proc, main, custom = self.generate(
            {"overrides": {"apps": {"combo": "SUPER + SHIFT + X"},
                           "screen": {"combo": "SUPER + SHIFT + Y"}}})
        self.assertEqual(proc.returncode, 0, proc.stderr)
        lua = main.read_text(encoding="utf-8") + custom.read_text(encoding="utf-8")
        self.assertIn('hl.bind("SUPER + SHIFT + code:53", hl.dsp.exec_cmd("kitty"', lua)
        self.assertIn('hl.bind("SUPER + SHIFT + code:29", function() zoomfunction(-0.3)', lua)
        self.assertNotIn('hl.bind("SUPER + Return"', lua)
        luac = shutil.which("luac")
        if not luac:
            self.skipTest("luac not on PATH")
        lint = subprocess.run([luac, "-p", str(main), str(custom)],
                              capture_output=True, text=True)
        self.assertEqual(lint.returncode, 0, lint.stderr)

    def test_dynamic_raw_override_is_rejected_by_the_generator(self):
        proc, _, _ = self.generate(
            {"overrides": {"window-34": {"combo": "SUPER + SHIFT + X"}}})
        self.assertEqual(proc.returncode, 2)
        self.assertIn("dynamic raw combo", proc.stderr)


if __name__ == "__main__":
    unittest.main()
