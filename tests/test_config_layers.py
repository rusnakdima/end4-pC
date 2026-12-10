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
  runtimeDiff: ctx.diffFromSystem({ a: '@runtime:X' }, { a: '/home/u/Videos' }),
  runtimeNested: ctx.diffFromSystem(
    { g: { a: '@runtime:X', b: 1 } },
    { g: { a: '/home/u/Videos', b: 2 } }),
  runtimeResolvedSame: ctx.diffFromSystem(
    { a: '@runtime:X' }, { a: '/home/u/Videos' }, { '@runtime:X': '/home/u/Videos' }),
  runtimeResolvedCustom: ctx.diffFromSystem(
    { a: '@runtime:X' }, { a: '/home/u/Clips' }, { '@runtime:X': '/home/u/Videos' }),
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

    def test_runtime_marker_defaults_are_never_diffed(self):
        # Without resolved defaults a marker is skipped entirely: the
        # machine-derived default must not turn into a stale override.
        self.assertEqual(self.data["runtimeDiff"], {})
        # Ordinary leaves next to a marker are still diffed normally.
        self.assertEqual(self.data["runtimeNested"], {"g": {"b": 2}})

    def test_runtime_marker_custom_value_survives_the_diff(self):
        # Regression: syncs/reloads dropped user choices for marker keys
        # (e.g. a custom screenshot/recording path) because the diff skipped
        # them unconditionally. With the resolved default known, only the
        # untouched default is omitted; an explicit choice persists.
        self.assertEqual(self.data["runtimeResolvedSame"], {})
        self.assertEqual(self.data["runtimeResolvedCustom"], {"a": "/home/u/Clips"})

    def test_has_path(self):
        self.assertTrue(self.data["has"])
        self.assertFalse(self.data["missing"])

    def test_strip_meta_removes_qml_object_names(self):
        runner = (
            "const fs=require('fs'),vm=require('vm');"
            "const src=fs.readFileSync(process.argv[1],'utf8').replace(/^\\.pragma\\s+library\\s*$/m,'');"
            "const ctx={};vm.createContext(ctx);vm.runInContext(src,ctx);"
            "process.stdout.write(JSON.stringify(ctx.stripMeta({"
            "objectName:'adapter',keep:1,child:{objectName:'x',v:2}})));"
        )
        result = subprocess.run(
            ["node", "-e", runner, str(HELPER)],
            capture_output=True, text=True, check=True,
        )
        self.assertEqual(json.loads(result.stdout), {"keep": 1, "child": {"v": 2}})


if __name__ == "__main__":
    unittest.main()
