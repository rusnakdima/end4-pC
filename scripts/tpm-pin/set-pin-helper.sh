#!/usr/bin/env bash
# Root helper: replace the calling user's TPM PIN.
# Secrets arrive in the environment (never on a command line) and are unset
# as soon as they are used.
set -euo pipefail

user="${1:-}"
current="${END4PC_CURRENT_PIN:-}"
new="${END4PC_NEW_PIN:-}"
[[ -n "$user" && -n "$new" ]] || exit 2
[[ "$new" =~ ^[0-9]{4,}$ ]] || exit 2
[[ -n "$(getent passwd "$user")" ]] || exit 2

PIN_ROOT="${END4PC_TPM_PIN_ROOT:-/etc/tpm2-pin}"
VERIFY_DEST="${END4PC_VERIFY_DEST:-/usr/local/bin/end4pc-tpm-pin}"
target="$PIN_ROOT/$user"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"; unset current new' EXIT

# Verify the existing PIN before replacing it, when one exists.
existing=""
if [[ -f "$target/seal.pub" && -f "$target/seal.priv" ]]; then
    existing="$target"
elif [[ -f "$PIN_ROOT/seal.pub" && -f "$PIN_ROOT/seal.priv" ]]; then
    existing="$PIN_ROOT"
fi
if [[ -n "$existing" ]]; then
    [[ -n "$current" ]] || exit 1
    tpm2_createprimary -C owner -g sha256 -G rsa -c "$tmp/old-primary.ctx" >/dev/null 2>&1 || exit 1
    tpm2_load -C "$tmp/old-primary.ctx" -u "$existing/seal.pub" -r "$existing/seal.priv" \
        -c "$tmp/old-seal.ctx" >/dev/null 2>&1 || exit 1
    printf '%s' "$current" | tpm2_unseal -c "$tmp/old-seal.ctx" -p file:- >/dev/null 2>&1 || exit 1
fi

# Seal a new object under the user's own directory.
head -c 32 /dev/urandom >"$tmp/secret.bin"
tpm2_createprimary -C owner -g sha256 -G rsa -c "$tmp/primary.ctx" >/dev/null 2>&1 || exit 1
printf '%s' "$new" | tpm2_create -C "$tmp/primary.ctx" -p file:- \
    -a 'fixedtpm|fixedparent|userwithauth' -i "$tmp/secret.bin" \
    -u "$tmp/seal.pub" -r "$tmp/seal.priv" >/dev/null 2>&1 || exit 1

mkdir -p "$target"
chmod 700 "$target"
install -m 600 "$tmp/seal.pub" "$target/seal.pub"
install -m 600 "$tmp/seal.priv" "$target/seal.priv"
install -m 755 "$(dirname "${BASH_SOURCE[0]}")/verify.sh" "$VERIFY_DEST"
unset current new
echo "TPM PIN updated for $user"
