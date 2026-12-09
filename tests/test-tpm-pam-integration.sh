#!/usr/bin/env bash
# Real PAM integration test for the TPM PIN path, using a throwaway sealed
# object and a throwaway PAM service. Never touches /etc/pam.d or the user's
# enrolled PIN.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { echo "FAIL: $*" >&2; exit 1; }

for cmd in gcc tpm2_createprimary tpm2_create tpm2_load tpm2_unseal; do
    command -v "$cmd" >/dev/null 2>&1 || fail "$cmd is required"
done

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PIN_DIR="$TMP/tpm"
PAM_DIR="$TMP/pam.d"
mkdir -p "$PIN_DIR" "$PAM_DIR"

# A disposable TPM object whose auth value is a test-only PIN.
TEST_PIN=2468
head -c 32 /dev/urandom >"$TMP/secret.bin"
tpm2_createprimary -C owner -g sha256 -G rsa -c "$TMP/primary.ctx" >/dev/null 2>&1 || fail "tpm2_createprimary failed"
printf '%s' "$TEST_PIN" | tpm2_create -C "$TMP/primary.ctx" -p file:- \
    -a 'fixedtpm|fixedparent|userwithauth' -i "$TMP/secret.bin" \
    -u "$PIN_DIR/seal.pub" -r "$PIN_DIR/seal.priv" >/dev/null 2>&1 || fail "tpm2_create failed"
chmod 600 "$PIN_DIR/seal.pub" "$PIN_DIR/seal.priv"

# pam_exec does not inherit arbitrary process environment, so the helper
# wrapper carries the throwaway object path itself.
HELPER="$TMP/verify-wrapper.sh"
printf '#!/usr/bin/env bash\nexport END4PC_TPM_PIN_DIR="%s"\nexec "%s/scripts/tpm-pin/verify.sh"\n' \
    "$PIN_DIR" "$ROOT" >"$HELPER"
chmod +x "$HELPER"
printf 'auth sufficient pam_exec.so expose_authtok %s\n' "$HELPER" >"$PAM_DIR/pin-test"

# Minimal PAM client using pam_start_confdir, so no system file is touched.
cat >"$TMP/pamclient.c" <<'EOF'
#include <security/pam_appl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static char secret[512];
static int conv(int n, const struct pam_message **msg, struct pam_response **resp, void *data) {
    (void)data;
    *resp = calloc((size_t)n, sizeof(struct pam_response));
    if (!*resp) return PAM_CONV_ERR;
    for (int i = 0; i < n; i++) {
        if (msg[i]->msg_style == PAM_PROMPT_ECHO_OFF || msg[i]->msg_style == PAM_PROMPT_ECHO_ON)
            (*resp)[i].resp = strdup(secret);
    }
    return PAM_SUCCESS;
}
int main(int argc, char **argv) {
    if (argc != 5) return 2;
    snprintf(secret, sizeof(secret), "%s", argv[4]);
    struct pam_conv c = { conv, NULL };
    pam_handle_t *pamh = NULL;
    if (pam_start_confdir(argv[1], argv[2], &c, argv[3], &pamh) != PAM_SUCCESS) return 3;
    int r = pam_authenticate(pamh, 0);
    printf("PAM_RESULT=%s (%d)\n", r == PAM_SUCCESS ? "SUCCESS" : "FAIL", r);
    pam_end(pamh, r);
    return r == PAM_SUCCESS ? 0 : 1;
}
EOF
gcc -Wall -Wextra -o "$TMP/pamclient" "$TMP/pamclient.c" -lpam 2>"$TMP/gcc.err" || \
    fail "could not build PAM client: $(cat "$TMP/gcc.err")"

run() {
    END4PC_TPM_PIN_DIR="$PIN_DIR" "$TMP/pamclient" pin-test dmitriy "$PAM_DIR" "$1"
}

good="$(run "$TEST_PIN" 2>&1)" || fail "correct PIN was rejected by PAM: $good"
echo "$good" | grep -q 'PAM_RESULT=SUCCESS' || fail "unexpected PAM output: $good"
bad="$(run 9999 2>&1)" && fail "wrong PIN was accepted by PAM: $bad"
echo "$bad" | grep -q 'PAM_RESULT=FAIL' || fail "unexpected PAM output: $bad"

# The shipped lock-screen PAM rule must be the same pam_exec mechanism.
grep -q 'pam_exec.so expose_authtok /usr/local/bin/end4pc-tpm-pin' \
    "$ROOT/modules/common/panels/lock/pam/pin.conf" || fail "lock pin.conf no longer uses pam_exec"

echo "PASS: TPM PIN PAM integration (correct PIN accepted, wrong PIN rejected)"
