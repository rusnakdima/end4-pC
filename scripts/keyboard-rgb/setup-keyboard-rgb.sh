#!/usr/bin/env bash
#
# setup-keyboard-rgb.sh — provision the system side of the end4-pC keyboard RGB
# feature.
#
# The theme's services/Brightness.qml talks ONLY to /usr/local/bin/kbd-rgb via
# `sudo -n` and parses one JSON line of output. This script installs every piece
# that contract needs, idempotently (safe to re-run):
#
#   1. helper     /usr/local/bin/kbd-rgb              (from ./kbd-rgb, byte-exact)
#   2. sudoers    /etc/sudoers.d/zz-kbd-rgb           NOPASSWD for the theme user
#   3. unit       /etc/systemd/system/kbd-rgb-restore.service  (colour at boot)
#   4. legacy     disables kbd-backlight-restore.service and points the old
#                 script path at the new helper
#   5. driver     loads the in-tree uniwill_laptop LED interface when the
#                 kernel has it (force=1; this chassis is not in its DMI
#                 table), or verifies the qc71_laptop debugfs fallback
#
# Usage:
#   sudo ./setup-keyboard-rgb.sh                 # install (user = $SUDO_USER)
#   sudo ./setup-keyboard-rgb.sh --user dmitriy  # theme user to grant NOPASSWD
#   ./setup-keyboard-rgb.sh --check              # verify (works unprivileged)
#   sudo ./setup-keyboard-rgb.sh --uninstall     # remove what this installed
#
# See ./README.md for the register map, why the obvious alternatives do not
# work on this machine, and troubleshooting.
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HELPER_SRC="$HERE/kbd-rgb"
HELPER_DST="/usr/local/bin/kbd-rgb"
SUDOERS="/etc/sudoers.d/zz-kbd-rgb"
UNIT="/etc/systemd/system/kbd-rgb-restore.service"
LEGACY_UNIT="/etc/systemd/system/kbd-backlight-restore.service"
LEGACY_SCRIPT="/usr/local/bin/kbd-backlight-restore.sh"
LEGACY_SHIM="$HERE/../kbd-backlight-restore.sh"
STATE_DIR="/var/lib/ambxst"
EC_FILE="/sys/kernel/debug/qc71_laptop/ec"
LED_DIR="/sys/class/leds/uniwill:multicolor:kbd_backlight"
LED_DIR_ALT="/sys/class/leds/uniwill:rgb:kbd_backlight"
LED_DIR_COMPAT="/sys/class/leds/rgb:kbd_backlight"
MODPROBE_CONF="/etc/modprobe.d/zz-kbd-rgb.conf"

THEME_USER="${SUDO_USER:-dmitriy}"
MODE="install"
FAILS=0

log()  { printf '[kbd-rgb] %s\n' "$*"; }
fail() { printf '[kbd-rgb] FAIL: %s\n' "$*"; FAILS=$((FAILS+1)); }
ok()   { printf '[kbd-rgb] ok:   %s\n' "$*"; }
warn() { printf '[kbd-rgb] warn: %s\n' "$*"; }

usage() { sed -n '3,30p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0; }

while [ $# -gt 0 ]; do
    case "$1" in
        --user)      THEME_USER="${2:?--user needs a name}"; shift 2 ;;
        --check)     MODE="check"; shift ;;
        --uninstall) MODE="uninstall"; shift ;;
        -h|--help)   usage ;;
        *) echo "unknown option: $1 (see --help)" >&2; exit 2 ;;
    esac
done

need_root() {
    [ "$EUID" -eq 0 ] || { echo "run as root: sudo $0" >&2; exit 1; }
}

# ---------------------------------------------------------------------------
# install
# ---------------------------------------------------------------------------
install_helper() {
    [ -f "$HELPER_SRC" ] || { echo "helper source missing: $HELPER_SRC" >&2; exit 1; }
    install -m 755 -o root -g root "$HELPER_SRC" "$HELPER_DST"
    cmp -s "$HELPER_SRC" "$HELPER_DST" && ok "helper installed: $HELPER_DST (byte-exact)" \
        || fail "helper mismatch after install"
}

