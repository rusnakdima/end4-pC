#!/bin/bash -p
# Root helper: replace the calling user's TPM PIN.
# Secrets arrive on stdin (never on the command line or in the environment):
#   line 1: new PIN (4+ digits)
#   line 2: current PIN (blank when verified by account password)
#   line 3: "1" when the GUI verified the account password, otherwise blank
# The sudoers rule is NOPASSWD only (no SETENV): sudo resets the environment.
set -euo pipefail
umask 077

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

new=""
current=""
verified_by_password=""
IFS= read -r new || exit 2
IFS= read -r current || current=""
IFS= read -r verified_by_password || verified_by_password=""
if IFS= read -r _extra; then
    echo "end4pc-set-pin: unexpected extra input" >&2
    exit 2
fi
[[ -n "$new" ]] || exit 2
[[ "$new" =~ ^[0-9]{4,}$ ]] || exit 2
[[ -z "$verified_by_password" || "$verified_by_password" == "1" ]] || exit 2
if [[ -n "$current" && "$current" == *[[:cntrl:]]* ]]; then
    exit 2
fi
[[ -n "$(getent passwd "$user")" ]] || exit 2

if [[ -n "${END4PC_TPM_PIN_ROOT:-}" ]]; then
    # Test/fixture override: must resolve to an existing ancestor owned by this
    # effective user and not group/world-writable. Production sudo strips env.
    root_override="${END4PC_TPM_PIN_ROOT}"
    [[ "$root_override" == /* ]] || exit 2
    PIN_ROOT="$(realpath -m -- "$root_override")" || exit 2
    ancestor="$PIN_ROOT"
    while [[ ! -e "$ancestor" && "$ancestor" != "/" ]]; do
        ancestor="$(dirname "$ancestor")"
    done
    [[ -d "$ancestor" && ! -L "$ancestor" ]] || exit 2
    [[ "$(stat -c '%u' "$ancestor")" == "$EUID" ]] || exit 2
    (( ( 8#$(stat -c '%a' "$ancestor") & 8#022 ) == 0 )) || exit 2
else
    PIN_ROOT="/etc/tpm2-pin"
    [[ -d "$PIN_ROOT" && ! -L "$PIN_ROOT" ]] || exit 2
fi
target="$PIN_ROOT/$user"
if [[ -L "$target" || ( -e "$target" && ! -d "$target" ) ]]; then
    echo "end4pc-set-pin: refusing unsafe PIN directory: $target" >&2
    exit 2
fi
tmp="$(mktemp -d /tmp/end4pc-set-pin.XXXXXX)"
trap 'rm -rf "$tmp"; unset current new' EXIT

# Find an existing sealed object. Its PIN is verified before replacement for
# CLI use. The GUI sets the verified flag after authenticating the account
# password through PAM: that verification is the authorization, so the old PIN
# is not required (and the GUI no longer even knows it).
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
