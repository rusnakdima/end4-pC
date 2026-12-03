#!/usr/bin/env python3
"""Pure config layer helper tests, run against the real JS module via Node."""

import json
import subprocess
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
HELPER = REPO / "modules/common/functions/ConfigLayers.js"

RUNNER = r"""
const fs = require('fs');
const vm = require('vm');
const src = fs.readFileSync(process.argv[1], 'utf8')
  .replace(/^\.pragma\s+library\s*$/m, '');
const ctx = {};
vm.createContext(ctx);
vm.runInContext(src, ctx);
const system = { search: { prefix: { clipboard: ';', math: '=' },
  openWith: { video: '' } }, pinned: ['a', 'b'], nested: { keep: 1, change: 1 } };
const user = { search: { prefix: { clipboard: '!' } },
  pinned: ['x'], nested: { change: 2 } };
console.log(JSON.stringify({
  merge: ctx.deepMerge(system, user),
  diff: ctx.diffFromSystem(system, ctx.deepMerge(system, user)),
  same: ctx.diffFromSystem(system, system),
  has: ctx.hasPath(system, 'search.prefix.clipboard'),
  missing: ctx.hasPath(system, 'search.prefix.nope')
}));
"""


class ConfigLayersTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        result = subprocess.run(
            ["node", "-e", RUNNER, str(HELPER)],
            capture_output=True, text=True, check=True,
        )
        cls.data = json.loads(result.stdout)

    def test_nested_object_override(self):
        self.assertEqual(self.data["merge"]["search"]["prefix"],
                         {"clipboard": "!", "math": "="})
        self.assertEqual(self.data["merge"]["nested"], {"keep": 1, "change": 2})

    def test_user_list_replaces_system_list(self):
        self.assertEqual(self.data["merge"]["pinned"], ["x"])

    def test_diff_contains_only_changed_keys(self):
        self.assertEqual(self.data["diff"], {
            "search": {"prefix": {"clipboard": "!"}},
            "pinned": ["x"],
            "nested": {"change": 2},
        })
        self.assertEqual(self.data["same"], {})

    def test_has_path(self):
        self.assertTrue(self.data["has"])
        self.assertFalse(self.data["missing"])


if __name__ == "__main__":
    unittest.main()