install_sudoers() {
    # MUST sort last in /etc/sudoers.d: sudoers uses the LAST matching entry,
    # so an earlier "user ALL=(ALL) ALL" would otherwise override this tag.
    # The grant is scoped to one binary; the helper validates its own arguments
    # and is the only thing allowed to reach the EC file.
    cat > "$SUDOERS" <<EOF
# Managed by end4-pC scripts/keyboard-rgb/setup-keyboard-rgb.sh -- do not edit.
$THEME_USER ALL=(ALL) NOPASSWD: $HELPER_DST
EOF
    chmod 440 "$SUDOERS"
    visudo -cf "$SUDOERS" >/dev/null && ok "sudoers: $SUDOERS (visudo verified)" \
        || fail "visudo rejected $SUDOERS"
}

install_kbd_driver() {
    # The in-tree uniwill_laptop driver exposes the keyboard as a standard LED
    # class device, but tuxedo-drivers blacklists it for automatic loading and
    # this chassis is not in its DMI table, so an explicit load with force=1 is
    # needed. kbd-rgb repeats that modprobe itself, which makes the first probe
    # and the boot-restore ExecCondition self-healing; this file only keeps the
    # option documented for a manual load.
    cat > "$MODPROBE_CONF" <<'EOF'
# Managed by end4-pC scripts/keyboard-rgb/setup-keyboard-rgb.sh -- do not edit.
options uniwill_laptop force=1
EOF

    # Do not load a second vendor driver when the qc71 debugfs path is already
    # available: the EC backend supports rainbow and avoids the driver's fan
    # side effects.
    if [ -r "$EC_FILE" ]; then
        ok "qc71 EC register file present; using the EC backend"
        return 0
    fi

    if modprobe -q uniwill_laptop force=1 2>/dev/null; then
        ok "uniwill_laptop loaded (force=1)"
    else
        warn "could not load uniwill_laptop; the qc71 EC fallback may still work"
    fi
    sleep 0.2

    local dir
    for dir in "$LED_DIR" "$LED_DIR_ALT" "$LED_DIR_COMPAT"; do
        if [ -e "$dir/multi_intensity" ]; then
            ok "keyboard LED interface present: $dir"
            return 0
        fi
    done
    warn "keyboard LED interface not present"
}

install_unit() {
    mkdir -p "$STATE_DIR"
    cat > "$UNIT" <<EOF
[Unit]
Description=Restore keyboard RGB colour
After=multi-user.target

[Service]
Type=oneshot
# Applies /var/lib/ambxst/kbd-rgb.state; with no state this prints
# {"restored":false,...} and exits 0, so a fresh machine always boots.
ExecStart=$HELPER_DST restore
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable --now kbd-rgb-restore.service >/dev/null 2>&1 \
        && ok "kbd-rgb-restore.service installed + enabled" \
        || fail "could not enable kbd-rgb-restore.service"
}

remove_legacy() {
    # The legacy service ran a script writing to /sys/class/leds/rgb:kbd_backlight,
    # a device this machine has never had, so it silently did nothing at every
    # boot. Leaving it enabled would make boot restore look like it already worked.
    if [ -f "$LEGACY_UNIT" ]; then
        systemctl disable --now kbd-backlight-restore.service >/dev/null 2>&1 || true
        rm -f "$LEGACY_UNIT"
        systemctl daemon-reload
        ok "removed legacy kbd-backlight-restore.service (dead sysfs path)"
    fi
    if [ -f "$LEGACY_SCRIPT" ]; then
        # Installed byte-exact from the repo so the two cannot drift apart again.
        if [ -f "$LEGACY_SHIM" ]; then
            install -m 755 -o root -g root "$LEGACY_SHIM" "$LEGACY_SCRIPT"
            ok "legacy kbd-backlight-restore.sh now delegates to $HELPER_DST"
        else
            warn "shim source missing: $LEGACY_SHIM (legacy script left untouched)"
        fi
    fi
}

