#!/usr/bin/env bash
# Contract test for the FIDO2 PIN enrollment helper.
# Covers: missing tooling, no key present, authfile permissions, idempotent
# --check, and the config flag flip. All external commands are mocked.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/scripts/fido2/enroll.sh"
fail() { echo "FAIL: $*" >&2; exit 1; }

[[ -x "$SCRIPT" ]] || fail "enroll.sh is missing or not executable"

BIN="$(mktemp -d)"
TMP="$(mktemp -d)"
trap 'rm -rf "$BIN" "$TMP"' EXIT

# 1. Missing pamu2fcfg is reported with a clear error, not a crash.
PATH="$BIN:/usr/bin:/bin" "$SCRIPT" --authfile "$TMP/keys" >"$TMP/out" 2>&1 && \
    fail "enrollment succeeded without pamu2fcfg"
grep -qi 'pamu2fcfg' "$TMP/out" || fail "missing-tooling error does not name pamu2fcfg"

# 2. A key-less machine refuses to enroll.
cat >"$BIN/pamu2fcfg" <<'EOF'
#!/usr/bin/env bash
echo "testuser:handle,key,1,+pin"
EOF
cat >"$BIN/fido2-token" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "$BIN/pamu2fcfg" "$BIN/fido2-token"
PATH="$BIN:/usr/bin:/bin" "$SCRIPT" --authfile "$TMP/keys" >"$TMP/out" 2>&1 && \
    fail "enrollment succeeded with no FIDO2 device"
grep -qi 'fido2-token\|device' "$TMP/out" || fail "no-device error is unclear"

# 3. Enrollment with a mocked key writes a 0600 authfile and flips the flag.
cat >"$BIN/fido2-token" <<'EOF'
#!/usr/bin/env bash
echo "/dev/hidraw0: vendor=test product=test"
EOF
chmod +x "$BIN/fido2-token"
mkdir -p "$TMP/config/illogical-impulse"
echo '{}' >"$TMP/config/illogical-impulse/user-overrides.json"
END4PC_CONFIG_ROOT="$TMP/config" PATH="$BIN:/usr/bin:/bin" \
    "$SCRIPT" --authfile "$TMP/keys" >"$TMP/out" 2>&1 || \
    fail "enrollment failed: $(cat "$TMP/out")"
[[ -f "$TMP/keys" ]] || fail "authfile was not written"
[[ "$(stat -c '%a' "$TMP/keys")" == "600" ]] || fail "authfile is not 0600"
grep -q ',+pin' "$TMP/keys" || fail "authfile lacks the +pin flag"
python3 - "$TMP/config/illogical-impulse/user-overrides.json" <<'PY' || fail "config flag not enabled"
import json, sys
data = json.load(open(sys.argv[1]))
assert data["lock"]["security"]["pin"]["enabled"] is True
PY

# 4. --check is idempotent and succeeds for the enrolled key.
END4PC_CONFIG_ROOT="$TMP/config" PATH="$BIN:/usr/bin:/bin" \
    "$SCRIPT" --check --authfile "$TMP/keys" >"$TMP/out" 2>&1 || \
    fail "--check failed after enrollment: $(cat "$TMP/out")"
END4PC_CONFIG_ROOT="$TMP/config" PATH="$BIN:/usr/bin:/bin" \
    "$SCRIPT" --check --authfile "$TMP/keys" >/dev/null 2>&1 || \
    fail "--check is not idempotent"

echo "PASS: fido2 enrollment contract"
