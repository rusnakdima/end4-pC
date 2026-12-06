import shutil
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LEVENDIST = ROOT / "modules/common/functions/levendist.js"

RUNNER = r"""
const fs = require('fs');
const vm = require('vm');
const code = fs.readFileSync(process.argv[1], 'utf8');
const ctx = { console };
vm.createContext(ctx);
vm.runInContext(code + '\nthis.computeScore = computeScore; this.computeTextMatchScore = computeTextMatchScore;', ctx);

const mode = process.argv[2];
if (mode === 'short') {
  console.log(String(ctx.computeTextMatchScore('abc', 'abc')));
} else {
  const longQuery = 'abc'.repeat(300);
  const entries = Array(10).fill('x'.repeat(105));
  const started = Date.now();
  for (const entry of entries) ctx.computeTextMatchScore(entry, longQuery);
  console.log(String(Date.now() - started));
}
"""


@unittest.skipUnless(shutil.which("node"), "node is required to exercise levendist.js")
class LevenshteinBoundsTest(unittest.TestCase):
    def test_exact_match_still_scores_one(self):
        result = subprocess.run(
            ["node", "-e", RUNNER, str(LEVENDIST), "short"],
            capture_output=True, text=True, timeout=30,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "1")

    def test_long_query_scoring_is_bounded(self):
        # An unbounded Levenshtein/partialRatio over a long pasted launcher
        # query takes ~1s per clipboard entry and stalls the shell for minutes.
        result = subprocess.run(
            ["node", "-e", RUNNER, str(LEVENDIST), "long"],
            capture_output=True, text=True, timeout=40,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertLess(int(result.stdout.strip()), 2000)


if __name__ == "__main__":
    unittest.main()
