#!/usr/bin/env bash
# PAM helper: verify a PIN against a TPM-sealed object.
#
# pam_exec.so expose_authtok hands the typed PIN to this script on stdin.
# It is sent straight to the TPM as an auth value; nothing is written to
# disk, logged, or passed on a command line.
set -uo pipefail

# pam_exec exports PAM_USER, so each user gets their own sealed object.
PIN_DIR="${END4PC_TPM_PIN_DIR:-/etc/tpm2-pin/${PAM_USER:-$(id -un)}}"
# Keep the original single-user enrollment working after an upgrade: when
# this user's per-user seal is absent, fall back to the flat seal beside
# PIN_DIR. The fallback is parent-relative — "$(dirname "$PIN_DIR")/seal.pub"
# — so production (/etc/tpm2-pin/<user> -> /etc/tpm2-pin/seal.*) is unchanged,
# while a custom END4PC_TPM_PIN_DIR root stays isolated and can never fall
# back to the machine's real /etc/tpm2-pin seal.
flat_dir="$(dirname "$PIN_DIR")"
if [[ ! -f "$PIN_DIR/seal.pub" && -f "$flat_dir/seal.pub" ]]; then
    PIN_DIR="$flat_dir"
fi
[[ -f "$PIN_DIR/seal.pub" && -f "$PIN_DIR/seal.priv" ]] || exit 1

IFS= read -r pin || [[ -n "${pin:-}" ]] || exit 1
[[ -n "$pin" ]] || exit 1

tmp="$(mktemp -d)" || exit 1
trap 'rm -rf "$tmp"' EXIT

# The primary is derived deterministically from the owner hierarchy, so the
# sealed object can be reloaded after every reboot without persisting handles.
tpm2_createprimary -C owner -g sha256 -G rsa -c "$tmp/primary.ctx" >/dev/null 2>&1 || exit 1
tpm2_load -C "$tmp/primary.ctx" -u "$PIN_DIR/seal.pub" -r "$PIN_DIR/seal.priv" \
    -c "$tmp/seal.ctx" >/dev/null 2>&1 || exit 1

printf '%s' "$pin" | tpm2_unseal -c "$tmp/seal.ctx" -p file:- >/dev/null 2>&1