# ---------------------------------------------------------------------------
# verification (shared by install and --check)
# ---------------------------------------------------------------------------
check_module() {
    local dir found=0
    for dir in "$LED_DIR" "$LED_DIR_ALT" "$LED_DIR_COMPAT"; do
        if [ -r "$dir/multi_intensity" ] && [ -r "$dir/brightness" ]; then
            ok "keyboard LED interface: $dir"
            found=1
            break
        fi
    done

    if [ -e "$EC_FILE" ]; then
        if [ -r "$EC_FILE" ]; then
            ok "qc71 EC register file present: $EC_FILE"
            found=1
        else
            fail "$EC_FILE is not readable as root"
        fi
    fi

    if [ "$found" -eq 0 ]; then
        if [ "$EUID" -eq 0 ]; then
            # An explicit load works despite the tuxedo-drivers blacklist.
            modprobe -q uniwill_laptop force=1 2>/dev/null || true
            sleep 0.2
            for dir in "$LED_DIR" "$LED_DIR_ALT" "$LED_DIR_COMPAT"; do
                if [ -r "$dir/multi_intensity" ] && [ -r "$dir/brightness" ]; then
                    ok "keyboard LED interface: $dir (after modprobe)"
                    found=1
                    break
                fi
            done
        fi
    fi

    if [ "$found" -eq 0 ]; then
        fail "no keyboard backlight interface: load uniwill_laptop (force=1) or qc71_laptop with debugregs=1"
    fi
}

check_cmd() { # <label> <command...>
    local label="$1"; shift
    if "$@" &>/dev/null; then ok "$label"; else fail "$label"; fi
}

verify() {
    log "verifying..."
    check_cmd "helper present + executable" test -x "$HELPER_DST"
    if [ "$EUID" -eq 0 ]; then
        check_cmd "sudoers parses (visudo)"  visudo -cf "$SUDOERS"
    elif [ -f "$SUDOERS" ]; then
        ok "sudoers present: $SUDOERS (visudo check needs root)"
    else
        fail "sudoers missing: $SUDOERS"
    fi
    check_cmd "kbd-rgb-restore.service enabled" systemctl is-enabled kbd-rgb-restore.service
    if [ -f "$LEGACY_UNIT" ]; then
        fail "legacy kbd-backlight-restore.service is still installed"
    else
        ok "legacy restore service removed"
    fi
    check_module

    # Probe through the EXACT path Brightness.qml uses (sudo -n as theme user).
    local json="" via=""
    if [ "$EUID" -eq 0 ] && [ -n "$THEME_USER" ] && [ "$THEME_USER" != "root" ] \
    && id "$THEME_USER" &>/dev/null; then
        json="$(runuser -u "$THEME_USER" -- timeout 60 sudo -n "$HELPER_DST" probe 2>/dev/null || true)"
        via="sudo -n as $THEME_USER"
        [ -n "$json" ] || { json="$(timeout 60 "$HELPER_DST" probe 2>/dev/null || true)"; via="root direct"; }
    else
        json="$(timeout 60 sudo -n "$HELPER_DST" probe 2>/dev/null || true)"
        via="sudo -n as $(id -un)"
        [ -n "$json" ] || { json="$(timeout 60 "$HELPER_DST" probe 2>/dev/null || true)"; via="direct"; }
    fi
    if printf '%s' "$json" | grep -q '"available":true'; then
        ok "helper probe [$via]: $json"
    else
        fail "helper probe returned nothing usable [$via]: ${json:-<empty>}"
    fi
    if [ "$FAILS" -eq 0 ]; then log "all checks passed."; else log "$FAILS check(s) failed."; fi
    return 0
}

do_install() {
    need_root
    log "installing (theme user=$THEME_USER)"
    install_helper
    install_sudoers
    install_kbd_driver
    install_unit
    remove_legacy
    verify
}

do_uninstall() {
    need_root
    [ -x "$HELPER_DST" ] && "$HELPER_DST" save >/dev/null 2>&1 || true
    systemctl disable --now kbd-rgb-restore.service >/dev/null 2>&1 || true
    rm -f "$UNIT" "$SUDOERS" "$HELPER_DST" "$MODPROBE_CONF"
    systemctl daemon-reload 2>/dev/null || true
    log "removed: helper, sudoers, kbd-rgb-restore.service, modprobe option"
    log "kept:    $STATE_DIR/kbd-rgb.state (your colour), the loaded kernel modules"
    log "note:    the legacy restore service stays removed"
}

case "$MODE" in
    install)   do_install ;;
    check)     verify ;;
    uninstall) do_uninstall ;;
esac
