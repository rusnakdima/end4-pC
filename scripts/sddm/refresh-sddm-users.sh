#!/usr/bin/env bash
# Restart the SDDM greeter after account/config changes, but never while a
# user session is active. SDDM builds userModel once per greeter start.
set -euo pipefail

log() { logger -t end4pc-sddm-users "$*" 2>/dev/null || true; }

active_user_session() {
    local json
    json="$(loginctl list-sessions --no-legend --json=short 2>/dev/null || true)"
    [[ -n "$json" ]] || return 0
    python3 - "$json" <<'PY'
import json
import sys
try:
    sessions = json.loads(sys.argv[1])
except Exception:
    sys.exit(0)
if any(session.get("class") == "user" for session in sessions):
    sys.exit(0)
sys.exit(1)
PY
}

if ! systemctl is-active --quiet sddm; then
    log "sddm is not running; skipping greeter restart"
    exit 0
fi

if active_user_session; then
    log "user session active; greeter will rescan at its next start"
    exit 0
fi

log "restarting sddm so the greeter rescans accounts"
systemctl restart sddm
