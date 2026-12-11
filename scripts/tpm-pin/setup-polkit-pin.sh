#!/usr/bin/env bash
# Opt-in system provisioning for TPM PIN authentication in polkit prompts.
# Never run automatically: it edits /etc/pam.d/polkit-1 and disables other
# polkit agents' autostart entries. end4-pC's own PolkitService registers the
# agent, so no second agent is started here.
set -euo pipefail

PAM_DIR="/etc/pam.d"
AUTOSTART_DIR="/etc/xdg/autostart"
CONFIG_ROOT="${END4PC_CONFIG_ROOT:-${XDG_CONFIG_HOME:-$HOME/.config}}"
MODE="check"
VERIFY_BIN="${END4PC_TPM_VERIFY_DEST:-/usr/local/bin/end4pc-tpm-pin}"
RULE="auth sufficient pam_exec.so expose_authtok $VERIFY_BIN"
AGENTS=(
    "polkit-kde-authentication-agent-1.desktop"
    "polkit-gnome-authentication-agent-1.desktop"
    "lxqt-policykit-agent.desktop"
    "mate-polkit.desktop"
)

usage() {
    cat <<'EOF'
Usage: setup-polkit-pin.sh --check|--install|--uninstall [--pam-dir DIR] [--autostart-dir DIR] [--config-root DIR]

  --check       Report whether PIN auth is provisioned (no changes).
  --install     Add pam_exec TPM PIN to polkit-1 and disable other agents.
  --uninstall   Restore the PAM stack and the other agents from backups.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --check) MODE="check"; shift ;;
        --install) MODE="install"; shift ;;
        --uninstall) MODE="uninstall"; shift ;;
        --pam-dir) [[ $# -ge 2 ]] || { echo "error: --pam-dir needs a path" >&2; exit 2; }; PAM_DIR="$2"; shift 2 ;;
        --autostart-dir) [[ $# -ge 2 ]] || { echo "error: --autostart-dir needs a path" >&2; exit 2; }; AUTOSTART_DIR="$2"; shift 2 ;;
        --config-root) [[ $# -ge 2 ]] || { echo "error: --config-root needs a path" >&2; exit 2; }; CONFIG_ROOT="$2"; shift 2 ;;
        --help|-h) usage; exit 0 ;;
        *) echo "error: unknown option $1" >&2; usage >&2; exit 2 ;;
    esac
done

pam_file="$PAM_DIR/polkit-1"
overrides="$CONFIG_ROOT/illogical-impulse/user-overrides.json"

set_config_flag() {
    [[ -f "$overrides" ]] || return 0
    python3 - "$overrides" "$1" <<'PY'
import json, sys
path, value = sys.argv[1], sys.argv[2] == "1"
with open(path) as f:
    data = json.load(f)
data.setdefault("polkit", {})["pinForLowRisk"] = value
with open(path, "w") as f:
    json.dump(data, f)
PY
}

is_installed() {
    [[ -f "$pam_file" ]] && grep -qF 'pam_exec.so expose_authtok' "$pam_file" || return 1
    for agent in "${AGENTS[@]}"; do
        [[ -f "$AUTOSTART_DIR/$agent" ]] && return 1
    done
    return 0
}

case "$MODE" in
    check)
        if is_installed; then echo "polkit TPM PIN auth: provisioned"; exit 0; fi
        echo "polkit TPM PIN auth: not provisioned" >&2
        exit 1
        ;;

    install)
        [[ -x "$VERIFY_BIN" ]] || { echo "error: $VERIFY_BIN not found — enroll first" >&2; exit 1; }
        if [[ ! -f "$pam_file" ]]; then
            # Stock Arch ships only /usr/lib/pam.d/polkit-1; seed /etc from it
            # so the backup/insert flow below has a real file to edit.
            if [[ -f "/usr/lib/pam.d/polkit-1" ]]; then
                install -m644 "/usr/lib/pam.d/polkit-1" "$pam_file" || \
                    { echo "error: could not seed $pam_file from /usr/lib/pam.d/polkit-1" >&2; exit 1; }
                echo "seeded $pam_file from /usr/lib/pam.d/polkit-1"
            else
                echo "error: $pam_file not found" >&2; exit 1
            fi
        fi
        if ! grep -qF 'pam_exec.so expose_authtok' "$pam_file"; then
            [[ -f "$pam_file.bak" ]] || cp -p "$pam_file" "$pam_file.bak"
            tmp="$(mktemp "${pam_file}.XXXXXX")"
            awk -v rule="$RULE" '
                !inserted && /^auth[[:space:]]/ { print rule; inserted = 1 }
                { print }
                END { if (!inserted) print rule }
            ' "$pam_file" >"$tmp"
            cat "$tmp" >"$pam_file"
            rm -f "$tmp"
        fi
        for agent in "${AGENTS[@]}"; do
            [[ -f "$AUTOSTART_DIR/$agent" ]] && mv -f "$AUTOSTART_DIR/$agent" "$AUTOSTART_DIR/$agent.disabled"
        done
        set_config_flag 1
        echo "polkit TPM PIN auth: provisioned (backup: $pam_file.bak)"
        ;;

    uninstall)
        if [[ -f "$pam_file.bak" ]]; then
            cat "$pam_file.bak" >"$pam_file"
            rm -f "$pam_file.bak"
        fi
        for agent in "${AGENTS[@]}"; do
            [[ -f "$AUTOSTART_DIR/$agent.disabled" ]] && mv -f "$AUTOSTART_DIR/$agent.disabled" "$AUTOSTART_DIR/$agent"
        done
        set_config_flag 0
        echo "polkit TPM PIN auth: reverted"
        ;;
esac
