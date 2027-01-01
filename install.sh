#!/usr/bin/env bash
#
# install.sh — end4-pC full setup installer
#
# Full option and environment-variable list: ./install.sh --help
#
# Common examples:
#   ./install.sh --offline                     # no network: check imports only
#   ./install.sh --offline --wheelhouse=./wheels  # offline pip from local wheels
#   sudo ./install.sh --target-user=NAME --with-vnc --vnc-mode=mirror
#
set -euo pipefail

# ---------------------------------------------------------------------------
# Bootstrap
# ---------------------------------------------------------------------------
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SOURCE_DIR="$SCRIPT_DIR"          # end4-pC root
DOTS_SOURCE="$SCRIPT_DIR/dots"                 # vendored dotfiles + Hyprland config

# ---------------------------------------------------------------------------
# Command line
# ---------------------------------------------------------------------------
# Parsing happens here, before any detection or writes, so --help and bad
# arguments always exit without touching the system.
PROG=${0##*/}
VERSION=dev

usage() {
    cat <<'EOF'
Usage: install.sh [OPTIONS]

Deploy end4-pC into the target user's config and state directories.

Options:
  -h, --help                 Show this help and exit.
  --version                  Print version and exit.
  --offline                  Never touch the network: no pip install/upgrade and
                             no whisper model download. Python deps are only
                             checked for importability (or installed from a
                             wheelhouse, see --wheelhouse).
  --wheelhouse DIR           Offline only: install Python deps from a local wheel
                             directory (pip --no-index --find-links=DIR). DIR
                             must exist.
  --wheelhouse=DIR           Same, single-token form.
  --skip-checks              Deploy even if the QML compile check finds new
                             errors in the checkout.
  --target-user NAME         Deploy into NAME's home instead of detecting the
                             target (SUDO_USER under sudo, else the invoking
                             user, else the first /home user).
  --with-waydroid            Also run optional/waydroid/install-waydroid.sh.
  --with-phone-unlock        Install end4-phone PAM only; requires provisioned PulseUnlock.
  --with-vnc                 Also run optional/vnc/install-vnc.sh.
  --vnc-mode MODE            VNC layout: full or mirror (default: full).
  --vnc-audio BACKEND        VNC audio: sunshine or none (default: sunshine).
  --vnc-autologin 0|1        Enable VNC autologin (default: 1).
  --skip-stt-model           Do not pre-download the whisper base model.
  --keep-window-buttons      Keep GTK/Qt titlebar buttons (default: disabled).
  --no-app-theming           Do not apply external app theming.
  --no-app-theming-qt-env    Do not set QT_STYLE_OVERRIDE=kvantum.
  --no-app-theming-hook      Do not install matugen post-hooks.
  --no-theme-packages        Do not install compatible GTK/Qt theme packages.
  --no-undecorated-windows   Keep Hyprland borders, rounding and shadow on
                             normal windows (default: all normal windows are
                             fully undecorated).
  --no-reload                Do not reload the running quickshell theme.
  --no-audio-restart         Deploy the WirePlumber fragment but do not restart
                             WirePlumber (takes effect at next login).
  --no-session-restore       Do not install/enable hypr-persist session restore.
  --reload-sddm              Ask to restart SDDM after deploying the greeter
                             (interactive only; ends active sessions).
  --setup-polkit-pin         Opt in: add pam_u2f to polkit-1 and disable other agents.
  --                         Stop option parsing.

Environment (flags take precedence; binary variables must be 0 or 1):
  OFFLINE=1                  Same as --offline.
  OFFLINE_WHEELHOUSE=DIR     Same as --wheelhouse (DIR must exist).
  SKIP_STT_MODEL_DOWNLOAD=1  Same as --skip-stt-model.
  DISABLE_WINDOW_BUTTONS=0   Same as --keep-window-buttons.
  APP_THEMING=0              Same as --no-app-theming.
  APP_THEMING_QT_ENV=0       Same as --no-app-theming-qt-env.
  APP_THEMING_MATUGEN_HOOK=0 Same as --no-app-theming-hook.
  APP_THEME_PACKAGES=0       Same as --no-theme-packages.
  UNDECORATED_WINDOWS=0      Same as --no-undecorated-windows.
  RELOAD_SHELL=0             Same as --no-reload.
  AUDIO_RESTART=0            Same as --no-audio-restart.
  SESSION_RESTORE=0          Same as --no-session-restore.
  RELOAD_SDDM=1              Same as --reload-sddm.
  VNC_MODE / VNC_AUDIO / VNC_AUTOLOGIN  Same as the matching flags.

Examples:
  ./install.sh --offline --wheelhouse ./wheels
  sudo ./install.sh --target-user dmitriy --with-vnc --vnc-mode mirror
  ./install.sh --keep-window-buttons --skip-checks

Exit status:
  0  install finished and all smoke checks passed
  1  install finished but some smoke checks failed
  2  invalid command line or option value (nothing was changed)
EOF
}

die() { printf '%s: error: %s\n' "$PROG" "$*" >&2; exit 2; }
need_value() { [[ $# -ge 2 ]] || die "$1 needs a value"; }
is_01() { [[ "$1" == 0 || "$1" == 1 ]]; }

check_01() {
    is_01 "$2" || die "$1 must be 0 or 1 (got '$2')"
}

# Defaults. Flags override the environment; both are validated below.
SKIP_CHECKS=0
WITH_WAYDROID=0
WITH_PHONE_UNLOCK=0
WITH_VNC=0
VNC_MODE="${VNC_MODE:-full}"
VNC_AUDIO="${VNC_AUDIO:-sunshine}"
VNC_AUTOLOGIN="${VNC_AUTOLOGIN:-1}"
DISABLE_WINDOW_BUTTONS="${DISABLE_WINDOW_BUTTONS:-1}"
APP_THEMING="${APP_THEMING:-1}"
APP_THEMING_QT_ENV="${APP_THEMING_QT_ENV:-1}"
APP_THEMING_MATUGEN_HOOK="${APP_THEMING_MATUGEN_HOOK:-1}"
APP_THEME_PACKAGES="${APP_THEME_PACKAGES:-1}"
UNDECORATED_WINDOWS="${UNDECORATED_WINDOWS:-1}"
RELOAD_SHELL="${RELOAD_SHELL:-1}"
AUDIO_RESTART="${AUDIO_RESTART:-1}"
SESSION_RESTORE="${SESSION_RESTORE:-1}"
RELOAD_SDDM="${RELOAD_SDDM:-0}"
SETUP_POLKIT_PIN="${SETUP_POLKIT_PIN:-0}"
OFFLINE="${OFFLINE:-0}"
OFFLINE_WHEELHOUSE="${OFFLINE_WHEELHOUSE:-}"
SKIP_STT_MODEL_DOWNLOAD="${SKIP_STT_MODEL_DOWNLOAD:-0}"
TARGET_USER_OVERRIDE=""

while (($#)); do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        --version) printf 'end4-pC installer %s\n' "$VERSION"; exit 0 ;;
        --offline) OFFLINE=1 ;;
        --wheelhouse=*) OFFLINE_WHEELHOUSE="${1#*=}" ;;
        --wheelhouse) need_value "$@"; OFFLINE_WHEELHOUSE="$2"; shift ;;
        --skip-checks) SKIP_CHECKS=1 ;;
        --target-user=*) TARGET_USER_OVERRIDE="${1#*=}" ;;
        --target-user) need_value "$@"; TARGET_USER_OVERRIDE="$2"; shift ;;
        --with-waydroid) WITH_WAYDROID=1 ;;
        --with-phone-unlock) WITH_PHONE_UNLOCK=1 ;;
        --with-vnc) WITH_VNC=1 ;;
        --vnc-mode=*) VNC_MODE="${1#*=}" ;;
        --vnc-mode) need_value "$@"; VNC_MODE="$2"; shift ;;
        --vnc-audio=*) VNC_AUDIO="${1#*=}" ;;
        --vnc-audio) need_value "$@"; VNC_AUDIO="$2"; shift ;;
        --vnc-autologin=*) VNC_AUTOLOGIN="${1#*=}" ;;
        --vnc-autologin) need_value "$@"; VNC_AUTOLOGIN="$2"; shift ;;
        --skip-stt-model) SKIP_STT_MODEL_DOWNLOAD=1 ;;
        --keep-window-buttons) DISABLE_WINDOW_BUTTONS=0 ;;
        --no-app-theming) APP_THEMING=0 ;;
        --no-app-theming-qt-env) APP_THEMING_QT_ENV=0 ;;
        --no-app-theming-hook) APP_THEMING_MATUGEN_HOOK=0 ;;
        --no-theme-packages) APP_THEME_PACKAGES=0 ;;
        --no-undecorated-windows) UNDECORATED_WINDOWS=0 ;;
        --no-reload) RELOAD_SHELL=0 ;;
        --no-audio-restart) AUDIO_RESTART=0 ;;
        --no-session-restore) SESSION_RESTORE=0 ;;
        --reload-sddm) RELOAD_SDDM=1 ;;
        --setup-polkit-pin) SETUP_POLKIT_PIN=1 ;;
        --) shift; break ;;
        -*) die "unknown option: $1 (try --help)" ;;
        *) die "unexpected argument: $1 (try --help)" ;;
    esac
    shift
done

# Fail fast on bad values: nothing above this point has changed the system.
check_01 OFFLINE "$OFFLINE"
check_01 SKIP_STT_MODEL_DOWNLOAD "$SKIP_STT_MODEL_DOWNLOAD"
check_01 DISABLE_WINDOW_BUTTONS "$DISABLE_WINDOW_BUTTONS"
check_01 APP_THEMING "$APP_THEMING"
check_01 APP_THEMING_QT_ENV "$APP_THEMING_QT_ENV"
check_01 APP_THEMING_MATUGEN_HOOK "$APP_THEMING_MATUGEN_HOOK"
check_01 APP_THEME_PACKAGES "$APP_THEME_PACKAGES"
check_01 UNDECORATED_WINDOWS "$UNDECORATED_WINDOWS"
check_01 RELOAD_SHELL "$RELOAD_SHELL"
check_01 AUDIO_RESTART "$AUDIO_RESTART"
check_01 SESSION_RESTORE "$SESSION_RESTORE"
check_01 SETUP_POLKIT_PIN "$SETUP_POLKIT_PIN"
check_01 RELOAD_SDDM "$RELOAD_SDDM"
check_01 VNC_AUTOLOGIN "$VNC_AUTOLOGIN"
case "$VNC_MODE" in full|mirror) ;; *) die "invalid --vnc-mode '$VNC_MODE' (expected full or mirror)" ;; esac
case "$VNC_AUDIO" in sunshine|none) ;; *) die "invalid --vnc-audio '$VNC_AUDIO' (expected sunshine or none)" ;; esac
if [[ -n "$OFFLINE_WHEELHOUSE" && ! -d "$OFFLINE_WHEELHOUSE" ]]; then
    die "wheelhouse directory does not exist: $OFFLINE_WHEELHOUSE"
fi
if [[ -n "$TARGET_USER_OVERRIDE" ]]; then
    getent passwd "$TARGET_USER_OVERRIDE" >/dev/null 2>&1 \
        || die "unknown user: $TARGET_USER_OVERRIDE"
fi

