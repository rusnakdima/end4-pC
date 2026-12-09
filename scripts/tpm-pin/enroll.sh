#!/usr/bin/env bash
# Enroll a TPM-backed PIN for end4-pC sign-in.
#
# Run in a real terminal. A fresh enrollment needs root for /etc/tpm2-pin and
# asks for the PIN interactively; --enable only turns an existing enrollment on
# and fixes the config flag when the original run happened under sudo.
set -euo pipefail

PIN_DIR="${END4PC_TPM_PIN_DIR:-/etc/tpm2-pin}"
VERIFY_DEST="${END4PC_TPM_VERIFY_DEST:-/usr/local/bin/end4pc-tpm-pin}"

# Under sudo, $HOME is root's home. The config belongs to the user who ran
# sudo, so resolve it from SUDO_USER (or END4PC_CONFIG_ROOT when testing).
if [[ -n "${END4PC_CONFIG_ROOT:-}" ]]; then
    CONFIG_ROOT="$END4PC_CONFIG_ROOT"
elif [[ -n "${SUDO_USER:-}" ]]; then
    target_home="$(getent passwd "$SUDO_USER" | cut -d: -f6)"
    CONFIG_ROOT="${XDG_CONFIG_HOME:-$target_home/.config}"
else
    CONFIG_ROOT="${XDG_CONFIG_HOME:-$HOME/.config}"
fi
TARGET_USER="${SUDO_USER:-$(id -un)}"
MODE="enroll"

usage() {
    cat <<'EOF'
Usage: enroll.sh [--check|--enable] [--pin-dir DIR] [--verify-dest PATH] [--config-root DIR]

  --check   Verify an existing enrollment (files, helper and config flags).
  --enable  Turn on an existing enrollment without asking for the PIN again.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --check) MODE="check"; shift ;;
        --enable) MODE="enable"; shift ;;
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

overrides="$CONFIG_ROOT/illogical-impulse/user-overrides.json"

has_seal() {
    [[ -f "$PIN_DIR/seal.pub" && -f "$PIN_DIR/seal.priv" ]] &&
        [[ "$(stat -c '%a' "$PIN_DIR/seal.pub" 2>/dev/null)" == "600" ]] &&
        [[ "$(stat -c '%a' "$PIN_DIR/seal.priv" 2>/dev/null)" == "600" ]]
}

flag_enabled() {
    [[ -f "$overrides" ]] || return 1
    python3 - "$overrides" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
raise SystemExit(0 if d.get("lock", {}).get("security", {}).get("pin", {}).get("enabled") is True else 1)
PY
}

set_flag() {
    [[ -f "$overrides" ]] || { echo "enroll: $overrides not found — enable the switch in Settings" >&2; return 1; }
    python3 - "$overrides" <<'PY' || return 1
import json, sys
path = sys.argv[1]
with open(path) as f:
    data = json.load(f)
data.setdefault("lock", {}).setdefault("security", {}).setdefault("pin", {})["enabled"] = True
with open(path, "w") as f:
    json.dump(data, f)
PY
    chown "$TARGET_USER" "$overrides" 2>/dev/null || true
}

install_helper() {
    [[ -f "$PIN_DIR/seal.pub" ]] || return 1
    install -m 755 "$(dirname "${BASH_SOURCE[0]}")/verify.sh" "$VERIFY_DEST" || return 1
}

if [[ "$MODE" == "check" ]]; then
    has_seal || fail "no TPM seal in $PIN_DIR"
    [[ -x "$VERIFY_DEST" ]] || fail "$VERIFY_DEST is missing"
    flag_enabled || fail "the 'Sign in with TPM PIN' switch is off"
    echo "enroll: TPM PIN enrollment and config flag are both active"
    exit 0
fi

if [[ "$MODE" == "enable" ]]; then
    has_seal || fail "no TPM seal in $PIN_DIR"
    install_helper || fail "could not install $VERIFY_DEST"
    set_flag || fail "could not enable the config switch"
    echo "enroll: existing TPM PIN enabled for $TARGET_USER"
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
# pam_exec runs verify.sh as the authenticating user, so that user must own
# the directory (0700) and the seal (0600); root-only storage breaks every
# PIN unlock even when the PIN is correct.
chown "$TARGET_USER" "$PIN_DIR" "$PIN_DIR/seal.pub" "$PIN_DIR/seal.priv" || \
    fail "could not hand PIN storage to $TARGET_USER"
install_helper || fail "could not install $VERIFY_DEST"
set_flag || echo "enroll: run 'sudo $0 --enable' from your own shell if the flag is still off"
unset pin
echo "enroll: TPM PIN registered in $PIN_DIR for $TARGET_USER"
