#!/usr/bin/env bash
# Permission contract for TPM PIN storage. Enrollment and GUI PIN changes run
# as root, but pam_exec runs the verifier as the authenticating user. The PIN
# directory and its seal must therefore be owned by that user (mode 0700 / 0600
# kept), readable by that user, and unreadable by any other unprivileged user.
#
# Uses two real, unprivileged accounts and mocked tpm2 tools; no real TPM
# operation, system PIN directory or credential is touched. Must run as root.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENROLL="$ROOT/scripts/tpm-pin/enroll.sh"
HELPER="$ROOT/scripts/tpm-pin/set-pin-helper.sh"
VERIFY="$ROOT/scripts/tpm-pin/verify.sh"
fail() { echo "FAIL: $*" >&2; exit 1; }
skip() { echo "SKIP: $*"; exit 0; }

[[ "$(id -u)" -eq 0 ]] || skip "must run as root"
command -v runuser >/dev/null 2>&1 || skip "runuser is required"
TARGET=nobody
OTHER=daemon
getent passwd "$TARGET" >/dev/null || skip "$TARGET account is required"
getent passwd "$OTHER" >/dev/null || skip "$OTHER account is required"
target_uid="$(id -u "$TARGET")"
other_uid="$(id -u "$OTHER")"
[[ "$target_uid" -ne 0 && "$other_uid" -ne 0 && "$target_uid" -ne "$other_uid" ]] || \
    skip "need two distinct unprivileged accounts"