# ---------------------------------------------------------------------------
# Root / target-user detection
# ---------------------------------------------------------------------------
resolve_target_home() {
    if [[ -n "$TARGET_USER_OVERRIDE" ]]; then
        TARGET_USER="$TARGET_USER_OVERRIDE"
        TARGET_HOME=$(getent passwd "$TARGET_USER" | cut -d: -f6)
        [[ -n "$TARGET_HOME" && -d "$TARGET_HOME" ]] || {
            echo "[install] ERROR: no home directory for $TARGET_USER" >&2
            exit 2
        }
    elif [[ $(id -u) -eq 0 ]]; then
        if [[ -n "${SUDO_USER:-}" ]]; then
            TARGET_HOME=$(eval echo "~$SUDO_USER")
            TARGET_USER="$SUDO_USER"
        else
            # Never guess "the first user under /home": installing into a
            # stranger's home reads exactly like the real user's configs
            # were dropped. Prefer the sole candidate that already owns a
            # deployed config tree; require --target-user otherwise.
            local home_root="${INSTALL_HOME_ROOT:-/home}"
            local -a candidates owners=()
            mapfile -t candidates < <(find "$home_root" -maxdepth 1 -mindepth 1 -type d -printf '%f\n' 2>/dev/null | sort)
            local c
            for c in ${candidates[@]+"${candidates[@]}"}; do
                if [[ -d "$home_root/$c/.config/quickshell/end4-pC" \
                   || -d "$home_root/$c/.config/hypr" ]]; then
                    owners+=("$c")
                fi
            done
            if ((${#owners[@]} == 1)); then
                TARGET_USER="${owners[0]}"
                TARGET_HOME="$home_root/$TARGET_USER"
            elif ((${#candidates[@]} == 1)); then
                TARGET_USER="${candidates[0]}"
                TARGET_HOME="$home_root/$TARGET_USER"
            elif ((${#candidates[@]} == 0)); then
                echo "[install] ERROR: No target user found and SUDO_USER not set. Cannot proceed." >&2
                exit 1
            else
                echo "[install] ERROR: Multiple users found (${candidates[*]}) and no single one owns an existing deploy (${owners[*]:-<none>})." >&2
                echo "[install] Refusing to guess: re-run with --target-user NAME." >&2
                exit 1
            fi
        fi
    else
        TARGET_HOME="$HOME"
        TARGET_USER=$(whoami)
    fi
    export TARGET_HOME TARGET_USER
    # ELEVATE is "sudo" when running as non-root, empty when already root
    if [[ $(id -u) -ne 0 ]]; then
        export ELEVATE="sudo"
    else
        export ELEVATE=""
    fi
    echo "[install] Target: ~$TARGET_USER ($TARGET_HOME)"
}

# ---------------------------------------------------------------------------
# Root privilege helper
# ---------------------------------------------------------------------------
# A few steps write into system directories and therefore need root. When
# sudo cannot be used without a password those steps are skipped with a
# warning instead of aborting the whole install: the desktop itself does not
# depend on them, and the user can rerun the installer with sudo later.
HAVE_SUDO=1
if [[ $(id -u) -ne 0 ]] && ! sudo -n true &>/dev/null; then
    HAVE_SUDO=0
fi

require_sudo() {
    local what="$1"
    if [[ $HAVE_SUDO -eq 1 ]]; then
        return 0
    fi
    echo "[install] WARN: $what needs root, but sudo is not available without a password — skipped." >&2
    echo "[install]       Rerun this installer with sudo to complete it." >&2
    return 1
}

# ---------------------------------------------------------------------------
# Banner
# ---------------------------------------------------------------------------
banner() {
    echo ""
    echo "============================================================"
    echo "  end4-pC Installer"
    echo "  Target: ~$TARGET_USER"
    echo "============================================================"
    echo ""
}

# ---------------------------------------------------------------------------
# Source package installer
# ---------------------------------------------------------------------------
install_packages() {
    echo "[install] Installing system packages..."
    # shellcheck source=install-system.sh
    source "$SOURCE_DIR/install-system.sh"
    install_packages
}

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
# Copy a file into place atomically.
#
# GNU install and cp both unlink or truncate the destination, so the file is
# briefly missing or empty. Hyprland re-reads its config on every reload, and
# a reload that lands in that window fails with
# "cannot open ~/.config/hypr/hyprland.lua: No such file or directory",
# which Hyprland then keeps reporting until the next reload. Writing to a
# temporary file in the same directory and renaming it makes the swap
# atomic, so the config is never observed in a broken state.
deploy_atomic() {
    local src="$1" dest="$2" mode="${3:-644}"
    local tmp
    tmp=$(mktemp "${dest}.XXXXXX")
    cat "$src" > "$tmp"
    chmod "$mode" "$tmp"
    mv -f "$tmp" "$dest"
    # When install.sh runs under sudo, mktemp creates the file as root. Hand
    # it back to the target user so the desktop can still edit it later.
    if [[ $(id -u) -eq 0 && -n "${TARGET_USER:-}" ]]; then
        chown "$TARGET_USER:" "$dest" 2>/dev/null || true
    fi
}

# ---------------------------------------------------------------------------
# Quickshell config
# ---------------------------------------------------------------------------
install_qs_config() {
    echo "[install] Deploying Quickshell config..."
    local dest="$TARGET_HOME/.config/quickshell/end4-pC"
    mkdir -p "$(dirname "$dest")"
    # Never copy the checkout's .git directory or Python bytecode into the
    # deployed config. Runtime output (state/: the command bridge JSON and the
    # merged config), the .sync user layer with its backups, and the other
    # live-only files are excluded too: they exist only in the deployed tree,
    # and --delete would otherwise wipe them on every install (sync.sh's
    # qs_keep protects exactly the same paths).
    rsync -av --delete --exclude '/dots/' --exclude '/.omp/' --exclude '/file:/' \
        --exclude '/.git/' --exclude '/.cache/' --exclude '/.cargo/' \
        --exclude '__pycache__/' --exclude '*.pyc' \
        --exclude '/state/' --exclude '/.sync/' --exclude '/.superpowers/' \
        --exclude '/verification_complete.txt' --exclude '/.backup-*/' \
        "$SOURCE_DIR/" "$dest/"

    # The keep-awake idle lock is held by a fixed-name user unit so a shell
    # reload cannot orphan it (and leave idle timeouts permanently disabled).
    install -Dm644 "$SOURCE_DIR/systemd/user/end4pc-keep-awake.service" \
        "$TARGET_HOME/.config/systemd/user/end4pc-keep-awake.service"

    # Patch QUICKSHELL_CONFIG_NAME="ii" → "end4-pC" in installed scripts
    find "$dest/scripts" -type f -name '*.sh' -print0 | while IFS= read -r -d '' f; do
        if grep -q 'QUICKSHELL_CONFIG_NAME="ii"' "$f" 2>/dev/null; then
            sed -i 's/QUICKSHELL_CONFIG_NAME="ii"/QUICKSHELL_CONFIG_NAME="end4-pC"/g' "$f"
        fi
    done
}

# ---------------------------------------------------------------------------
# Lock screen watchdog
# ---------------------------------------------------------------------------
# The guard is the only recovery path for a shell that dies while the session
# is locked. It must be installed AND enabled: a unit sitting in ~/.config is
# useless if no target wants it. Enabling via default.target.wants works even
# when the installer runs as root for another user (no `systemctl --user`
# session needed here).
install_lock_guard() {
    echo "[install] Deploying lock screen watchdog..."
    local bin_dir="$TARGET_HOME/.local/bin"
    local unit_dir="$TARGET_HOME/.config/systemd/user"
    local wants_dir="$unit_dir/default.target.wants"

    install -Dm755 "$SOURCE_DIR/scripts/lock/end4pc-lock-guard" \
        "$bin_dir/end4pc-lock-guard"
    install -Dm644 "$SOURCE_DIR/systemd/user/end4pc-lock-guard.service" \
        "$unit_dir/end4pc-lock-guard.service"
    mkdir -p "$wants_dir"
    ln -sfn ../end4pc-lock-guard.service \
        "$wants_dir/end4pc-lock-guard.service"

    if [[ $(id -u) -eq 0 && -n "${TARGET_USER:-}" ]]; then
        chown "$TARGET_USER:" \
            "$bin_dir/end4pc-lock-guard" \
            "$unit_dir/end4pc-lock-guard.service" \
            "$wants_dir/end4pc-lock-guard.service" 2>/dev/null || true
    fi

    # Pick the unit up in the current session when we are running as the
    # target user; otherwise it starts with that user's next session.
    if [[ "${TARGET_USER:-}" == "$(id -un)" ]]; then
        systemctl --user daemon-reload 2>/dev/null || true
        systemctl --user enable --now end4pc-lock-guard.service 2>/dev/null || true
    fi
}

# ---------------------------------------------------------------------------
# Touchpad tap ripple observer
# ---------------------------------------------------------------------------
# Watches multitouch tap gestures (3/4/5 fingers) and fires the Mouse click
# ripple shortcuts. The observer script itself ships inside the deployed
# Quickshell config (scripts/touchpad-tap-ripple.py), so only the unit needs
# installing here; enable it via default.target.wants like the lock guard.
install_touchpad_tap_ripple() {
    echo "[install] Deploying touchpad tap ripple observer..."
    local unit_dir="$TARGET_HOME/.config/systemd/user"
    local wants_dir="$unit_dir/default.target.wants"

    install -Dm644 "$SOURCE_DIR/systemd/user/end4pc-touchpad-tap-ripple.service" \
        "$unit_dir/end4pc-touchpad-tap-ripple.service"
    mkdir -p "$wants_dir"
    ln -sfn ../end4pc-touchpad-tap-ripple.service \
        "$wants_dir/end4pc-touchpad-tap-ripple.service"

    if [[ $(id -u) -eq 0 && -n "${TARGET_USER:-}" ]]; then
        chown "$TARGET_USER:" \
            "$unit_dir/end4pc-touchpad-tap-ripple.service" \
            "$wants_dir/end4pc-touchpad-tap-ripple.service" 2>/dev/null || true
    fi

    if [[ "${TARGET_USER:-}" == "$(id -un)" ]]; then
        systemctl --user daemon-reload 2>/dev/null || true
        systemctl --user enable --now end4pc-touchpad-tap-ripple.service 2>/dev/null || true
    fi
}

# ---------------------------------------------------------------------------
# Hyprland config
# ---------------------------------------------------------------------------
# The theme owns the Hyprland config: it ships the managed files under
# dots/.config/hypr and deploys them to ~/.config/hypr.
# ~/.config/hypr/custom stays user-owned and is never touched.
install_hyprland_config() {
    echo "[install] Deploying Hyprland config..."
    local src="$DOTS_SOURCE/.config/hypr"
    local dest="$TARGET_HOME/.config/hypr"
    if [[ ! -d "$src" ]]; then
        echo "[install] WARN: hyprland config source not found at $src" >&2
        return
    fi
    mkdir -p "$dest"

    # Same contract as sync.sh: the whole tree is synced WITHOUT --delete, so
    # live-only files are never erased. custom/, monitors.lua and profiles/
    # exist only in the live tree; hypridle.conf is generated by the shell
    # from config.json; colors.* are rewritten by the colour pipeline and a
    # shellOverrides/ carries local tuning. Deploying the repo copies of those
    # silently reverts the running system (sync.sh excludes exactly these).
    rsync -a \
        --exclude '/custom/' \
        --exclude '/monitors.lua' \
        --exclude '/profiles/' \
        --exclude '/hypridle.conf' \
        --exclude '/shellOverrides/' \
        --exclude '/hyprland/shellOverrides/' \
        --exclude '/hyprland/colors.lua' \
        --exclude '/hyprland/colors.conf' \
        --exclude '/hyprlock/colors.conf' \
        "$src/" "$dest/"

    # Shell overrides: written by the shell, seeded only when missing.
    if [[ -d "$src/hyprland/shellOverrides" ]]; then
        mkdir -p "$dest/hyprland/shellOverrides"
        rsync -a --ignore-existing "$src/hyprland/shellOverrides/" "$dest/hyprland/shellOverrides/"
    fi
}

# Apply the deployed Hyprland config to the running compositor. A session that
# came up in safe mode keeps its minimal config until a reload, so a correct
# tree on disk is not enough (sync.sh does the same reload after deploying).
# Skipped when no live instance exists: a fresh install has nothing to reload.
reload_hyprland() {
    if ! command -v hyprctl >/dev/null 2>&1; then
        echo "[install] hyprctl not found -- skipping Hyprland reload."
        return 0
    fi
    local target_uid runtime_dir signature display=""
    target_uid="$(id -u "$TARGET_USER" 2>/dev/null || echo 0)"
    runtime_dir="/run/user/$target_uid"
    if [[ $(id -u) -ne 0 && -n "${XDG_RUNTIME_DIR:-}" && -d "$XDG_RUNTIME_DIR" ]]; then
        runtime_dir="$XDG_RUNTIME_DIR"
    fi
    signature="$(XDG_RUNTIME_DIR="$runtime_dir" \
        bash "$SOURCE_DIR/scripts/hyprland/live-hypr-instance.sh" 2>/dev/null)" || signature=""
    if [[ -z "$signature" || ! -S "$runtime_dir/hypr/$signature/.socket.sock" ]]; then
        echo "[install] No running Hyprland instance -- config applies at next login."
        return 0
    fi
    if [[ -z "${WAYLAND_DISPLAY:-}" || ! -S "$runtime_dir/${WAYLAND_DISPLAY:-}" ]]; then
        local sock
        for sock in "$runtime_dir"/wayland-*; do
            if [[ -S "$sock" ]]; then
                display="${sock##*/}"
                break
            fi
        done
    else
        display="$WAYLAND_DISPLAY"
    fi
    local -a hypr_env=(env "XDG_RUNTIME_DIR=$runtime_dir" "HYPRLAND_INSTANCE_SIGNATURE=$signature")
    [[ -n "$display" ]] && hypr_env+=("WAYLAND_DISPLAY=$display")
    local -a prefix=()
    if [[ $(id -u) -eq 0 && "$TARGET_USER" != root ]] && command -v runuser >/dev/null 2>&1; then
        prefix=(runuser -u "$TARGET_USER" --)
    fi
    if ! "${prefix[@]}" "${hypr_env[@]}" hyprctl reload >/dev/null 2>&1; then
        echo "[install] WARN: hyprctl reload failed -- reload manually (Super+Shift+R or hyprctl reload)." >&2
        return 1
    fi
    sleep 0.5
    local errors
    errors="$("${prefix[@]}" "${hypr_env[@]}" hyprctl configerrors 2>&1 || true)"
    if [[ -n "${errors// /}" ]]; then
        echo "[install] WARN: Hyprland reports config errors after reload:" >&2
        printf '%s\n' "$errors" | sed 's/^/  /' >&2
        return 1
    fi
    echo "[install] Hyprland reloaded (instance $signature); configerrors is empty."
}

# ---------------------------------------------------------------------------
# Bluetooth volume (WirePlumber)
# ---------------------------------------------------------------------------
# Some headsets ignore AVRCP volume: pavucontrol and the shell change the
# percentage but the loudness stays the same. The fragment forces PipeWire
# software attenuation. The directory is user-owned, so only our file is
# copied — never a --delete sync.
install_wireplumber_config() {
    local src="$DOTS_SOURCE/.config/wireplumber/wireplumber.conf.d"
    local dest="$TARGET_HOME/.config/wireplumber/wireplumber.conf.d"
    local file
    [[ -d "$src" ]] || {
        echo "[install] WARN: no WirePlumber fragment in dots/.config/wireplumber" >&2
        return
    }
    echo "[install] Deploying WirePlumber audio config..."
    mkdir -p "$dest"
    for file in "$src"/*; do
        [[ -f "$file" ]] || continue
        deploy_atomic "$file" "$dest/${file##*/}"
    done
    if [[ $(id -u) -eq 0 && -n "${TARGET_USER:-}" ]]; then
        chown "$TARGET_USER:" "$dest"/* 2>/dev/null || true
    fi
}

restart_wireplumber() {
    local -a prefix=()
    if [[ $(id -u) -eq 0 && -n "${TARGET_USER:-}" && "$TARGET_USER" != root ]] \
            && command -v runuser >/dev/null 2>&1; then
        local uid
        uid=$(id -u "$TARGET_USER" 2>/dev/null || echo 0)
        prefix=(runuser -u "$TARGET_USER" -- env "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus")
    fi
    # Restarting WirePlumber drops the Bluetooth link on some stacks. Remember
    # what was connected and reconnect it so the desktop does not lose audio.
    local connected=""
    if command -v bluetoothctl >/dev/null 2>&1; then
        connected=$("${prefix[@]}" bluetoothctl devices Connected 2>/dev/null | awk '/^Device /{print $2}' | tr '\n' ' ')
    fi
    if "${prefix[@]}" systemctl --user restart wireplumber >/dev/null 2>&1; then
        echo "[install] WirePlumber restarted (Bluetooth software volume active)"
        if [[ -n "$connected" ]]; then
            sleep 2
            local mac
            for mac in $connected; do
                "${prefix[@]}" timeout 15 bluetoothctl connect "$mac" >/dev/null 2>&1 || true
            done
        fi
    else
        echo "[install] WARN: could not restart WirePlumber; log out and back in to apply." >&2
    fi
}

# ---------------------------------------------------------------------------
# Default keybinds
# ---------------------------------------------------------------------------
# All keybinds now come from one JSON catalog (defaults/hyprland/keybinds.json)
# which is rendered into the live main/custom Lua files by the migrated
# sync.sh. install_qs_config already deployed sync.sh, the catalog, the
# generator and the QML command bridge into ~/.config/quickshell/end4-pC, so
# delegate here instead of duplicating the generation logic. sync.sh detects
# the target user itself (SUDO_USER under sudo), so this is correct even when
# the installer runs elevated. --no-reload avoids reloading Hyprland mid-install.
install_keybind_defaults() {
    local deployed_sync="$TARGET_HOME/.config/quickshell/end4-pC/sync.sh"
    local commands_json="$TARGET_HOME/.config/quickshell/end4-pC/state/generated-commands.json"

    if [[ ! -f "$deployed_sync" || ! -f "$SOURCE_DIR/defaults/hyprland/keybinds.json" ]]; then
        echo "[install] WARN: keybind catalog or sync.sh missing; skipping keybind generation" >&2
        return 0
    fi

    echo "[install] Generating keybinds from catalog..."
    # Run the deployed sync.sh as the target user. Sudo-based user switching
    # is deliberately not used: root -> user depends on sudoers rules that
    # commonly deny it ("root : user NOT in sudoers"), and under `set -e` that
    # denial aborts the whole install. runuser (util-linux) needs no policy;
    # when it is also unavailable the final chown below covers a root-run
    # generation.
    local -a run_as=()
    if [[ -n "${TARGET_USER:-}" && "${TARGET_USER}" != "$(id -un)" ]]; then
        if command -v runuser >/dev/null 2>&1; then
            run_as=(runuser -u "$TARGET_USER" --)
        else
            echo "[install] WARN: runuser not found; generating keybinds as $(id -un)" >&2
        fi
    fi

    local -a sync_cmd=("$deployed_sync" --keybinds-only --no-reload)
    local rc=0
    "${run_as[@]}" env HOME="$TARGET_HOME" "${sync_cmd[@]}" || rc=$?
    if [[ $rc -ne 0 ]]; then
        echo "[install] ERROR: keybind generation failed (sync.sh exited $rc)" >&2
        return 1
    fi

    # sync.sh exits 0 without writing anything while the session is locked
    # (a hot-reload would tear down the lock surface). The installer has
    # already rewritten the live config by this point, so the guard protects
    # nothing here; retry forced instead of failing the smoke check at the
    # very end of a long install.
    if [[ ! -s "$commands_json" ]]; then
        echo "[install] WARN: command bridge JSON missing (locked session?); retrying with --force" >&2
        "${run_as[@]}" env HOME="$TARGET_HOME" "${sync_cmd[@]}" --force || rc=$?
        if [[ $rc -ne 0 ]]; then
            echo "[install] ERROR: keybind generation failed (sync.sh exited $rc)" >&2
            return 1
        fi
    fi

    # The generator writes as the invoking user; make sure the live Hyprland
    # files and the command bridge are owned by the target user either way.
    if [[ $(id -u) -eq 0 && -n "${TARGET_USER:-}" ]]; then
        chown "$TARGET_USER:" \
            "$TARGET_HOME/.config/hypr/hyprland/keybinds.lua" \
            "$TARGET_HOME/.config/hypr/custom/keybinds.lua" \
            "$commands_json" 2>/dev/null || true
    fi
}

# ---------------------------------------------------------------------------
# Session restore (hypr-persist) config
# ---------------------------------------------------------------------------
# The package itself is installed by install-system.sh; here we wire the
# daemon into Hyprland and seed its
# config. Both steps are idempotent and user edits are never overwritten.
install_session_restore_config() {
    [[ $SESSION_RESTORE -eq 1 ]] || {
        echo "[install] Session restore: skipped (SESSION_RESTORE=0)"
        return 0
    }

    # One shared helper with sync.sh, so a fresh install and a full re-sync
    # deploy exactly the same autostart line and config.
    bash "$SOURCE_DIR/scripts/hypr-session-restore/deploy.sh" \
        --source-dir "$SOURCE_DIR" \
        --target-home "$TARGET_HOME" \
        --target-user "${TARGET_USER:-}"
}

# ---------------------------------------------------------------------------
# Session environment (systemd display refresh)
# ---------------------------------------------------------------------------
# Hyprland's children get the live DISPLAY/WAYLAND_DISPLAY, but the systemd
# user manager keeps stale values from an earlier login. A shell started
# through systemd then gives X11 clients a dead DISPLAY (Steam fails with
# "Unable to open X11 display"). Wire sync-session-env.sh into the Hyprland
# start so the user manager is refreshed every login.
install_session_env_config() {
    bash "$SOURCE_DIR/scripts/hyprland/deploy-session-env.sh" \
        --source-dir "$SOURCE_DIR" \
        --target-home "$TARGET_HOME" \
        --target-user "${TARGET_USER:-}"
}

# ---------------------------------------------------------------------------
# Hyprland env vars
# ---------------------------------------------------------------------------
patch_hyprland_env() {
    echo "[install] Patching Hyprland env vars..."
    local envlua="$TARGET_HOME/.config/hypr/hyprland/env.lua"
    [[ -f "$envlua" ]] || return 0

    # The patch is applied to a copy and then swapped in atomically, so a
    # Hyprland reload never sees a half-patched env.lua: env.lua decides which
    # Quickshell config is started, and a reload in the middle of the patch
    # would start the wrong one.
    local tmp
    tmp=$(mktemp "${envlua}.XXXXXX")
    cp "$envlua" "$tmp"

    # qsConfig in env.lua
    if ! grep -q 'qsConfig.*end4-pC' "$tmp"; then
        sed -i '/hl\.env.*qsConfig/d' "$tmp"
        printf '\nhl.env("qsConfig", "end4-pC")\n' >> "$tmp"
    fi

    # ILLOGICAL_IMPULSE_VIRTUAL_ENV in env.lua
    if ! grep -q 'ILLOGICAL_IMPULSE_VIRTUAL_ENV' "$tmp"; then
        printf '\nhl.env("ILLOGICAL_IMPULSE_VIRTUAL_ENV", "%s/.local/state/quickshell/.venv")\n' \
            "$TARGET_HOME" >> "$tmp"
    fi

    # Qt draws its own titlebar on Wayland; this drops the decoration and with
    # it the close/maximize/minimize buttons. GTK apps are handled by
    # configure_window_decorations below.
    if [[ $DISABLE_WINDOW_BUTTONS -eq 1 ]] && ! grep -q 'QT_WAYLAND_DISABLE_WINDOWDECORATION' "$tmp"; then
        printf '\nhl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")\n' >> "$tmp"
    fi

    chmod --reference="$envlua" "$tmp" 2>/dev/null || chmod 644 "$tmp"
    mv -f "$tmp" "$envlua"

    # qsConfig in variables.lua (qsConfig is read from here by execs.lua)
    local varslua="$TARGET_HOME/.config/hypr/hyprland/variables.lua"
    if [[ -f "$varslua" ]]; then
        tmp=$(mktemp "${varslua}.XXXXXX")
        cp "$varslua" "$tmp"
        if grep -q 'hl\.env.*qsConfig.*ii' "$tmp"; then
            sed -i 's/hl\.env("qsConfig", "ii")/hl.env("qsConfig", "end4-pC")/' "$tmp"
        elif ! grep -q 'qsConfig.*end4-pC' "$tmp"; then
            printf '\nhl.env("qsConfig", "end4-pC")\n' >> "$tmp"
        fi
        chmod --reference="$varslua" "$tmp" 2>/dev/null || chmod 644 "$tmp"
        mv -f "$tmp" "$varslua"
    fi
}

# ---------------------------------------------------------------------------
# Hyprland Lua config: make the shell's animation overrides load
# ---------------------------------------------------------------------------
patch_hyprland_lua() {
    echo "[install] Patching Hyprland Lua config..."
    # The Lua entrypoint stays at ~/.config/hypr/hyprland.lua: that is the only
    # path Hyprland loads a Lua config from.
    local luafile="$TARGET_HOME/.config/hypr/hyprland.lua"
    [[ -f "$luafile" ]] || return 0

    # Animation presets are written to shellOverrides/animations.lua; without
    # this require the preset selection in the settings has no effect.
    local animfile="$TARGET_HOME/.config/hypr/hyprland/shellOverrides/animations.lua"
    mkdir -p "$(dirname "$animfile")"
    if [[ ! -f "$animfile" ]]; then
        printf -- '-- Animation preset overrides, managed by the end4-pC settings panel.\n' > "$animfile"
        echo "[install] Created $animfile"
    fi

    local need='require("hyprland/shellOverrides/animations")'
    if ! grep -qF "$need" "$luafile"; then
        printf '\n-- end4-pC: animation preset overrides\n%s\n' "$need" >> "$luafile"
        echo "[install] Added animation-override require to $luafile"
    fi
}

# ---------------------------------------------------------------------------
# Hyprland shell autostart: no sleep, no pgrep
# ---------------------------------------------------------------------------
# This checkout does not vendor hyprland.lua, so it cannot be fixed in dots/.
# Patch the deployed entrypoint in place instead. The old line used a fixed
# `sleep 5` and `pgrep -x qs`, which matched the process name instead of the
# config and made the panel appear ~5s late (or duplicate it). `qs -n` is
# Quickshell's --no-duplicate flag and handles both cases by config path.
patch_hyprland_autostart() {
    local luafile="$TARGET_HOME/.config/hypr/hyprland.lua"
    [[ -f "$luafile" ]] || return 0

    python3 "$SCRIPT_DIR/scripts/hyprland/patch-autostart.py" --file "$luafile"
}

# ---------------------------------------------------------------------------
# Clipboard history watchers
# ---------------------------------------------------------------------------
# The shell's history popover only mirrors `cliphist list`, so the wl-paste
# watchers in execs.lua must be active. Older configs shipped them commented
# out because of a stale "ii QS not running" note. The patch script is
# idempotent and keeps the duplicate plain watcher disabled.
patch_clipboard_watchers() {
    local execsfile="$TARGET_HOME/.config/hypr/hyprland/execs.lua"
    [[ -f "$execsfile" ]] || return 0

    python3 "$SCRIPT_DIR/scripts/hyprland/patch-clipboard-watchers.py" --file "$execsfile"
}

# ---------------------------------------------------------------------------
# Undecorated normal windows
# ---------------------------------------------------------------------------
# Hyprland draws no titlebar, but it still adds a border, rounded corners and
# a shadow to every normal window. An app that keeps its own top strip or
# shadow then leaves a small border/corner artifact at the top. Make all
# normal windows fully undecorated; layer-shell / shell overlay windows keep
# their own layer rules and are unaffected by this block.
BEGIN_UNDECORATED='-- >>> end4-pC undecorated windows (managed)'
END_UNDECORATED='-- <<< end4-pC undecorated windows'
patch_hyprland_undecorated_windows() {
    [[ $UNDECORATED_WINDOWS -eq 1 ]] || {
        echo "[install] Normal windows: keeping Hyprland border/rounding/shadow (UNDECORATED_WINDOWS=0)"
        return 0
    }

    local conffile="$TARGET_HOME/.config/hypr/hyprland/general.lua"
    [[ -f "$conffile" ]] || {
        echo "[install] Normal windows: $conffile not found — skipping."
        return 0
    }
    cp -p "$conffile" "$conffile.app-theming-backup" 2>/dev/null || true

    local block="$BEGIN_UNDECORATED
hl.config({
    general = { border_size = 0 },
    decoration = {
        rounding = 0,
        shadow = { enabled = false }
    }
})
$END_UNDECORATED"

    local existing
    existing="$(cat "$conffile")"
    local tmp
    tmp=$(mktemp "${conffile}.XXXXXX")
    if [[ "$existing" == *"$BEGIN_UNDECORATED"* && "$existing" == *"$END_UNDECORATED"* ]]; then
        local prefix="${existing%%"$BEGIN_UNDECORATED"*}"
        local suffix="${existing#*"$END_UNDECORATED"}"
        printf '%s' "$prefix" > "$tmp"
        printf '%s\n' "$block" >> "$tmp"
        printf '%s' "$suffix" >> "$tmp"
    else
        printf '%s\n' "$existing" > "$tmp"
        printf '\n%s\n' "$block" >> "$tmp"
    fi
    mv -f "$tmp" "$conffile"
    chown "$TARGET_USER" "$conffile" 2>/dev/null || true
    echo "[install] Normal windows: border/rounding/shadow disabled (log out and back in)."
}

# ---------------------------------------------------------------------------
# Window titlebar buttons
# ---------------------------------------------------------------------------
# Hyprland never draws a titlebar: the close/maximize/minimize buttons belong
# to the toolkit the app uses (GTK, Qt, Electron, ...). That is why there is
# no option for them in hyprland.conf, and why the switch lives in the toolkit
# configuration:
#
#   GTK 3/4          gtk-decoration-layout=":"      no buttons, titlebar stays
#   Qt (Wayland)     QT_WAYLAND_DISABLE_WINDOWDECORATION=1  no titlebar at all
#                    (written into hyprland/env.lua by patch_hyprland_env)
#   GNOME/Electron   button-layout="" via gsettings
#
# Apps read these at startup, so they have to be restarted to pick the change
# up. Set DISABLE_WINDOW_BUTTONS=0 to keep the buttons.
configure_window_decorations() {
    if [[ $DISABLE_WINDOW_BUTTONS -ne 1 ]]; then
        echo "[install] Window titlebar buttons: kept (DISABLE_WINDOW_BUTTONS=0)"
        return 0
    fi
    echo "[install] Disabling window titlebar buttons..."

    # An empty layout ("left:right") removes the buttons but keeps the
    # titlebar, which is all GTK offers: the headerbar itself is app UI, not
    # a decoration, and cannot be switched off from the outside.
    local ini
    for ini in "$TARGET_HOME/.config/gtk-3.0/settings.ini" "$TARGET_HOME/.config/gtk-4.0/settings.ini"; do
        mkdir -p "$(dirname "$ini")"
        if [[ ! -f "$ini" ]]; then
            printf '[Settings]\n' > "$ini"
        elif ! grep -q '^\[Settings\]' "$ini"; then
            # GTK ignores keys outside a group, so add the header if missing.
            local tmp
            tmp=$(mktemp "${ini}.XXXXXX")
            { printf '[Settings]\n'; cat "$ini"; } > "$tmp"
            chmod --reference="$ini" "$tmp" 2>/dev/null || chmod 644 "$tmp"
            mv -f "$tmp" "$ini"
        fi
        if grep -q '^gtk-decoration-layout=' "$ini"; then
            sed -i 's|^gtk-decoration-layout=.*|gtk-decoration-layout=:|' "$ini"
        else
            printf 'gtk-decoration-layout=:\n' >> "$ini"
        fi
        chown "$TARGET_USER" "$ini" 2>/dev/null || true
    done

    # Some Electron/Chromium builds read the GNOME setting instead of the GTK
    # one. Best effort: dconf needs the user's D-Bus session, which is not
    # there when the installer runs from a TTY.
    if command -v gsettings >/dev/null 2>&1; then
        local -a gs=(gsettings)
        if [[ $(id -u) -eq 0 ]] && id "$TARGET_USER" &>/dev/null; then
            gs=(sudo -u "$TARGET_USER" gsettings)
        fi
        if ! timeout 10 "${gs[@]}" set org.gnome.desktop.wm.preferences button-layout ':' 2>/dev/null; then
            echo "[install] NOTE: could not write the GNOME button-layout (no D-Bus session)." >&2
            echo "[install]       Run: gsettings set org.gnome.desktop.wm.preferences button-layout ':'" >&2
        fi
    fi
}

# ---------------------------------------------------------------------------
# External application window theming
# ---------------------------------------------------------------------------
# Push the current mode to GTK/Qt apps once at install time so they already
# match the shell before the first dark-mode toggle. The shell keeps them in
# sync afterwards via switchwall.sh.
apply_app_theming() {
    if [[ $APP_THEMING -ne 1 ]]; then
        echo "[install] App window theming: skipped (APP_THEMING=0)"
        return 0
    fi

    local script="$SOURCE_DIR/scripts/theming/app-theming.sh"
    if [[ ! -f "$script" ]]; then
        echo "[install] WARN: app-theming.sh not found — skipping app theming." >&2
        return 0
    fi

    local -a gs=(gsettings)
    if [[ $(id -u) -eq 0 ]] && id "$TARGET_USER" &>/dev/null; then
        gs=(sudo -u "$TARGET_USER" gsettings)
    fi

    local mode="light" scheme=""
    if command -v gsettings >/dev/null 2>&1; then
        # A gsettings read is fast, but sudo/NSS or a wedged dconf service can
        # stall it; never let the installer block on it (pipefail + set -e).
        scheme=$(timeout 10 "${gs[@]}" get org.gnome.desktop.interface color-scheme 2>/dev/null | tr -d "'" || true)
        [[ "$scheme" == "prefer-dark" ]] && mode="dark"
    fi

    local provisioner="$SOURCE_DIR/scripts/theming/theme-provision.sh"
    if [[ $APP_THEME_PACKAGES -eq 1 && -f "$provisioner" ]]; then
        echo "[install] Detecting compatible app themes..."
        if [[ $(id -u) -eq 0 ]] && id "$TARGET_USER" &>/dev/null; then
            sudo -u "$TARGET_USER" env HOME="$TARGET_HOME" \
                XDG_CONFIG_HOME="$TARGET_HOME/.config" \
                XDG_STATE_HOME="$TARGET_HOME/.local/state" \
                bash "$provisioner" "$mode" --install >/dev/null 2>&1 || true
        else
            bash "$provisioner" "$mode" --install >/dev/null 2>&1 || true
        fi
    fi

    echo "[install] Applying app window theming ($mode)..."
    if [[ $(id -u) -eq 0 ]] && id "$TARGET_USER" &>/dev/null; then
        sudo -u "$TARGET_USER" env HOME="$TARGET_HOME" \
            XDG_CONFIG_HOME="$TARGET_HOME/.config" \
            XDG_STATE_HOME="$TARGET_HOME/.local/state" \
            bash "$script" "$mode" >/dev/null 2>&1 || true
    else
        bash "$script" "$mode" >/dev/null 2>&1 || true
    fi
}

# Qt apps default to Breeze when QT_STYLE_OVERRIDE is unset/breeze, which makes
# Dolphin stay light in dark mode. Switch the Hyprland env to Kvantum; the Qt
# side of app-theming.sh then drives Kvantum's MaterialAdw + qt6ct matugen palette.
# This file is owned by the base install, so back it up before touching it.
apply_qt_style_env() {
    if [[ $APP_THEMING_QT_ENV -ne 1 ]]; then
        echo "[install] Qt style env: skipped (APP_THEMING_QT_ENV=0)"
        return 0
    fi
    local env_file="$TARGET_HOME/.config/hypr/hyprland/env.lua"
    if [[ ! -f "$env_file" ]]; then
        echo "[install] Qt style env: $env_file not found — skipping."
        return 0
    fi
    cp -p "$env_file" "$env_file.app-theming-backup" 2>/dev/null || true
    # QT_STYLE_OVERRIDE forces a single style on every Qt app and breaks KDE
    # apps (e.g. System Settings) under Kvantum. Route through qt6ct instead:
    # app-theming.sh sets qt6ct's style (fusion) and the matugen palette.
    if grep -q 'QT_STYLE_OVERRIDE' "$env_file"; then
        # Remove any stale override so KDE apps follow qt6ct/widgetStyle.
        local tmp owner mode
        owner="$(stat -c '%u:%g' "$env_file" 2>/dev/null || printf '%s:%s' "$(id -u)" "$(id -g)")"
        mode="$(stat -c '%a' "$env_file" 2>/dev/null || printf '644')"
        tmp=$(mktemp "${env_file}.XXXXXX")
        grep -v 'QT_STYLE_OVERRIDE' "$env_file" > "$tmp" || true
        mv -f "$tmp" "$env_file"
        # mktemp is root-owned 0600 when install.sh runs under sudo. Restore
        # the user's ownership and mode or Hyprland can no longer read it.
        chown "$owner" "$env_file" 2>/dev/null || true
        chmod "$mode" "$env_file" 2>/dev/null || true
    fi
    echo "[install] Qt style routed via qt6ct (log out and back in for running apps)."
}

# Matugen overwrites gtk.css on every apply. A post_hook makes matugen itself
# re-inject the guarded MD3 block, so the layer survives even if applycolor.sh
# fails. Idempotent, backed up, and opt-out.
install_matugen_app_hooks() {
    if [[ $APP_THEMING_MATUGEN_HOOK -ne 1 ]]; then
        echo "[install] Matugen app hooks: skipped (APP_THEMING_MATUGEN_HOOK=0)"
        return 0
    fi
    local cfg="$TARGET_HOME/.config/matugen/config.toml"
    if [[ ! -f "$cfg" ]]; then
        echo "[install] Matugen app hooks: $cfg not found — skipping."
        return 0
    fi
    cp -p "$cfg" "$cfg.app-theming-backup" 2>/dev/null || true
    local owner mode
    owner="$(stat -c '%u:%g' "$cfg" 2>/dev/null || printf '%s:%s' "$(id -u)" "$(id -g)")"
    mode="$(stat -c '%a' "$cfg" 2>/dev/null || printf '644')"
    local script="$TARGET_HOME/.config/quickshell/end4-pC/scripts/theming/app-theming.sh"
    local hook="post_hook = 'bash $script --refresh >/dev/null 2>&1 || true'"
    local section tmp
    for section in templates.gtk3 templates.gtk4; do
        tmp="$(mktemp)"
        awk -v sec="$section" -v hook="$hook" '
            /^\[/ {
                if (insec && !has && !printed) { print hook; printed=1 }
                insec = ($0 == "[" sec "]"); has=0; printed=0; print; next
            }
            insec && /^[[:space:]]*post_hook/ { has=1 }
            { print }
            END { if (insec && !has && !printed) print hook }
        ' "$cfg" > "$tmp"
        mv "$tmp" "$cfg"
        # Under sudo the replacement is root-owned 0600; matugen runs as the
        # desktop user and would silently fail to read it (empty palette,
        # light Qt apps). Restore the original owner and mode.
        chown "$owner" "$cfg" 2>/dev/null || true
        chmod "$mode" "$cfg" 2>/dev/null || true
    done
    echo "[install] Matugen post-hooks installed for gtk3/gtk4."
}

# ---------------------------------------------------------------------------
# Fish shell
# ---------------------------------------------------------------------------
install_fish_config() {
    echo "[install] Deploying fish config..."
    local src="$DOTS_SOURCE/.config/fish"
    [[ -d "$src" ]] || { echo "[install] WARN: fish source not found at $src"; return; }
    mkdir -p "$TARGET_HOME/.config/fish"
    rsync -av --ignore-existing "$src/" "$TARGET_HOME/.config/fish/"

    # The rsync above never overwrites, so an existing install would keep a
    # stale history picker forever. fzf-history.fish is a managed file (the
    # sync.sh fish step owns the same path): always update it, while the
    # user's own config.fish and other conf.d files stay untouched.
    if [[ -f "$src/conf.d/fzf-history.fish" ]]; then
        install -Dm644 "$src/conf.d/fzf-history.fish" "$TARGET_HOME/.config/fish/conf.d/fzf-history.fish" \
            || echo "[install] WARN: could not update managed fish history file"
    fi

    # Generate the Material You fzf theme once at deploy time. The fish wrapper
    # regenerates it on demand after a wallpaper change; a missing palette is a
    # no-op, so this must never abort the install.
    local state_dir="$TARGET_HOME/.local/state/quickshell/user/generated"
    if [[ -f "$SCRIPT_DIR/scripts/colors/fzf-theme.py" ]]; then
        python3 "$SCRIPT_DIR/scripts/colors/fzf-theme.py" \
            "$state_dir/fzf-theme.opts" "$state_dir/colors.json" >/dev/null 2>&1 || true
    fi
}

# ---------------------------------------------------------------------------
# end4-pC control TUI (VNC / Wi-Fi / Bluetooth / AP)
# ---------------------------------------------------------------------------
install_control_tui() {
    echo "[install] Deploying end4-pC control TUI..."
    local src="$SOURCE_DIR/scripts/tui/end4pc-ctl"
    [[ -f "$src" ]] || { echo "[install] WARN: control TUI not found at $src"; return; }
    chmod +x "$src"
    chmod +x "$SOURCE_DIR/scripts/tui/end4pc-fast-sync"
    mkdir -p "$TARGET_HOME/.local/bin"
    ln -sfn "$src" "$TARGET_HOME/.local/bin/end4pc-ctl"
    ln -sfn "$SOURCE_DIR/scripts/tui/end4pc-fast-sync" "$TARGET_HOME/.local/bin/end4pc-fast-sync"
    # Short fish commands (vnc, wifi, bt, ap, end4pc-sync, ...) come from
    # dots/.config/fish/conf.d/end4pc-tui.fish via install_fish_config above.
}

# ---------------------------------------------------------------------------
# Kitty
# ---------------------------------------------------------------------------
install_kitty_config() {
    echo "[install] Deploying kitty config..."
    local src="$DOTS_SOURCE/.config/kitty"
    [[ -d "$src" ]] || { echo "[install] WARN: kitty source not found at $src"; return; }
    mkdir -p "$TARGET_HOME/.config/kitty"
    rsync -av --ignore-existing "$src/" "$TARGET_HOME/.config/kitty/"
}

# ---------------------------------------------------------------------------
# Oh My Posh
# ---------------------------------------------------------------------------
install_omp_config() {
    echo "[install] Deploying oh-my-posh config..."
    local src="$DOTS_SOURCE/.config/atomic.omp.json"
    [[ -f "$src" ]] || { echo "[install] WARN: omp source not found at $src"; return; }
    # The prompt themes live in the themes/ directory: that is the path the
    # fish configuration reads.
    mkdir -p "$TARGET_HOME/.config/oh-my-posh/themes"
    deploy_atomic "$src" "$TARGET_HOME/.config/oh-my-posh/themes/atomic.omp.json"
}

# ---------------------------------------------------------------------------
# Neovim bootstrap (lazy-lock.json triggers lazy.nvim on first launch)
# ---------------------------------------------------------------------------
install_nvim_bootstrap() {
    echo "[install] Deploying neovim bootstrap..."
    local src="$DOTS_SOURCE/.config/nvim/lazy-lock.json"
    [[ -f "$src" ]] || { echo "[install] WARN: lazy-lock.json not found at $src"; return; }
    mkdir -p "$TARGET_HOME/.config/nvim"
    if [[ ! -f "$TARGET_HOME/.config/nvim/lazy-lock.json" ]]; then
        cp "$src" "$TARGET_HOME/.config/nvim/lazy-lock.json"
        if [[ $(id -u) -eq 0 && -n "${TARGET_USER:-}" ]]; then
            chown "$TARGET_USER:" "$TARGET_HOME/.config/nvim/lazy-lock.json" 2>/dev/null || true
        fi
    fi
}

# ---------------------------------------------------------------------------
# Image preview config (fish + nvim)
# ---------------------------------------------------------------------------
# The fish abbreviation and the nvim keymaps/command are shipped as snippets
# and installed into the user's existing configs behind markers, so repeated
# install.sh runs never duplicate them.
install_image_preview_configs() {
    echo "[install] Installing image preview config..."
    local snippets="$SOURCE_DIR/features/image-preview"
    [[ -d "$snippets" ]] || return 0

    mkdir -p "$TARGET_HOME/.config/fish/conf.d"
    deploy_atomic "$snippets/fish.fish" "$TARGET_HOME/.config/fish/conf.d/image-preview.fish"

    mkdir -p "$TARGET_HOME/.config/nvim/lua/plugins"
    deploy_atomic "$snippets/nvim-image.lua" "$TARGET_HOME/.config/nvim/lua/plugins/image.lua"

    local keymaps="$TARGET_HOME/.config/nvim/lua/config/keymaps.lua"
    local marker="end4-pC image-preview keymaps"
    mkdir -p "$(dirname "$keymaps")"
    touch "$keymaps"
    if grep -qF "$marker" "$keymaps"; then
        echo "[install] image preview keymaps already present"
    else
        {
            printf '\n-- >>> %s >>>\n' "$marker"
            cat "$snippets/nvim-keymaps.lua"
            printf -- '-- <<< %s <<<\n' "$marker"
        } >> "$keymaps"
    fi

    if [[ $(id -u) -eq 0 && -n "${TARGET_USER:-}" ]]; then
        chown "$TARGET_USER:" "$TARGET_HOME/.config/fish/conf.d/image-preview.fish" \
            "$TARGET_HOME/.config/nvim/lua/plugins/image.lua" "$keymaps" 2>/dev/null || true
    fi
}

# ---------------------------------------------------------------------------
# Peek config (fish + nvim)
# ---------------------------------------------------------------------------
# The fish function and the nvim keymaps are shipped as snippets and appended
# behind markers so repeated install.sh runs never duplicate them.
install_peek_configs() {
    echo "[install] Installing peek config..."
    local snippets="$SOURCE_DIR/features/peek"
    [[ -d "$snippets" ]] || return 0

    mkdir -p "$TARGET_HOME/.config/fish/conf.d"
    deploy_atomic "$snippets/fish.fish" "$TARGET_HOME/.config/fish/conf.d/peek.fish"

    local keymaps="$TARGET_HOME/.config/nvim/lua/config/keymaps.lua"
    local marker="end4-pC peek keymaps"
    mkdir -p "$(dirname "$keymaps")"
    touch "$keymaps"
    if grep -qF "$marker" "$keymaps"; then
        echo "[install] peek keymaps already present"
    else
        {
            printf '\n-- >>> %s >>>\n' "$marker"
            cat "$snippets/nvim-keymaps.lua"
            printf -- '-- <<< %s <<<\n' "$marker"
        } >> "$keymaps"
    fi

    if [[ $(id -u) -eq 0 && -n "${TARGET_USER:-}" ]]; then
        chown "$TARGET_USER:" "$TARGET_HOME/.config/fish/conf.d/peek.fish" \
            "$keymaps" 2>/dev/null || true
    fi
}

# ---------------------------------------------------------------------------
# Python venv
# ---------------------------------------------------------------------------
# Pre-download the whisper 'base' model so the first STT use is not delayed.
# Needs network access; the model is cached in ~/.cache/huggingface.
# Set SKIP_STT_MODEL_DOWNLOAD=1 to skip it.
warm_stt_model() {
    local venv="$1"
    if [[ "${SKIP_STT_MODEL_DOWNLOAD:-0}" == "1" ]]; then
        echo "[install] SKIP_STT_MODEL_DOWNLOAD=1 set, skipping whisper model download."
        return 0
    fi
    if [[ ${OFFLINE:-0} -eq 1 ]]; then
        echo "[install] Offline mode: skipping whisper model download (no network access)."
        echo "[install] The first speech-to-text use will need the model cached in ~/.cache/huggingface."
        return 0
    fi
    echo "[install] Pre-downloading the whisper 'base' model (needs network access)..."
    echo "[install] The model cache lives in ~/.cache/huggingface"
    if "$venv/bin/python" -c "from faster_whisper import WhisperModel; WhisperModel('base', device='cpu', compute_type='int8')" >/dev/null 2>&1; then
        echo "[install] Whisper 'base' model is ready."
    else
        echo "[install] WARNING: could not pre-download the whisper model." >&2
        echo "[install] The first speech-to-text use will retry the download (network access required)." >&2
    fi
    return 0
}

install_python_venv() {
    echo "[install] Setting up Python venv..."
    local venv="$TARGET_HOME/.local/state/quickshell/.venv"
    mkdir -p "$(dirname "$venv")"
    # Only create the venv when it is missing, so that an existing one is
    # repaired instead of being recreated. The dependency install below runs
    # either way, which is what fixes a venv that predates faster-whisper.
    if [[ ! -x "$venv/bin/python" ]]; then
        python3 -m venv "$venv"
    fi
    if [[ ${OFFLINE:-0} -eq 1 ]]; then
        # Never touch the network: no pip upgrade, no plain pip install.
        if [[ -n "${OFFLINE_WHEELHOUSE:-}" && -d "$OFFLINE_WHEELHOUSE" ]]; then
            echo "[install] Python stage: installing deps from wheelhouse (offline)..."
            echo "[install] Offline mode: installing Python deps from wheelhouse: $OFFLINE_WHEELHOUSE"
            if ! "$venv/bin/pip" install --no-index --find-links="$OFFLINE_WHEELHOUSE" \
                pillow materialyoucolor loguru tqdm numpy opencv-python faster-whisper; then
                echo "[install] WARNING: wheelhouse install failed; some Python modules may be missing." >&2
            fi
        else
            if [[ -n "${OFFLINE_WHEELHOUSE:-}" ]]; then
                echo "[install] WARN: wheelhouse '$OFFLINE_WHEELHOUSE' does not exist; checking imports instead." >&2
            fi
            # Offline, no wheelhouse: only check that the required modules
            # import. A missing module is reported but never aborts the install.
            local module missing=""
            for module in PIL materialyoucolor loguru tqdm numpy cv2 faster_whisper; do
                if ! "$venv/bin/python" -c "import $module" >/dev/null 2>&1; then
                    missing+="$module "
                fi
            done
            if [[ -n "$missing" ]]; then
                echo "[install] Offline mode: missing Python modules in $venv: ${missing% }" >&2
                echo "[install]          Installed features that need them may not work until the" >&2
                echo "[install]          packages are available (e.g. via a wheelhouse)." >&2
            fi
        fi
    else
        echo "[install] Python stage: upgrading pip..."
        "$venv/bin/pip" install --upgrade pip
        echo "[install] Python stage: installing Python packages..."
        "$venv/bin/pip" install pillow materialyoucolor loguru tqdm numpy opencv-python faster-whisper
    fi
    # Fail loudly when the speech to text backend cannot run, instead of only
    # finding out at the first recording.
    echo "[install] Python stage: verifying imports..."
    if ! "$venv/bin/python" -c "import faster_whisper" >/dev/null 2>&1; then
        echo "[install] WARNING: faster-whisper is not importable in $venv - speech to text will not work." >&2
    fi
    warm_stt_model "$venv"
}

# ---------------------------------------------------------------------------
# illogical-impulse config seed
# ---------------------------------------------------------------------------
install_ii_config() {
    echo "[install] Seeding illogical-impulse config..."
    local dir="$TARGET_HOME/.config/illogical-impulse"
    local cfg="$dir/config.json"
    local overrides="$dir/user-overrides.json"
    local default_wallpaper="~/.config/quickshell/end4-pC/assets/images/default_wallpaper.png"
    local had_legacy=0
    [[ -f "$cfg" ]] && had_legacy=1
    mkdir -p "$dir"

    # The layered shell reads the user file; config.json is only its generated
    # compatibility mirror. A fresh install therefore has to seed the user
    # file, or the default wallpaper would never reach the shell.
    if [[ ! -f "$overrides" ]]; then
        if [[ $had_legacy -eq 1 ]]; then
            # Upgrade from an install that kept everything in config.json.
            # Migrate the differences once against the shipped system
            # defaults; Config.qml then finds the file and does not migrate
            # again with a different answer.
            python3 - "$cfg" "$SOURCE_DIR/defaults/system-config.json" "$overrides" <<'PY'
import json
import sys

legacy_path, system_path, out_path = sys.argv[1:4]

def load(path):
    try:
        with open(path, encoding="utf-8") as handle:
            return json.load(handle)
    except (OSError, ValueError):
        return {}

def diff(base, current):
    if not isinstance(current, dict):
        return {}
    out = {}
    for key, value in current.items():
        old = base.get(key) if isinstance(base, dict) else None
        if isinstance(value, dict) and isinstance(old, dict):
            child = diff(old, value)
            if child:
                out[key] = child
        elif old is not None and json.dumps(old, sort_keys=True) == json.dumps(value, sort_keys=True):
            continue
        else:
            out[key] = value
    return out

with open(out_path, "w", encoding="utf-8") as handle:
    json.dump(diff(load(system_path), load(legacy_path)), handle,
              ensure_ascii=False, separators=(",", ":"))
PY
        else
            cat > "$overrides" <<JSONEOF
{
  "background": {
    "wallpaperPath": "$default_wallpaper"
  }
}
JSONEOF
        fi
    fi

    # Seed the legacy mirror only when there was none, so pre-shell tools and
    # old readers still find a file. The shell overwrites it with the merged
    # tree on its first run.
    if [[ $had_legacy -eq 0 ]]; then
        cat > "$cfg" <<JSONEOF
{
  "background": {
    "wallpaperPath": "$default_wallpaper"
  }
}
JSONEOF
    fi

    if [[ $(id -u) -eq 0 && -n "${TARGET_USER:-}" ]]; then
        chown "$TARGET_USER:" "$cfg" "$overrides" 2>/dev/null || true
    fi
}

# ---------------------------------------------------------------------------
# SDDM greeter
# ---------------------------------------------------------------------------
install_sddm_theme() {
    require_sudo "the SDDM greeter" || return 0
    echo "[install] Installing SDDM greeter..."
    # The shared helper also registers the theme in /etc/sddm.conf.d, which
    # the old installer never did. It merges that drop-in instead of
    # overwriting it, so per-machine keys survive a reinstall.
    local args=()
    [[ $RELOAD_SDDM -eq 1 ]] && args+=(--reload-sddm)
    env END4PC_SOURCE_DIR="$SOURCE_DIR" \
        END4PC_TARGET_HOME="$TARGET_HOME" \
        END4PC_TARGET_USER="$TARGET_USER" \
        END4PC_ELEVATE="$ELEVATE" \
        "$SOURCE_DIR/scripts/sddm/deploy-theme.sh" "${args[@]}" \
        || echo "[install] WARN: SDDM theme deployment failed" >&2
}

# ---------------------------------------------------------------------------
# SDDM account watcher
# ---------------------------------------------------------------------------
install_sddm_user_watch() {
    require_sudo "the SDDM account watcher" || return 0
    echo "[install] Installing SDDM account watcher..."
    $ELEVATE install -Dm755 "$SOURCE_DIR/scripts/sddm/refresh-sddm-users.sh" \
        /usr/local/bin/end4pc-sddm-users-refresh || return 1
    $ELEVATE install -Dm644 "$SOURCE_DIR/systemd/system/end4pc-sddm-users.service" \
        /etc/systemd/system/end4pc-sddm-users.service || return 1
    $ELEVATE install -Dm644 "$SOURCE_DIR/systemd/system/end4pc-sddm-users.path" \
        /etc/systemd/system/end4pc-sddm-users.path || return 1
    $ELEVATE systemctl daemon-reload 2>/dev/null || true
    $ELEVATE systemctl enable --now end4pc-sddm-users.path 2>/dev/null \
        || echo "[install] WARN: could not enable end4pc-sddm-users.path" >&2
}

# ---------------------------------------------------------------------------
# Avatar apply helper
# ---------------------------------------------------------------------------
install_avatar_apply() {
    require_sudo "the avatar apply helper" || return 0
    echo "[install] Installing avatar apply helper..."
    $ELEVATE install -Dm755 "$SOURCE_DIR/scripts/profile/apply-avatar.sh" \
        /usr/local/bin/end4pc-apply-avatar || return 1

    local sudoers_file="/etc/sudoers.d/end4pc-apply-avatar-$TARGET_USER"
    if [[ ! -f "$sudoers_file" ]]; then
        if require_sudo "the avatar apply sudoers rule"; then
            $ELEVATE tee "$sudoers_file" > /dev/null << EOF
$TARGET_USER ALL=(ALL) NOPASSWD: /usr/local/bin/end4pc-apply-avatar
EOF
            $ELEVATE chmod 440 "$sudoers_file"
        fi
    fi
}

# ---------------------------------------------------------------------------
# Credential helpers (GUI password / TPM PIN changes)
# ---------------------------------------------------------------------------
install_credential_helpers() {
    if ! require_sudo "the credential helpers"; then
        echo "[install] ERROR: credential helpers NOT installed — Settings password/PIN changes will not work." >&2
        echo "[install]        Remedy: re-run with passwordless/root sudo: sudo ./install.sh" >&2
        if [[ -n "${TARGET_USER:-}" ]]; then
            echo "[install]        (add --target-user=$TARGET_USER if installing for that user)" >&2
        fi
        return 0
    fi
    echo "[install] Installing credential helpers..."

    # Preflight: helpers shell out to tpm2_* / chpasswd via sudo. Missing
    # tpm2-tools is warned loudly but does not abort: the package step may
    # legitimately be skipped (root/AUR/offline runs).
    local _tool
    for _tool in tpm2_createprimary tpm2_create tpm2_load tpm2_unseal chpasswd sudo; do
        if ! command -v "$_tool" >/dev/null 2>&1; then
            echo "[install] WARN: required credential tool '$_tool' not found in PATH — Settings PIN/password changes may fail." >&2
            if [[ "$_tool" == tpm2_* ]]; then
                echo "[install]       Install tpm2-tools (install-system.sh / pacman -S tpm2-tools), then re-run: sudo ./install.sh" >&2
            fi
        fi
    done

    # pam_exec runs the PIN verifier as the authenticating user, while the TPM
    # device nodes are group tss (0660). Without membership every tpm2_* call
    # in the verifier fails and even a correct PIN is rejected at unlock.
    # Grant membership whenever the group exists — do not gate on the TPM
    # device nodes being present at install time (they may enumerate later).
    if getent group tss >/dev/null 2>&1; then
        if ! id -nG "$TARGET_USER" 2>/dev/null | grep -qw tss; then
            if $ELEVATE usermod -aG tss "$TARGET_USER"; then
                echo "[install] Added $TARGET_USER to group tss — log out/in (or reboot) for TPM PIN unlock to take effect."
            else
                echo "[install] WARN: could not add $TARGET_USER to tss; PIN unlock needs TPM device access" >&2
            fi
        fi
    else
        echo "[install] WARN: group 'tss' not found — TPM PIN unlock needs tss membership once tpm2-tools is installed" >&2
    fi

    local pin_helper="/usr/local/bin/end4pc-set-pin"
    local pass_helper="/usr/local/bin/end4pc-set-password"
    $ELEVATE install -Dm755 "$SOURCE_DIR/scripts/tpm-pin/set-pin-helper.sh" "$pin_helper" || return 1
    $ELEVATE install -Dm755 "$SOURCE_DIR/scripts/tpm-pin/set-password-helper.sh" "$pass_helper" || return 1
    $ELEVATE install -Dm755 "$SOURCE_DIR/scripts/tpm-pin/verify.sh" /usr/local/bin/end4pc-tpm-pin || return 1

    # Legacy seal migration: older installs left /etc/tpm2-pin/<user> root-owned
    # 0600, so pam_exec (running as the user) cannot read it. Hand it back.
    # The parent itself must also be traversable by the as-user verifier:
    # execute-only 0711 (no listing; per-user dirs stay 0700, seals 0600).
    if [[ -d /etc/tpm2-pin ]]; then
        $ELEVATE chmod 711 /etc/tpm2-pin 2>/dev/null || \
            echo "[install] WARN: could not chmod 711 /etc/tpm2-pin; the TPM PIN verifier needs to traverse it" >&2
    fi
    # Flat legacy fallback (verify.sh uses /etc/tpm2-pin/seal.* when no
    # per-user seal exists): hand the flat seal to the target user in place —
    # do not move or delete it; a per-user seal still takes precedence later.
    if [[ -f /etc/tpm2-pin/seal.pub && -f /etc/tpm2-pin/seal.priv ]]; then
        $ELEVATE chown "$TARGET_USER:" /etc/tpm2-pin/seal.pub /etc/tpm2-pin/seal.priv 2>/dev/null || \
            echo "[install] WARN: could not chown flat legacy TPM PIN seal in /etc/tpm2-pin to $TARGET_USER" >&2
        $ELEVATE chmod 0600 /etc/tpm2-pin/seal.pub /etc/tpm2-pin/seal.priv 2>/dev/null || \
            echo "[install] WARN: could not chmod 0600 flat legacy TPM PIN seal in /etc/tpm2-pin" >&2
    fi
    local seal_dir="/etc/tpm2-pin/$TARGET_USER"
    if [[ -e "$seal_dir" ]]; then
        $ELEVATE chown -R "$TARGET_USER:" "$seal_dir" 2>/dev/null || \
            echo "[install] WARN: could not chown legacy TPM PIN seal $seal_dir to $TARGET_USER" >&2
        $ELEVATE chmod 0700 "$seal_dir" 2>/dev/null || \
            echo "[install] WARN: could not chmod 0700 legacy TPM PIN seal dir $seal_dir" >&2
        $ELEVATE chmod 0600 "$seal_dir"/* 2>/dev/null || true
    fi

    local sudoers_file="/etc/sudoers.d/end4pc-credentials-$TARGET_USER"
    if require_sudo "the credential helper sudoers rule"; then
        # Validate a candidate before touching the live file, and back up any
        # existing rule: a broken sudoers drop-in can lock out sudo entirely.
        local candidate
        candidate=$(mktemp)
        cat > "$candidate" << EOF
$TARGET_USER ALL=(root) NOPASSWD: $pin_helper
$TARGET_USER ALL=(root) NOPASSWD: $pass_helper
EOF
        if ! $ELEVATE visudo -cf "$candidate"; then
            echo "[install] ERROR: visudo rejected the credential sudoers candidate — leaving $sudoers_file untouched." >&2
            rm -f "$candidate"
            return 1
        fi
        if [[ -f "$sudoers_file" ]]; then
            $ELEVATE cp -p "$sudoers_file" "$sudoers_file.bak.$(date +%Y%m%d%H%M%S)" || \
                echo "[install] WARN: could not back up existing $sudoers_file" >&2
        fi
        $ELEVATE install -m440 "$candidate" "$sudoers_file"
        rm -f "$candidate"
    fi
}

# ---------------------------------------------------------------------------
# Wallpaper sync script
# ---------------------------------------------------------------------------
install_wallpaper_sync() {
    echo "[install] Deploying wallpaper sync script..."
    local sync_dest="/usr/local/lib/end4pc/sddm-wallpaper-sync.sh"
    if ! require_sudo "installing the SDDM wallpaper sync hook"; then
        return 1
    fi
    $ELEVATE install -d -m 755 -o root -g root "$(dirname "$sync_dest")" || return 1

    # Build the current managed hook atomically: it is executed by the
    # wallpaper switch, so it must never be observed half-written.
    local tmp
    tmp=$(mktemp /tmp/end4pc-sddm-sync.XXXXXX)
    cat > "$tmp" << 'SYNC_EOF'
#!/usr/bin/env bash
# Managed by end4-pC install.sh (sddm-wallpaper-sync v2).
set -euo pipefail

# The installer injects the resolved target home below. Deriving it at
# runtime from sudo/XDG used to fall back to a developer-specific path.
USER_HOME="__END4PC_TARGET_HOME__"
CONFIG_FILE="$USER_HOME/.config/illogical-impulse/config.json"
LAST_STATIC_MARKER="$USER_HOME/.config/ii-sddm-theme/last_static_wallpaper"
SDDM_THEME="/usr/share/sddm/themes/ii-sddm-theme"
SDDM_BACKGROUNDS="$SDDM_THEME/Backgrounds"
SDDM_CONF="$SDDM_THEME/Themes/ii-sddm.conf"
IMAGE_EXTS=("png" "jpg" "jpeg" "webp" "gif" "bmp")
VIDEO_EXTS=("mp4" "mkv" "mov" "webm" "m4v" "avi" "wmv" "flv" "ogv" "3gp" "gif" "qt")

log_info()  { echo "[sddm-wallpaper-sync] INFO: $*" >&2; }
log_warn()  { echo "[sddm-wallpaper-sync] WARN: $*" >&2; }
log_error() { echo "[sddm-wallpaper-sync] ERROR: $*" >&2; }

is_image() {
    local ext="${1##*.}"; ext=$(echo "$ext" | tr '[:upper:]' '[:lower:]')
    for e in "${IMAGE_EXTS[@]}"; do [[ "$ext" == "$e" ]] && return 0; done; return 1
}
is_video() {
    local ext="${1##*.}"; ext=$(echo "$ext" | tr '[:upper:]' '[:lower:]')
    for e in "${VIDEO_EXTS[@]}"; do [[ "$ext" == "$e" ]] && return 0; done; return 1
}
get_wallpaper_path() { jq -r '.background.wallpaperPath // empty' "$CONFIG_FILE" 2>/dev/null; }

main() {
    [ ! -f "$CONFIG_FILE" ] && { log_error "Config not found: $CONFIG_FILE"; exit 1; }
    wallpaper_path=$(get_wallpaper_path) || true
    [ -z "$wallpaper_path" ] || [ "$wallpaper_path" == "null" ] && { log_warn "No wallpaper path in $CONFIG_FILE"; exit 1; }
    wallpaper_path="${wallpaper_path/#\~/$USER_HOME}"
    [[ "$wallpaper_path" != /* ]] && { log_error "Wallpaper path not absolute: $wallpaper_path"; exit 1; }
    log_info "Wallpaper: $wallpaper_path"

    original_was_video=0
    background_source="$wallpaper_path"
    placeholder_tmp=""
    placeholder_conf=""
    tmp_dir=""
    if is_video "$wallpaper_path"; then
        original_was_video=1
        tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/end4pc-sddm.XXXXXX")" || tmp_dir=""
        log_info "Video wallpaper; preparing a lightweight playable copy for SDDM"
        if [ -n "$tmp_dir" ] && command -v ffmpeg >/dev/null 2>&1 \
            && ffmpeg -y -i "$wallpaper_path" \
                -vf 'scale=1280:720:force_original_aspect_ratio=increase:flags=lanczos,crop=1280:720,fps=30' \
                -c:v libx264 -preset veryfast -crf 28 -pix_fmt yuv420p -an \
                -movflags +faststart "$tmp_dir/background.mp4" >/dev/null 2>&1 \
            && [ -s "$tmp_dir/background.mp4" ]; then
            background_source="$tmp_dir/background.mp4"
            log_info "Using 720p30 H.264 proxy for SDDM"
        else
            log_warn "ffmpeg video proxy failed; falling back to the original clip"
        fi
        if [ -n "$tmp_dir" ] && command -v ffmpeg >/dev/null 2>&1 \
            && ffmpeg -y -i "$wallpaper_path" -ss 00:00:01 \
                -vf 'scale=1280:720:force_original_aspect_ratio=increase:flags=lanczos,crop=1280:720' \
                -frames:v 1 "$tmp_dir/placeholder.png" >/dev/null 2>&1; then
            placeholder_tmp="$tmp_dir/placeholder.png"
            placeholder_conf="Backgrounds/placeholder.png"
        fi
    fi

    { is_image "$background_source" || is_video "$background_source"; } || {
        log_error "Unsupported wallpaper type: $background_source"
        [ -n "$tmp_dir" ] && rm -rf "$tmp_dir"
        exit 1
    }
    if [ ! -f "$background_source" ]; then
        log_error "Wallpaper file not found: $background_source"
        [ -n "$tmp_dir" ] && rm -rf "$tmp_dir"
        exit 1
    fi

    local ext="${background_source##*.}"; ext=$(echo "$ext" | tr '[:upper:]' '[:lower:]')
    local dest_path="$SDDM_BACKGROUNDS/background.${ext}"
    local conf_background="Backgrounds/background.${ext}"
    local placeholder_dest="$SDDM_BACKGROUNDS/placeholder.png"

    if [ "$(id -u)" = "0" ]; then
        mkdir -p -m 755 "$SDDM_BACKGROUNDS"
        if [[ "$background_source" != "$dest_path" ]]; then
            cp --preserve=mode,timestamps "$background_source" "$dest_path"
        fi
        chmod 644 "$dest_path"
        if [ -n "$placeholder_tmp" ]; then
            cp --preserve=mode,timestamps "$placeholder_tmp" "$placeholder_dest"
            chmod 644 "$placeholder_dest"
        fi
        sed -i \
            -e "s|^BackgroundPlaceholder=\"[^\"]*\"|BackgroundPlaceholder=\"$placeholder_conf\"|" \
            -e "s|^Background=\"Backgrounds/background\.[^\"]*\"|Background=\"$conf_background\"|" \
            -e "s|^Background=\"Backgrounds/[^\"]*\"|Background=\"$conf_background\"|" \
            "$SDDM_CONF"
    else
        sudo mkdir -p -m 755 "$SDDM_BACKGROUNDS"
        if [[ "$background_source" != "$dest_path" ]]; then
            sudo cp --preserve=mode,timestamps "$background_source" "$dest_path"
        fi
        sudo chmod 644 "$dest_path"
        if [ -n "$placeholder_tmp" ]; then
            sudo cp --preserve=mode,timestamps "$placeholder_tmp" "$placeholder_dest"
            sudo chmod 644 "$placeholder_dest"
        fi
        sudo sed -i \
            -e "s|^BackgroundPlaceholder=\"[^\"]*\"|BackgroundPlaceholder=\"$placeholder_conf\"|" \
            -e "s|^Background=\"Backgrounds/background\.[^\"]*\"|Background=\"$conf_background\"|" \
            -e "s|^Background=\"Backgrounds/[^\"]*\"|Background=\"$conf_background\"|" \
            "$SDDM_CONF"
    fi
    if [ "$original_was_video" -eq 0 ]; then
        echo "$background_source" > "$LAST_STATIC_MARKER"
    fi
    [ -n "$tmp_dir" ] && rm -rf "$tmp_dir"
    log_info "Synced: $background_source → $conf_background"
}

main "$@"
SYNC_EOF
    # Inline the resolved target home; escaping keeps unusual paths safe.
    escaped_home=${TARGET_HOME//\\/\\\\}
    escaped_home=${escaped_home//&/\\&}
    escaped_home=${escaped_home//|/\\|}
    sed -i "s|__END4PC_TARGET_HOME__|$escaped_home|" "$tmp"
    chmod 755 "$tmp"
    if [[ -f "$sync_dest" ]] && cmp -s "$tmp" "$sync_dest"; then
        rm -f "$tmp"
        echo "[install] Wallpaper sync hook already current: $sync_dest"
    elif [[ -f "$sync_dest" ]] \
        && ! grep -qE 'Managed by end4-pC install\.sh|SDDM_THEME="/usr/share/sddm/themes/ii-sddm-theme"|sddm-theme-apply\.sh' "$sync_dest"; then
        # A custom hook is user-owned state; never overwrite it.
        rm -f "$tmp"
        echo "[install] Keeping custom wallpaper sync hook: $sync_dest"
    else
        if [[ -f "$sync_dest" ]]; then
            local hook_backup="$sync_dest.bak-$(date +%Y%m%d%H%M%S)"
            $ELEVATE cp -p "$sync_dest" "$hook_backup" || true
            echo "[install] Upgrading managed wallpaper sync hook: $sync_dest (backup: $hook_backup)"
        else
            echo "[install] Installing wallpaper sync hook: $sync_dest"
        fi
        $ELEVATE install -m 755 -o root -g root "$tmp" "$sync_dest" || { rm -f "$tmp"; return 1; }
        rm -f "$tmp"
    fi

    # Sudoers rule — target user needs passwordless sudo for the root-owned helper.
    local sudoers_file="/etc/sudoers.d/sddm-wallpaper-sync-$TARGET_USER"
    local sudoers_tmp
    sudoers_tmp=$(mktemp)
    printf '%s ALL=(root) NOPASSWD: %s\n' "$TARGET_USER" "$sync_dest" > "$sudoers_tmp"
    if visudo -cf "$sudoers_tmp" >/dev/null 2>&1; then
        if [[ ! -f "$sudoers_file" ]] || ! cmp -s "$sudoers_tmp" "$sudoers_file" 2>/dev/null; then
            if require_sudo "the SDDM wallpaper sync sudoers rule"; then
                $ELEVATE install -m 440 -o root -g root "$sudoers_tmp" "$sudoers_file"
                echo "[install] Updated $sudoers_file"
            fi
        fi
    else
        echo "[install] WARN: visudo rejected the SDDM wallpaper sync sudoers rule" >&2
    fi
    rm -f "$sudoers_tmp"

    # Hook into switchwall.sh: refresh the greeter wallpaper once switch() has
    # written the new wallpaperPath into the shell config.
    local switchwall="$TARGET_HOME/.config/quickshell/end4-pC/scripts/colors/switchwall.sh"
    if [[ -f "$switchwall" ]]; then
        if ! grep -q 'sddm-wallpaper-sync.sh' "$switchwall"; then
            local switch_line
            switch_line=$(grep -n '^    switch "\$imgpath"' "$switchwall" | tail -1 | cut -d: -f1)
            if [[ -n "$switch_line" ]]; then
                local tmp
                local orig_mode
                orig_mode=$(stat -c '%a' "$switchwall")
                tmp=$(mktemp)
                head -n "$switch_line" "$switchwall" > "$tmp"
                # sudo -n: the NOPASSWD sudoers rule covers this script, and its
                # root branch then avoids any password prompt from the desktop.
                printf '\n# SDDM wallpaper sync (installed by end4-pC install.sh)\nsudo -n %s &\n' "$sync_dest" >> "$tmp"
                tail -n +"$((switch_line + 1))" "$switchwall" >> "$tmp"
                mv "$tmp" "$switchwall"
                # mktemp creates the file with mode 600: the script has to stay
                # executable and readable for the desktop user.
                chmod "$orig_mode" "$switchwall"
                chown "$TARGET_USER" "$switchwall" 2>/dev/null || true
            else
                echo "[install] WARN: switch() invocation not found in $switchwall; wallpaper sync hook not installed" >&2
            fi
        fi
    fi
}

# ---------------------------------------------------------------------------
# Fonts
# ---------------------------------------------------------------------------
install_fonts() {
    echo "[install] Installing fonts..."
    local font_dir="$TARGET_HOME/.local/share/fonts"
    mkdir -p "$font_dir"
    if [[ -d "$SOURCE_DIR/assets/fonts" ]]; then
        find "$SOURCE_DIR/assets/fonts" -name '*.ttf' -exec cp {} "$font_dir/" \;
        if [[ $(id -u) -eq 0 && -n "${TARGET_USER:-}" ]]; then
            chown "$TARGET_USER:" "$font_dir"/*.ttf 2>/dev/null || true
        fi
    fi
    fc-cache -f "$font_dir" 2>/dev/null || true
}

# ---------------------------------------------------------------------------
# Verify (smoke test)
# ---------------------------------------------------------------------------
verify() {
    echo ""
    echo "[install] Running smoke checks..."
    local ok=0
    local fail=0

    check() {
        local label="$1"; shift
        if "$@"; then
            echo "  ✓ $label"
            ((ok++))
        else
            echo "  ✗ $label"
            ((fail++))
        fi
    }

    check "~/.config/quickshell/end4-pC/shell.qml exists" \
        test -f "$TARGET_HOME/.config/quickshell/end4-pC/shell.qml"
    check "generated main keybinds.lua exists" \
        test -f "$TARGET_HOME/.config/hypr/hyprland/keybinds.lua"
    check "generated custom keybinds.lua exists" \
        test -f "$TARGET_HOME/.config/hypr/custom/keybinds.lua"
    check "generated command bridge JSON exists" \
        test -f "$TARGET_HOME/.config/quickshell/end4-pC/state/generated-commands.json"
    check "command bridge JSON is non-empty" \
        python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if isinstance(d,dict) and len(d)>0 else 1)' \
        "$TARGET_HOME/.config/quickshell/end4-pC/state/generated-commands.json"
    check "~/.config/fish/config.fish exists" \
        test -f "$TARGET_HOME/.config/fish/config.fish"
    check "fzf history theme conf.d exists" \
        test -f "$TARGET_HOME/.config/fish/conf.d/fzf-history.fish"
    check "fzf history uses short traditional time" \
        grep -q '%d %b %H:%M' "$TARGET_HOME/.config/fish/conf.d/fzf-history.fish"
    if [[ -f "$TARGET_HOME/.local/state/quickshell/user/generated/colors.json" ]]; then
        check "fzf Material You options generated" \
            test -f "$TARGET_HOME/.local/state/quickshell/user/generated/fzf-theme.opts"
    fi
    check "~/.config/kitty/kitty.conf exists" \
        test -f "$TARGET_HOME/.config/kitty/kitty.conf"
    check "~/.config/oh-my-posh/themes/atomic.omp.json exists" \
        test -f "$TARGET_HOME/.config/oh-my-posh/themes/atomic.omp.json"
    check "~/.config/illogical-impulse/config.json exists" \
        test -f "$TARGET_HOME/.config/illogical-impulse/config.json"
    check "~/.config/illogical-impulse/user-overrides.json exists" \
        test -f "$TARGET_HOME/.config/illogical-impulse/user-overrides.json"
    check "WirePlumber Bluetooth software-volume fragment exists" \
        test -f "$TARGET_HOME/.config/wireplumber/wireplumber.conf.d/80-end4pc-bt-software-volume.conf"
    check "~/.local/state/quickshell/.venv exists" \
        test -d "$TARGET_HOME/.local/state/quickshell/.venv"
    check "/usr/local/lib/end4pc/sddm-wallpaper-sync.sh exists" \
        test -f /usr/local/lib/end4pc/sddm-wallpaper-sync.sh
    check "SDDM wallpaper sync helper is root-owned" \
        test "$(stat -c '%u:%g' /usr/local/lib/end4pc/sddm-wallpaper-sync.sh 2>/dev/null)" = "0:0"
    if [[ $DISABLE_WINDOW_BUTTONS -eq 1 ]]; then
        check "window buttons disabled (GTK 3)" \
            grep -q '^gtk-decoration-layout=:' "$TARGET_HOME/.config/gtk-3.0/settings.ini"
        check "window buttons disabled (GTK 4)" \
            grep -q '^gtk-decoration-layout=:' "$TARGET_HOME/.config/gtk-4.0/settings.ini"
        check "window buttons disabled (Qt env)" \
            grep -q 'QT_WAYLAND_DISABLE_WINDOWDECORATION' "$TARGET_HOME/.config/hypr/hyprland/env.lua"
    fi

    # Credential helpers: Settings password/PIN changes shell out via sudo to
    # /usr/local/bin/end4pc-set-password and /usr/local/bin/end4pc-set-pin.
    # Secrets arrive on stdin (sudoers is NOPASSWD only, no SETENV); without
    # tpm2_unseal/chpasswd they cannot run.
    check "credential helper end4pc-set-pin is executable" \
        test -x /usr/local/bin/end4pc-set-pin
    check "credential helper end4pc-set-password is executable" \
        test -x /usr/local/bin/end4pc-set-password
    check "TPM PIN verifier end4pc-tpm-pin is executable" \
        test -x /usr/local/bin/end4pc-tpm-pin
    check "credential sudoers allows NOPASSWD for $TARGET_USER (end4pc-set-pin)" \
        grep -Eq "^${TARGET_USER}[[:space:]]+ALL=\(root\) NOPASSWD: /usr/local/bin/end4pc-set-pin" \
        "/etc/sudoers.d/end4pc-credentials-$TARGET_USER"
    check "credential sudoers allows NOPASSWD for $TARGET_USER (end4pc-set-password)" \
        grep -Eq "^${TARGET_USER}[[:space:]]+ALL=\(root\) NOPASSWD: /usr/local/bin/end4pc-set-password" \
        "/etc/sudoers.d/end4pc-credentials-$TARGET_USER"
    check "tpm2_unseal available (tpm2-tools)" \
        test -n "$(command -v tpm2_unseal 2>/dev/null)"
    check "chpasswd available" \
        test -n "$(command -v chpasswd 2>/dev/null)"
    if getent group tss >/dev/null 2>&1; then
        check "$TARGET_USER is in group tss (TPM device access)" \
            sh -c "id -nG $TARGET_USER 2>/dev/null | grep -qw tss"
    fi

    echo ""
    echo "[install] Smoke check: $ok passed, $fail failed"
    return $fail
}

# ---------------------------------------------------------------------------
# Config compile check
# ---------------------------------------------------------------------------
# A QML file that does not compile takes down every type that imports it,
# and with it the whole shell.
#
# The config that is about to be deployed is compared with the one that is
# currently deployed: a new problem aborts the deploy, a problem that is
# already deployed does not, so known work in progress does not block an
# install.
# Options and their defaults are parsed and validated at the top of the script
# (see "Command line"), before any deployment step runs.

check_config_compiles() {
    local src="$1" dest="$2"

    if [[ $SKIP_CHECKS -eq 1 ]]; then
        echo "[install] Skipping the config compile check (--skip-checks)"
        return 0
    fi
    if [[ ! -x "$SOURCE_DIR/tests/qml-compile-check.sh" ]]; then
        return 0
    fi

    local errors modules_dir
    modules_dir=$(mktemp -d)
    "$SOURCE_DIR/tests/gen-qs-modules.sh" "$modules_dir" > /dev/null
    # Show [qml-check] stage lines on the terminal while capturing only the
    # diagnostics for comparison. The generated module stubs are reused by the
    # second pass below instead of being rebuilt from scratch.
    errors=$(cd "$SOURCE_DIR" && ./tests/qml-compile-check.sh \
        --modules-dir "$modules_dir" "$src" 2>&1 \
        | gawk '/^\[qml-check\]/ { print > "/dev/stderr"; next } !/^PASS:/')
    if [[ -z "$errors" ]]; then
        echo "[install] Config compile check: ok"
        rm -rf "$modules_dir"
        return 0
    fi

    # For every file that fails, the deployed copy is checked as well. A
    # problem that is already deployed is not new, so it does not block the
    # install; only a problem that the shell would not survive does.
    #
    # All deployed copies are checked in ONE batched call: starting the whole
    # qml-compile-check.sh (module generation included) once per file made
    # this stage take minutes whenever the deployed copy was out of date.
    local introduced="" file message rel deployed_messages
    local -a deployed_targets=()
    # One pass over the source errors, one pass over the deployed errors:
    # re-grepping the whole error list once per file made this loop quadratic.
    declare -A source_by_file=() deployed_by_file=()
    while IFS= read -r error; do
        [[ -z "$error" ]] && continue
        file="${error%%:*}"
        source_by_file["$file"]+="${error#*: }"$'\n'
        rel="${file#"$src"/}"
        [[ -f "$dest/$rel" ]] && deployed_targets+=("$dest/$rel")
    done <<< "$errors"
    if ((${#deployed_targets[@]})); then
        mapfile -t deployed_targets < <(printf '%s\n' "${deployed_targets[@]}" | sort -u)
        local deployed_errors
        deployed_errors=$(cd "$SOURCE_DIR" && ./tests/qml-compile-check.sh \
            --modules-dir "$modules_dir" --quick "${deployed_targets[@]}" 2>&1 \
            | gawk '/^\[qml-check\]/ { print > "/dev/stderr"; next } !/^PASS:/')
        while IFS= read -r error; do
            [[ -z "$error" ]] && continue
            file="${error%%:*}"
            deployed_by_file["$file"]+="${error#*: }"$'\n'
        done <<< "$deployed_errors"
    fi

    for file in "${!source_by_file[@]}"; do
        rel="${file#"$src"/}"
        deployed_messages="${deployed_by_file["$dest/$rel"]:-}"
        while IFS= read -r message; do
            [[ -z "$message" ]] && continue
            if ! printf '%s\n' "$deployed_messages" | grep -qxF -- "$message"; then
                introduced+="$rel: $message"$'\n'
            fi
        done <<< "${source_by_file["$file"]}"
    done

    if [[ -z "$introduced" ]]; then
        echo "[install] Config compile check: only problems that are already deployed"
        printf '%s\n' "$errors" | sed 's/^/  /'
        rm -rf "$modules_dir"
        return 0
    fi

    echo "[install] ERROR: the config does not compile:" >&2
    printf '%s' "$introduced" | sed 's/^/  /' >&2
    echo "[install] The shell would not start with this. Fix the errors, or" >&2
    echo "[install] deploy with --skip-checks if they are known." >&2
    rm -rf "$modules_dir"
    return 1
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
# Numbered, one-line stages keep the installer visibly moving even while a
# package install or pip upgrade is quiet for a while.
STEP_NO=0
STEP_START=$SECONDS
SCRIPT_START=$SECONDS
step() {
    STEP_NO=$((STEP_NO + 1))
    local now=$SECONDS
    printf '[install] (%d) %s  [+%ss / total %ss]\n' \
        "$STEP_NO" "$*" "$((now - STEP_START))" "$((now - SCRIPT_START))"
    STEP_START=$now
}

main() {
    resolve_target_home
    banner

    # Show the effective options before the first write, so a typo in an
    # environment variable is visible even when it happens to be valid.
    echo "[install] Options: offline=$OFFLINE skip-checks=$SKIP_CHECKS"
    echo "[install]          window-buttons-kept=$((1 - DISABLE_WINDOW_BUTTONS)) app-theming=$APP_THEMING"
    echo "[install]          waydroid=$WITH_WAYDROID vnc=$WITH_VNC phone-unlock=$WITH_PHONE_UNLOCK"
    echo "[install]          reload-shell=$RELOAD_SHELL reload-sddm=$RELOAD_SDDM"
    if [[ $WITH_VNC -eq 1 ]]; then
        echo "[install]          vnc-mode=$VNC_MODE vnc-audio=$VNC_AUDIO vnc-autologin=$VNC_AUTOLOGIN"
    fi

    # Before anything is changed: a config that does not compile takes the
    # shell down, so it is checked first.
    step "Checking QML config"
    check_config_compiles "$SOURCE_DIR" "$TARGET_HOME/.config/quickshell/end4-pC" || exit 1

    step "Installing system packages"
    install_packages
    step "Installing session restore package"
    install_session_restore_pkg
    step "Deploying Quickshell config"
    install_qs_config
    step "Installing lock guard"
    install_lock_guard
    step "Installing touchpad tap ripple observer"
    install_touchpad_tap_ripple
    step "Deploying Hyprland config"
    install_hyprland_config
    step "Deploying WirePlumber config"
    install_wireplumber_config
    if [[ $AUDIO_RESTART -eq 1 ]]; then
        step "Restarting WirePlumber"
        restart_wireplumber
    fi
    step "Installing keybind defaults"
    install_keybind_defaults
    step "Patching Hyprland environment"
    patch_hyprland_env
    step "Making normal windows undecorated"
    patch_hyprland_undecorated_windows
    step "Patching Hyprland Lua"
    patch_hyprland_lua
    python3 "$SCRIPT_DIR/scripts/hyprland/patch-pip-size.py" "$TARGET_HOME/.config/hypr/hyprland/rules.lua"
    step "Patching Hyprland autostart"
    patch_hyprland_autostart
    step "Patching clipboard watchers"
    patch_clipboard_watchers
    step "Configuring session restore"
    install_session_restore_config
    step "Configuring session environment"
    install_session_env_config
    step "Configuring window decorations"
    configure_window_decorations
    step "Installing fish config"
    install_fish_config
    step "Installing control TUI commands"
    install_control_tui
    step "Installing Kitty config"
    install_kitty_config
    step "Installing oh-my-posh config"
    install_omp_config
    step "Bootstrapping Neovim"
    install_nvim_bootstrap
    step "Installing image preview configs"
    install_image_preview_configs
    step "Installing Peek configs"
    install_peek_configs
    step "Installing Python packages"
    install_python_venv
    step "Seeding illogical-impulse config"
    install_ii_config
    step "Applying app theming"
    apply_app_theming
    step "Applying Qt style environment"
    apply_qt_style_env
    step "Installing matugen hooks"
    install_matugen_app_hooks
    step "Installing SDDM theme"
    install_sddm_theme
    step "Installing SDDM user watch"
    install_sddm_user_watch
    step "Installing avatar helper"
    install_avatar_apply
    step "Installing credential helpers"
    install_credential_helpers
    step "Installing wallpaper sync"
    install_wallpaper_sync
    step "Installing fonts"
    install_fonts

    # Optional Waydroid setup — only with an explicit --with-waydroid flag.
    # Standalone script; never runs on a plain install. A failure is loud but
    # does not abort the desktop install (it is an add-on, not a dependency).
    if [[ ${WITH_WAYDROID:-0} -eq 1 ]]; then
        step "Optional: Waydroid setup"
        echo "[install] Optional component: Waydroid (--with-waydroid)"
        if ! "$SOURCE_DIR/optional/waydroid/install-waydroid.sh"; then
            echo "[install] WARN: Waydroid setup failed — see [waydroid] messages above." >&2
            echo "[install]       Rerun: ./optional/waydroid/install-waydroid.sh" >&2
        fi
    fi

    # Optional VNC/remote-desktop setup — only with --with-vnc.
    # This is an add-on and does not block the desktop install on failure.
    if [[ ${WITH_VNC:-0} -eq 1 ]]; then
        step "Optional: VNC setup"
        echo "[install] Optional component: VNC remote desktop (--with-vnc)"
        if ! env VNC_MODE="$VNC_MODE" VNC_AUDIO="$VNC_AUDIO" VNC_AUTOLOGIN="$VNC_AUTOLOGIN" \
            "$SOURCE_DIR/optional/vnc/install-vnc.sh"; then
            echo "[install] WARN: VNC setup failed — see [vnc] messages above." >&2
            echo "[install]       Rerun: ./optional/vnc/install-vnc.sh" >&2
        fi
    fi

    if [[ $WITH_PHONE_UNLOCK -eq 1 ]]; then
        step "Optional: phone unlock"
        if ! require_sudo "phone unlock" || ! $ELEVATE \
            "$SOURCE_DIR/optional/phone-unlock/install-phone-unlock.sh" --install --target-user "$TARGET_USER"; then
            echo "[install] WARN: phone unlock setup failed; see optional/phone-unlock/README.md" >&2
        fi
    fi

    # Opt-in system change: PIN auth for polkit prompts. Never automatic.
    if [[ $SETUP_POLKIT_PIN -eq 1 ]]; then
        step "Provisioning polkit PIN auth"
        env END4PC_CONFIG_ROOT="$TARGET_HOME/.config" \
            "$SOURCE_DIR/scripts/tpm-pin/setup-polkit-pin.sh" --install || \
            echo "[install] WARN: polkit PIN provisioning failed — rerun scripts/tpm-pin/setup-polkit-pin.sh --install" >&2
    fi

    # An install run as root leaves root-owned files in the target home; the
    # shell then cannot write its own config and user settings appear to
    # drop. Hand the deployed trees back before anything reloads them.
    if [[ $(id -u) -eq 0 && "$TARGET_USER" != root ]]; then
        for tree in "$TARGET_HOME/.config/quickshell/end4-pC" \
                    "$TARGET_HOME/.config/hypr" \
                    "$TARGET_HOME/.config/illogical-impulse"; do
            [[ -d "$tree" ]] && chown -R "$TARGET_USER:" "$tree" 2>/dev/null || true
        done
    fi

    # Files are in place: ask the running shell to reload through IPC. Never
    # kill it -- that would take the lock surface down. --no-reload skips this.
    if [[ $RELOAD_SHELL -eq 1 ]]; then
        # A session that came up in safe mode keeps its minimal compositor
        # config until a reload, so apply the deployed tree first.
        step "Reloading Hyprland"
        reload_hyprland || true
        step "Reloading quickshell theme"
        echo "[install] Reloading quickshell theme..."
        env END4PC_TARGET_HOME="$TARGET_HOME" \
            END4PC_TARGET_USER="$TARGET_USER" \
            "$SOURCE_DIR/scripts/hyprland/reload-shell.sh" \
            || echo "[install] WARN: shell reload failed; use Super+/ to reload manually" >&2
    fi

    echo ""
    echo "[install] ============================================================"
    echo "[install]  Installation complete!"
    echo "[install]  Installed to: ~$TARGET_USER"
    echo "[install] ============================================================"
    echo ""
    echo "Next steps:"
    echo "  1. Start Hyprland (log out and select Hyprland session in SDDM)"
    echo "  2. On first launch, run: nvim (to bootstrap lazy.nvim plugins)"
    echo "  3. Press Super+/ to see keybindings"
    echo "  4. If credential helpers were skipped (no passwordless sudo): re-run sudo ./install.sh --target-user=$TARGET_USER"
    echo "     so Settings can change your password / TPM PIN."
    echo "  5. If you were added to group tss: log out/in (or reboot) before TPM PIN unlock works."
    echo "  6. TPM PIN enrollment is interactive: Settings → TPM PIN, or run scripts/tpm-pin/enroll.sh"
    echo ""

    step "Running smoke checks"
    local smoke=0
    if verify; then
        echo "[install] All smoke checks passed."
    else
        echo "[install] Some smoke checks failed — review above."
        smoke=1
    fi
    echo "[install] Total execution time: ${SECONDS}s"
    return $smoke
}

main "$@"
