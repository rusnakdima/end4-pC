#!/usr/bin/env bash
#
# Regression for tests/gen-qs-modules.sh: generated qmldir entries must carry
# a version, otherwise qmllint rejects the whole qs module and every local
# component is reported as "was not found".
#
# Run:  bash tests/test-gen-qs-modules.sh
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

"./tests/gen-qs-modules.sh" "$tmp" > /dev/null

fail=0
while IFS= read -r qmldir; do
    while IFS= read -r entry; do
        [[ -z "$entry" ]] && continue
        if ! printf '%s\n' "$entry" | grep -Eq '^(singleton )?[A-Za-z0-9_]+ 1\.0 .+\.qml$'; then
            printf 'FAIL: %s has an unversioned entry: %s\n' "$qmldir" "$entry" >&2
            fail=1
        fi
    done < <(grep -v '^module ' "$qmldir")
done < <(find "$tmp/qs" -name qmldir -type f)

cat > "$tmp/qs_type.qml" <<'QML'
import QtQuick
import qs.modules.common.widgets
Item { StyledText { text: "ok" } }
QML

lint_out=$(/usr/lib/qt6/bin/qmllint -I "$tmp" -I /usr/lib/qt6/qml "$tmp/qs_type.qml" 2>&1)
if printf '%s\n' "$lint_out" | grep -q 'was not found'; then
    printf 'FAIL: qmllint could not resolve a generated qs type\n%s\n' "$lint_out" >&2
    fail=1
fi

if [[ $fail -eq 0 ]]; then
    printf '  OK   generated qs modules resolve under qmllint\n'
fi
exit "$fail"