[[ -x "$ENROLL" && -x "$HELPER" && -x "$VERIFY" ]] || fail "TPM PIN scripts are missing or not executable"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
chmod 755 "$TMP"                       # let unprivileged users traverse to the fixtures
BIN="$TMP/bin"
mkdir -p "$BIN"
chmod 755 "$BIN"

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
[[ "$pin" == "1234" || "$pin" == "5678" ]]
EOF
chmod +x "$BIN"/*
MOCKENV=(PATH="$BIN:/usr/bin:/bin")

# ---------------------------------------------------------------- enroll.sh
CONFIG="$TMP/config"
mkdir -p "$CONFIG/illogical-impulse"
printf '{}' >"$CONFIG/illogical-impulse/user-overrides.json"
PIN_DIR="$TMP/pin"

printf '1234\n1234\n' | env "${MOCKENV[@]}" \
    SUDO_USER="$TARGET" END4PC_TPM_PIN_DIR="$PIN_DIR" \
    END4PC_CONFIG_ROOT="$CONFIG" END4PC_TPM_VERIFY_DEST="$TMP/verify" \
    "$ENROLL" >"$TMP/enroll.out" 2>&1 || fail "enrollment failed: $(cat "$TMP/enroll.out")"

[[ "$(stat -c '%a' "$PIN_DIR")" == "700" ]] || fail "enrolled PIN dir is not 0700"
[[ "$(stat -c '%a' "$PIN_DIR/seal.pub")" == "600" ]] || fail "enrolled seal.pub is not 0600"
[[ "$(stat -c '%a' "$PIN_DIR/seal.priv")" == "600" ]] || fail "enrolled seal.priv is not 0600"
[[ "$(stat -c '%u' "$PIN_DIR")" == "$target_uid" ]] || \
    fail "enrolled PIN dir is owned by uid $(stat -c '%u' "$PIN_DIR"), not $TARGET ($target_uid)"
[[ "$(stat -c '%u' "$PIN_DIR/seal.pub")" == "$target_uid" ]] || \
    fail "enrolled seal.pub is not owned by $TARGET"
[[ "$(stat -c '%u' "$PIN_DIR/seal.priv")" == "$target_uid" ]] || \
    fail "enrolled seal.priv is not owned by $TARGET"

# pam_exec runs the *installed* verifier as the authenticating user; the
# source tree itself is not necessarily traversable by an unprivileged user.
[[ -x "$TMP/verify" ]] || fail "enrollment did not install the verifier"
printf '1234' | runuser -u "$TARGET" -- env "${MOCKENV[@]}" \
    END4PC_TPM_PIN_DIR="$PIN_DIR" "$TMP/verify" || \
    fail "$TARGET cannot verify the enrolled PIN (pam_exec would reject the correct PIN)"

# A different unprivileged user must not be able to read the seal.
if printf '1234' | runuser -u "$OTHER" -- env "${MOCKENV[@]}" \
    END4PC_TPM_PIN_DIR="$PIN_DIR" "$TMP/verify"; then
    fail "$OTHER (uid $other_uid) can read $TARGET's enrolled PIN seal"
fi

# ------------------------------------------------------- set-pin-helper.sh
PIN_ROOT2="$TMP/pinroot2"
VERIFY2="$TMP/verify2"
# The verifier is provisioned by install.sh/enroll.sh, not by this helper.
# Use the real verifier with mocked tpm2 tools so the "other user" check stays
# meaningful rather than passing on a dummy that always exits 0.
cp "$VERIFY" "$VERIFY2"
chmod +x "$VERIFY2"
END4PC_CURRENT_PIN=1234 END4PC_NEW_PIN=5678 env "${MOCKENV[@]}" \
    SUDO_USER="$TARGET" END4PC_TPM_PIN_ROOT="$PIN_ROOT2" END4PC_VERIFY_DEST="$VERIFY2" \
    "$HELPER" "$TARGET" >"$TMP/helper.out" 2>&1 || \
    fail "PIN change failed: $(cat "$TMP/helper.out")"

USER_DIR="$PIN_ROOT2/$TARGET"
# The pam_exec verifier runs as $TARGET and must traverse the PIN parent to
# reach the per-user seal. Legacy parents are 0700 root-owned; the helper
# makes the parent execute-only (0711) without exposing contents.
[[ "$(stat -c '%a' "$PIN_ROOT2")" == "711" ]] || \
    fail "PIN parent dir is not 0711 after a helper run (got $(stat -c '%a' "$PIN_ROOT2"))"
[[ "$(stat -c '%a' "$USER_DIR")" == "700" ]] || fail "changed PIN dir is not 0700"
[[ "$(stat -c '%a' "$USER_DIR/seal.pub")" == "600" ]] || fail "new seal.pub is not 0600"
[[ "$(stat -c '%a' "$USER_DIR/seal.priv")" == "600" ]] || fail "new seal.priv is not 0600"
[[ "$(stat -c '%u' "$USER_DIR")" == "$target_uid" ]] || \
    fail "changed PIN dir is owned by uid $(stat -c '%u' "$USER_DIR"), not $TARGET ($target_uid)"
[[ "$(stat -c '%u' "$USER_DIR/seal.pub")" == "$target_uid" ]] || \
    fail "new seal.pub is not owned by $TARGET"
[[ "$(stat -c '%u' "$USER_DIR/seal.priv")" == "$target_uid" ]] || \
    fail "new seal.priv is not owned by $TARGET"

[[ -x "$VERIFY2" ]] || fail "PIN change removed the pre-installed verifier"
printf '5678' | runuser -u "$TARGET" -- env "${MOCKENV[@]}" \
    END4PC_TPM_PIN_DIR="$USER_DIR" "$VERIFY2" || \
    fail "$TARGET cannot verify the PIN after a GUI PIN change"

if printf '5678' | runuser -u "$OTHER" -- env "${MOCKENV[@]}" \
    END4PC_TPM_PIN_DIR="$USER_DIR" "$VERIFY2"; then
    fail "$OTHER can read $TARGET's seal after a GUI PIN change"
fi

# ------------------------------------------------- flat legacy fallback
# The flat fallback is parent-relative: a per-user PIN_DIR with no seal
# falls back to the flat seal beside it (production: /etc/tpm2-pin/<user>
# -> /etc/tpm2-pin/seal.*), never to a hardcoded machine path. This keeps
# the legacy single-user enrollment working while custom PIN roots stay
# isolated from the real /etc/tpm2-pin seal.
FLAT_ROOT="$TMP/pinroot-flat"
mkdir -p "$FLAT_ROOT"
: >"$FLAT_ROOT/seal.pub"; : >"$FLAT_ROOT/seal.priv"
chown "$TARGET" "$FLAT_ROOT/seal.pub" "$FLAT_ROOT/seal.priv"
chmod 711 "$FLAT_ROOT"
chmod 600 "$FLAT_ROOT/seal.pub" "$FLAT_ROOT/seal.priv"
printf '1234' | runuser -u "$TARGET" -- env "${MOCKENV[@]}" \
    END4PC_TPM_PIN_DIR="$FLAT_ROOT/$TARGET" "$VERIFY2" || \
    fail "flat parent-relative fallback did not verify the correct PIN"
if printf '9999' | runuser -u "$TARGET" -- env "${MOCKENV[@]}" \
    END4PC_TPM_PIN_DIR="$FLAT_ROOT/$TARGET" "$VERIFY2"; then
    fail "flat parent-relative fallback accepted a wrong PIN"
fi

# pam_exec runs tpm2_* as the user, and /dev/tpm0|tpmrm0 are group tss (0660).
# Without tss membership every PIN unlock is rejected on a real device.
grep -q 'usermod -aG tss' "$ROOT/install.sh" || \
    fail "installer does not grant TPM device access via the tss group"

echo "PASS: TPM PIN permissions contract"
