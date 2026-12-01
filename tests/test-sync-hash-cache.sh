#!/usr/bin/env bash
# Contract: sync.sh must hash a tree with one bulk sha256sum invocation rather
# than spawning sha256sum+awk per file. With ~5k deployed files the per-file
# form costs ~43s per pass and sync.sh takes three passes (~170s total).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { echo "FAIL: $*" >&2; exit 1; }
SYNC="$ROOT/sync.sh"

grep -q 'bulk_hash()' "$SYNC" || fail 'sync.sh has no bulk hash helper'
grep -q 'sha256sum -z' "$SYNC" || fail 'bulk hash does not use NUL-terminated output'
grep -q 'build_hash_cache()' "$SYNC" || fail 'sync.sh has no cache builder'

body=$(sed -n '/^raw_sha()/,/^}/p' "$SYNC")
[[ -n "$body" ]] || fail 'raw_sha() not found'
grep -q '_SHA_CACHE' <<<"$body" || fail 'raw_sha() does not consult the hash cache'
grep -q 'sha256sum.*| awk' <<<"$body" && fail 'raw_sha() still pipes through awk per file'

# Callers must read the result from a variable: $(func ...) forks a subshell
# per file, which is what made the original loop take minutes.
grep -Fq '$(project_sha_of' "$SYNC" && fail 'callers still fork for project hashes'
grep -Fq '$(live_sha' "$SYNC" && fail 'callers still fork for live hashes'
grep -q 'RESULT_SHA=' "$SYNC" || fail 'hash helpers do not expose RESULT_SHA'

# The cache must be refreshed both before the user-edit snapshot (pre-rsync)
# and after the deploy (post-rsync), otherwise a copied file reads as stale.
[[ $(grep -c 'build_hash_cache' "$SYNC") -ge 3 ]] ||
    fail 'hash cache is not rebuilt around the copy'

bash -n "$SYNC" || fail 'sync.sh has a syntax error'

echo 'PASS: sync.sh hashes trees in bulk'
