#!/usr/bin/env python3
"""Explicit-prefix results must survive the All-tab caps.

The tab design says an explicit operator (``;``, ``>``, ``?`` and friends)
keeps its current behaviour, while ordinary command results stay hidden in
All. With ``commands: 0`` the two must be told apart.
"""

import json
import subprocess
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
HELPER = REPO / "modules/common/functions/LauncherTabs.js"

NODE_SCRIPT = r"""
const fs = require('fs');
const vm = require('vm');
const code = fs.readFileSync(process.argv[1], 'utf8');
const ctx = {};
vm.createContext(ctx);
vm.runInContext(code, ctx);
const entries = [
  { name: 'an-app', category: 'apps' },
  { name: 'explicit-clipboard', category: 'commands', explicitPrefix: true },
  { name: 'ordinary-command', category: 'commands' }
];
const caps = { apps: 6, commands: 0, folders: 3, media: 3, links: 0 };
const enabled = ['apps', 'commands', 'folders', 'media', 'links'];
const selected = ctx.selectTabResults(entries, 'all', caps, enabled, 15);
process.stdout.write(JSON.stringify(selected.map(entry => entry.name)));
"""


class ExplicitPrefixTests(unittest.TestCase):
    def test_explicit_prefix_result_is_kept_in_all_tab(self):
        result = subprocess.run(
            ["node", "-e", NODE_SCRIPT, str(HELPER)],
            capture_output=True,
            text=True,
            check=True,
        )
        self.assertEqual(json.loads(result.stdout), ["an-app", "explicit-clipboard"])

    def test_explicit_prefix_result_is_kept_in_dedicated_tab(self):
        script = NODE_SCRIPT.replace("'all'", "'commands'")
        result = subprocess.run(
            ["node", "-e", script, str(HELPER)],
            capture_output=True,
            text=True,
            check=True,
        )
        self.assertEqual(
            json.loads(result.stdout),
            ["explicit-clipboard", "ordinary-command"],
        )


if __name__ == "__main__":
    unittest.main()
