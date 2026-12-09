#!/usr/bin/env bash
# Enroll a TPM-backed PIN for end4-pC sign-in.
#
# Run this in a real terminal as root. The PIN you type becomes the auth value
# of a sealed TPM object; the shell never stores the PIN itself.
set -euo pipefail

PIN_DIR="${END4PC_TPM_PIN_DIR:-/etc/tpm2-pin}"
VERIFY_DEST="${END4PC_TPM_VERIFY_DEST:-/usr/local/bin/end4pc-tpm-pin}"
CONFIG_ROOT="${END4PC_CONFIG_ROOT:-${XDG_CONFIG_HOME:-$HOME/.config}}"
CHECK_ONLY=0

usage() {
    cat <<'EOF'
Usage: enroll.sh [--check] [--pin-dir DIR] [--verify-dest PATH] [--config-root DIR]

  --check       Verify an existing enrollment without changing anything.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --check) CHECK_ONLY=1; shift ;;
        --pin-dir) [[ $# -ge 2 ]] || { echo "error: --pin-dir needs a path" >&2; exit 2; }; PIN_DIR="$2"; shift 2 ;;
        --verify-dest) [[ $# -ge 2 ]] || { echo "error: --verify-dest needs a path" >&2; exit 2; }; VERIFY_DEST="$2"; shift 2 ;;
        --config-root) [[ $# -ge 2 ]] || { echo "error: --config-root needs a path" >&2; exit 2; }; CONFIG_ROOT="$2"; shift 2 ;;
        --help|-h) usage; exit 0 ;;
        *) echo "error: unknown option $1" >&2; usage >&2; exit 2 ;;
    esac
done

fail() { echo "enroll: $*" >&2; exit 1; }

for cmd in tpm2_createprimary tpm2_create tpm2_load tpm2_unseal; do
    command -v "$cmd" >/dev/null 2>&1 || fail "$cmd not found (install tpm2-tools)"
done

is_enrolled() {
    [[ -f "$PIN_DIR/seal.pub" && -f "$PIN_DIR/seal.priv" ]] &&
        [[ "$(stat -c '%a' "$PIN_DIR/seal.pub" 2>/dev/null)" == "600" ]] &&
        [[ "$(stat -c '%a' "$PIN_DIR/seal.priv" 2>/dev/null)" == "600" ]] &&
        [[ -x "$VERIFY_DEST" ]]
}

if [[ "$CHECK_ONLY" -eq 1 ]]; then
    is_enrolled || fail "no TPM PIN enrollment found"
    echo "enroll: TPM PIN enrollment present at $PIN_DIR"
    exit 0
fi

[[ $(id -u) -eq 0 ]] || fail "run as root (sudo $0)"

read -rsp "New PIN (at least 4 digits): " pin; echo
[[ "$pin" =~ ^[0-9]{4,}$ ]] || fail "PIN must be at least four digits"
read -rsp "Repeat PIN: " pin2; echo
[[ "$pin" == "$pin2" ]] || fail "PINs do not match"
unset pin2

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"; unset pin' EXIT
head -c 32 /dev/urandom >"$tmp/secret.bin"
tpm2_createprimary -C owner -g sha256 -G rsa -c "$tmp/primary.ctx" >/dev/null || fail "tpm2_createprimary failed"
printf '%s' "$pin" | tpm2_create -C "$tmp/primary.ctx" -p file:- \
    -a 'fixedtpm|fixedparent|userwithauth' -i "$tmp/secret.bin" \
    -u "$tmp/seal.pub" -r "$tmp/seal.priv" >/dev/null || fail "tpm2_create failed"

mkdir -p "$PIN_DIR"
chmod 700 "$PIN_DIR"
install -m 600 "$tmp/seal.pub" "$PIN_DIR/seal.pub"
install -m 600 "$tmp/seal.priv" "$PIN_DIR/seal.priv"
install -m 755 "$(dirname "${BASH_SOURCE[0]}")/verify.sh" "$VERIFY_DEST"

overrides="$CONFIG_ROOT/illogical-impulse/user-overrides.json"
if [[ -f "$overrides" ]]; then
    python3 - "$overrides" <<'PY' || fail "could not update $overrides"
import json, sys
path = sys.argv[1]
with open(path) as f:
    data = json.load(f)
data.setdefault("lock", {}).setdefault("security", {}).setdefault("pin", {})["enabled"] = True
with open(path, "w") as f:
    json.dump(data, f)
PY
else
    echo "enroll: enable 'Sign in with TPM PIN' in Settings"
fi
unset pin
echo "enroll: TPM PIN registered in $PIN_DIR"
