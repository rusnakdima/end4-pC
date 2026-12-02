#!/usr/bin/env python3
"""Offline checks for the Billing window visibility rule and keybind.

Run with: python3 -m unittest tests.test_billing_window -v
"""

import json
import os
import unittest

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CATALOG = os.path.join(REPO, "defaults", "hyprland", "keybinds.json")
SNIPPET = os.path.join(REPO, "defaults", "hyprland", "keybinds-snippet.lua")

CLASS_REGEX = "^kz-asdc-corba-clients-base-MainGUIApp$"
COMBO = "SUPER + ALT + B"
BIND_ID = "billing-to-current"


class BillingWindowTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with open(CATALOG, encoding="utf-8") as fh:
            cls.catalog = json.load(fh)
        with open(SNIPPET, encoding="utf-8") as fh:
            cls.snippet = fh.read()

    def test_custom_preamble_declares_billing_window_rule(self):
        preamble = "".join(self.catalog["customPreamble"])
        self.assertIn("end4-pc billing window visibility", preamble.lower())
        self.assertIn(CLASS_REGEX, preamble)
        self.assertIn("float = true, center = true", preamble)

    def test_bind_is_custom_source_and_raw(self):
        matches = [
            entry for entry in self.catalog["binds"]
            if entry.get("id") == BIND_ID
        ]
        self.assertEqual(len(matches), 1)
        bind = matches[0]
        self.assertEqual(bind["combo"], COMBO)
        self.assertEqual(bind["source"], "custom")
        self.assertEqual(bind["dispatch"]["kind"], "raw")
        self.assertEqual(
            bind["description"], "Window: Bring Billing to active workspace"
        )

    def test_bind_uses_all_three_dispatches(self):
        bind = next(
            entry for entry in self.catalog["binds"]
            if entry.get("id") == BIND_ID
        )
        code = bind["dispatch"]["code"]
        self.assertIn("hl.dsp.window.move(", code)
        self.assertIn("hl.get_active_workspace()", code)
        self.assertIn("hl.dsp.focus(", code)
        self.assertIn("hl.dsp.window.center()", code)
        self.assertEqual(code.count("hl.dispatch("), 3)

    def test_catalog_centers_window_after_open(self):
        preamble = "".join(self.catalog["customPreamble"])
        self.assertIn("function end4pc_billing_on_open(w)", preamble)
        self.assertIn('hl.on("window.open", end4pc_billing_on_open)', preamble)
        self.assertIn("hl.dsp.window.center({ window = w })", preamble)
        self.assertIn("hl.get_active_workspace()", preamble)
        self.assertIn("hl.timer(", preamble)
        self.assertIn('type = "oneshot"', preamble)
        self.assertIn("timeout = 1500", preamble)

    def test_snippet_mirrors_rule_and_bind(self):
        self.assertIn("end4-pc billing window visibility", self.snippet.lower())
        self.assertIn(CLASS_REGEX, self.snippet)
        self.assertIn("float = true, center = true", self.snippet)
        self.assertIn('hl.bind("' + COMBO + '"', self.snippet)
        block = self.snippet.split(
            "-- >>> end4-pC billing window visibility", 1
        )[1]
        self.assertIn('hl.on("window.open", end4pc_billing_on_open)', block)
        self.assertIn("hl.timer(", block)
        self.assertIn("timeout = 1500", block)
        bind_code = block.split('hl.bind("' + COMBO + '"', 1)[1]
        self.assertEqual(bind_code.count("hl.dispatch("), 3)

    def test_combo_is_not_used_by_another_bind(self):
        combos = [
            entry["combo"] for entry in self.catalog["binds"]
            if entry.get("id") != BIND_ID
        ]
        self.assertNotIn(COMBO, combos)


if __name__ == "__main__":
    unittest.main()
