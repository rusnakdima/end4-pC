#!/usr/bin/env bash
# Contract test for TPM PIN enrollment and verification. All tpm2 tools are
# mocked; no real TPM operation or secret is used.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENROLL="$ROOT/scripts/tpm-pin/enroll.sh"
VERIFY="$ROOT/scripts/tpm-pin/verify.sh"
fail() { echo "FAIL: $*" >&2; exit 1; }

[[ -x "$ENROLL" && -x "$VERIFY" ]] || fail "TPM PIN scripts are missing or not executable"

BIN="$(mktemp -d)"
TMP="$(mktemp -d)"
trap 'rm -rf "$BIN" "$TMP"' EXIT

cat >"$BIN/tpm2_createprimary" <<'EOF'
#!/usr/bin/env bash
while [[ $# -gt 0 ]]; do [[ "$1" == -c ]] && : >"$2"; shift; done
EOF
cat >"$BIN/tpm2_create" <<'EOF'
#!/usr/bin/env bash
while [[ $# -gt 0 ]]; do
    case "$1" in -u|-r) : >"$2"; shift 2 ;; *) shift ;; esac
done
EOF
cat >"$BIN/tpm2_load" <<'EOF'
#!/usr/bin/env bash
while [[ $# -gt 0 ]]; do [[ "$1" == -c ]] && : >"$2"; shift; done
EOF
cat >"$BIN/tpm2_unseal" <<'EOF'
#!/usr/bin/env bash
IFS= read -r pin || true
[[ "$pin" == "1234" ]]
EOF
chmod +x "$BIN"/*

mkdir -p "$TMP/config/illogical-impulse"
printf '{}' >"$TMP/config/illogical-impulse/user-overrides.json"
ENV=(END4PC_TPM_PIN_DIR="$TMP/pin" END4PC_TPM_VERIFY_DEST="$TMP/verify" END4PC_CONFIG_ROOT="$TMP/config")

# --check on an unprovisioned tree fails without changing anything.
env "${ENV[@]}" PATH="$BIN:/usr/bin:/bin" "$ENROLL" --check >/dev/null 2>&1 && \
    fail "--check passed with no enrollment"
[[ ! -e "$TMP/pin" ]] || fail "--check created files"

# Enrollment with a mocked TPM writes a protected object and enables the flag.
printf '1234\n1234\n' | env "${ENV[@]}" PATH="$BIN:/usr/bin:/bin" "$ENROLL" >"$TMP/out" 2>&1 || \
    fail "enrollment failed: $(cat "$TMP/out")"
[[ "$(stat -c '%a' "$TMP/pin")" == "700" ]] || fail "PIN dir is not 0700"
[[ "$(stat -c '%a' "$TMP/pin/seal.pub")" == "600" ]] || fail "seal.pub is not 0600"
[[ "$(stat -c '%a' "$TMP/pin/seal.priv")" == "600" ]] || fail "seal.priv is not 0600"
[[ -x "$TMP/verify" ]] || fail "verify helper was not installed"
python3 - "$TMP/config/illogical-impulse/user-overrides.json" <<'PY' || fail "config flag not enabled"
import json, sys
assert json.load(open(sys.argv[1]))["lock"]["security"]["pin"]["enabled"] is True
PY

env "${ENV[@]}" PATH="$BIN:/usr/bin:/bin" "$ENROLL" --check >/dev/null 2>&1 || \
    fail "--check failed after enrollment"

# --enable restores the flag without asking for the PIN again.
python3 - "$TMP/config/illogical-impulse/user-overrides.json" <<'PY'
import json, sys
p = sys.argv[1]
d = json.load(open(p))
d["lock"]["security"]["pin"]["enabled"] = False
json.dump(d, open(p, "w"))
PY
env "${ENV[@]}" PATH="$BIN:/usr/bin:/bin" "$ENROLL" --enable >/dev/null 2>&1 || fail "--enable failed"
python3 - "$TMP/config/illogical-impulse/user-overrides.json" <<'PY' || fail "--enable did not restore the flag"
import json, sys
assert json.load(open(sys.argv[1]))["lock"]["security"]["pin"]["enabled"] is True
PY

# The helper accepts the enrolled PIN and rejects a wrong one.
printf '1234' | env "${ENV[@]}" PATH="$BIN:/usr/bin:/bin" "$VERIFY" || fail "correct PIN was rejected"
if printf '9999' | env "${ENV[@]}" PATH="$BIN:/usr/bin:/bin" "$VERIFY"; then
    fail "wrong PIN was accepted"
fi

echo "PASS: TPM PIN enrollment contract"
