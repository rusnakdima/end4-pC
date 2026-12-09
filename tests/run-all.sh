#!/usr/bin/env bash
#
# Run every standard end4-pC gate in one go.
#
# The 49 tests/test-*.sh files are area-specific integration checks (install,
# VNC, SDDM, hardware, ...). They are not part of this gate: run the one that
# covers the area you touched.
#
# A non-zero exit does not automatically mean this script is broken: the repo
# has a documented baseline of known failures (see tests/README.md). Each gate
# prints PASS/FAIL so a new failure is easy to tell apart.
#
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

usage() {
    cat <<'EOF'
Usage: ./tests/run-all.sh

Runs, in order:
  1. Python backend tests          (tests/run-python-tests.sh)
  2. QML unit + hosted shell tests (tests/run-qml-tests.sh)
  3. QML compile/lint check        (tests/qml-compile-check.sh)
  4. Functional coverage audit     (tests/functional-coverage.sh)

The hosted suite needs a live Wayland session (WAYLAND_DISPLAY is detected
automatically) and a `qs` binary on PATH.

Options:
  -h, --help   Print this help.
EOF
}

case "${1:-}" in
    -h|--help) usage; exit 0 ;;
    "") ;;
    *) echo "run-all.sh: unknown argument: $1 (try --help)" >&2; exit 2 ;;
esac

status=0

run_gate() {
    local label="$1"
    shift
    printf '\n\033[1m== %s ==\033[0m\n' "$label"
    if "$@"; then
        printf 'PASS: %s\n' "$label"
    else
        local rc=$?
        printf 'FAIL: %s (exit %s)\n' "$label" "$rc" >&2
        status=1
    fi
}

run_gate "Python backend tests"          ./tests/run-python-tests.sh
run_gate "QML unit + hosted shell tests" ./tests/run-qml-tests.sh
run_gate "QML compile/lint check"        ./tests/qml-compile-check.sh
run_gate "Functional coverage audit"     ./tests/functional-coverage.sh

printf '\n'
if [ "$status" -eq 0 ]; then
    printf 'ALL GATES PASSED\n'
else
    printf 'SOME GATES FAILED (compare with the documented baseline in tests/README.md)\n' >&2
fi
exit "$status"
