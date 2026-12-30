#!/usr/bin/env bash
# Root helper: replace the calling user's TPM PIN.
# Secrets arrive in the environment (never on a command line) and are unset
# as soon as they are used.
set -euo pipefail

caller="${SUDO_USER:-}"
[[ -n "$caller" && "$caller" != "root" ]] || {
    echo "end4pc-set-pin: must be run via sudo by a non-root user" >&2
    exit 2
}
user="${1:-$caller}"
[[ "$user" == "$caller" ]] || {
    echo "end4pc-set-pin: refusing to change another user's PIN" >&2
    exit 2
}
current="${END4PC_CURRENT_PIN:-}"
new="${END4PC_NEW_PIN:-}"
verified_by_password="${END4PC_VERIFIED_BY_PASSWORD:-}"
[[ -n "$new" ]] || exit 2
[[ "$new" =~ ^[0-9]{4,}$ ]] || exit 2
[[ -n "$(getent passwd "$user")" ]] || exit 2

PIN_ROOT="${END4PC_TPM_PIN_ROOT:-/etc/tpm2-pin}"
VERIFY_DEST="${END4PC_VERIFY_DEST:-/usr/local/bin/end4pc-tpm-pin}"
target="$PIN_ROOT/$user"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"; unset current new' EXIT

# Find an existing sealed object. Its PIN is verified before replacement for
# CLI use. The GUI sets END4PC_VERIFIED_BY_PASSWORD=1 after authenticating the
# account password through PAM: that verification is the authorization, so the
# old PIN is not required (and the GUI no longer even knows it).
existing=""
if [[ -f "$target/seal.pub" && -f "$target/seal.priv" ]]; then
    existing="$target"
elif [[ -f "$PIN_ROOT/seal.pub" && -f "$PIN_ROOT/seal.priv" ]]; then
    existing="$PIN_ROOT"
fi
if [[ -n "$existing" && "$verified_by_password" != "1" ]]; then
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
# The pam_exec verifier runs as $user and must traverse $PIN_ROOT to reach
# $target. Legacy installs left $PIN_ROOT 0700 root-owned (flat-seal era), so
# an as-user verifier could not reach even a freshly written per-user seal.
# Execute-only 0711 permits traversal without listing contents; the per-user
# dir stays 0700 and the seal files 0600 user-owned, and root keeps ownership
# of the parent. Unconditional: covers fresh and legacy layouts alike.
chmod 711 "$PIN_ROOT"
install -m 600 "$tmp/seal.pub" "$target/seal.pub"
install -m 600 "$tmp/seal.priv" "$target/seal.priv"
# The verifier runs as this user via pam_exec; without ownership the user
# cannot read the 0600 seal and every unlock fails despite a correct PIN.
chown "$user" "$target" "$target/seal.pub" "$target/seal.priv" || exit 1
# The verifier is provisioned by install.sh/enroll.sh. It is not shipped beside
# this installed helper, so do not try to copy it from BASH_SOURCE's directory.
unset current new
echo "TPM PIN updated for $user"
