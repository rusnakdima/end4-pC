#!/usr/bin/env bash
#
# install-system.sh — installs system packages via pacman/yay.
# Normally sourced by install.sh; direct execution has its own CLI:
#   ./install-system.sh --help
#   ./install-system.sh --dry-run [--extra-pkg PKG] [--no-aur]
#
set -euo pipefail

# These stay at their defaults when this file is sourced by install.sh.
DRY_RUN=0
CLI_NO_AUR=0
APP_THEME_PACKAGES="${APP_THEME_PACKAGES:-1}"
SESSION_RESTORE="${SESSION_RESTORE:-1}"
EXTRA_PKGS=()

# Print a short stage line before each long-running package step. Scanning 30+
# packages with pacman -Qi and then installing them used to be completely
# silent, which made the installer look stuck.
PKG_STAGE_NO=0
pkg_stage() {
    PKG_STAGE_NO=$((PKG_STAGE_NO + 1))
    printf '[install-system] (stage %d) %s\n' "$PKG_STAGE_NO" "$*"
}

# ---------------------------------------------------------------------------
# Standalone CLI (this file is normally sourced by install.sh)
# ---------------------------------------------------------------------------
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    PROG=${0##*/}
    usage() {
        cat <<'EOF'
Usage: install-system.sh [OPTIONS]

Install the system packages end4-pC needs. Normally sourced by install.sh;
running it directly is supported for package inspection and maintenance.

Options:
  -h, --help           Show this help and exit.
  --dry-run            Print the packages that would be installed, change
                       nothing. Safe to run with no network and no root.
  --no-aur             Skip AUR packages (quickshell-git) entirely.
  --no-theme-packages  Skip compatible GTK/Qt theme packages.
  --extra-pkg PKG      Also install PKG; may be repeated.
  --extra-pkg=PKG      Same, single-token form.
  --                   Stop option parsing.

Exit status:
  0  all requested packages are present (or --dry-run completed)
  1  a required package could not be installed
  2  invalid command line or option value (nothing was changed)
EOF
    }
    die() { printf '%s: error: %s\n' "$PROG" "$*" >&2; exit 2; }
    need_value() { [[ $# -ge 2 ]] || die "$1 needs a value"; }

    while (($#)); do
        case "$1" in
            -h|--help) usage; exit 0 ;;
            --dry-run) DRY_RUN=1 ;;
            --no-aur) CLI_NO_AUR=1 ;;
            --no-theme-packages) APP_THEME_PACKAGES=0 ;;
            --extra-pkg=*) EXTRA_PKGS+=("${1#*=}") ;;
            --extra-pkg) need_value "$@"; EXTRA_PKGS+=("$2"); shift ;;
            --) shift; break ;;
            -*) die "unknown option: $1 (try --help)" ;;
            *) die "unexpected argument: $1 (try --help)" ;;
        esac
        shift
    done
fi

# ---------------------------------------------------------------------------
# Ensure yay is available
# ---------------------------------------------------------------------------
ensure_yay() {
    if command -v yay &>/dev/null; then
        return 0
    fi

    local _tmp="/tmp/yay-install-$$"
    mkdir -p "$_tmp"
    (
        set -e
        cd "$_tmp"
        git clone --depth 1 https://aur.archlinux.org/yay-bin.git .
        makepkg -si --noconfirm
    )
    rm -rf "$_tmp"
}

# ---------------------------------------------------------------------------
# Session restore: hypr-persist (AUR only)
# ---------------------------------------------------------------------------
# makepkg refuses root, so when install.sh runs under sudo we install the AUR
# package as the target user. A failure here is a warning, never a reason to
# abort the desktop install — the shell itself does not depend on it.
run_as_target() {
    if [[ $(id -u) -eq 0 && -n "${TARGET_USER:-}" && "${TARGET_USER}" != root ]]; then
        local home="${TARGET_HOME:-/home/$TARGET_USER}"
        sudo -u "$TARGET_USER" env HOME="$home" \
            XDG_CACHE_HOME="$home/.cache" XDG_CONFIG_HOME="$home/.config" "$@"
    else
        "$@"
    fi
}

install_session_restore_pkg() {
    [[ $SESSION_RESTORE -eq 1 ]] || {
        echo "[install-system] Session restore: skipped (SESSION_RESTORE=0)"
        return 0
    }
    if pacman -Qi hypr-persist &>/dev/null; then
        echo "[install-system] hypr-persist: ok"
        return 0
    fi
    if [[ $CLI_NO_AUR -eq 1 ]]; then
        echo "[install-system] hypr-persist: skipped (--no-aur)"
        return 0
    fi
    if [[ $DRY_RUN -eq 1 ]]; then
        echo "[install-system] DRY RUN: would install hypr-persist (AUR)"
        return 0
    fi
    if [[ ${OFFLINE:-0} -eq 1 ]]; then
        echo "[install-system] WARN: offline, skipping the hypr-persist AUR build" >&2
        return 0
    fi

    if ! run_as_target bash -c 'command -v yay' &>/dev/null; then
        echo "[install-system] Bootstrapping yay for ${TARGET_USER:-$(id -un)}..."
        local tmp
        tmp=$(run_as_target mktemp -d /tmp/end4pc-yay-XXXXXX) || {
            echo "[install-system] WARN: could not create a temp dir for yay" >&2
            return 0
        }
        if ! run_as_target bash -c \
            'cd "$1" && git clone --depth 1 https://aur.archlinux.org/yay-bin.git . && makepkg -si --noconfirm' \
            _ "$tmp"; then
            echo "[install-system] WARN: yay bootstrap failed; install hypr-persist manually" >&2
            rm -rf "$tmp"
            return 0
        fi
        rm -rf "$tmp"
    fi

    if ! run_as_target yay -S --noconfirm hypr-persist; then
        echo "[install-system] WARN: hypr-persist install failed; install it manually with: yay -S hypr-persist" >&2
        return 0
    fi
    if ! pacman -Qi hypr-persist &>/dev/null; then
        echo "[install-system] WARN: hypr-persist still missing after yay" >&2
        return 0
    fi
    echo "[install-system] hypr-persist installed."
}

# ---------------------------------------------------------------------------
# Install a package group via yay / pacman
# ---------------------------------------------------------------------------
install_packages() {
    if [[ $DRY_RUN -eq 1 ]]; then
        echo "[install-system] DRY RUN: nothing will be installed."
    fi
    # Compatible app window themes (see features/app-theming/manifest.json).
    # --no-theme-packages / APP_THEME_PACKAGES=0 removes all of them.
    local APP_THEME_PKGS=()
    local APP_THEME_AUR_PKGS=()
    if [[ "$APP_THEME_PACKAGES" -eq 1 ]]; then
        APP_THEME_PKGS=(
            adw-gtk-theme    # GTK3/GTK4 libadwaita port (adw-gtk3 / adw-gtk3-dark)
            kvantum          # Qt6 SVG style engine
            kvantum-qt5      # Qt5 style plugin for Kvantum
            qt6ct            # Qt6 platform theme config (palette/color scheme)
        )
        APP_THEME_AUR_PKGS=(
            plasma6-themes-colloid-git  # Kvantum Colloid source themes (light + dark)
        )
    fi

    # pacman packages
    local pkgs=(
        brightnessctl
        ffmpeg
        pipewire-audio
        mpvpaper
        fuzzel
        cliphist
        ydotool
        wtype
        grim
        slurp
        hyprshot
        hyprlock
        hypridle
        tpm2-tools     # TPM PIN: set-pin-helper.sh + verify.sh shell out to tpm2_createprimary/create/load/unseal
        imagemagick
        kitty
        fish
        fzf
        oh-my-posh
        neovim
        libqalculate
        papirus-icon-theme
        ${APP_THEME_PKGS[@]+"${APP_THEME_PKGS[@]}"}
        # hotspot (AP) feature — see scripts/hotspot/README.md
        wireless-regdb # regulatory.db; without it 5 GHz AP channels are NO-IR
        hostapd        # AP daemon (helper runs its own instance, not the unit)
        dnsmasq        # DHCP/DNS for ap0 (helper runs its own instance)
        iptables       # AIC_AP_FWD / AIC_AP_NAT chains
        python         # aic-hotspot status: client list (leases ∩ station dump)
        python-evdev   # touchpad-tap-ripple.py: 3/4/5-finger tap observer
        ${EXTRA_PKGS[@]+"${EXTRA_PKGS[@]}"}
    )

    # AUR packages. makepkg refuses to run as root, so they are only installed
    # when the installer runs as a regular user.
    local aur_pkgs=(
        quickshell-git
        ${APP_THEME_AUR_PKGS[@]+"${APP_THEME_AUR_PKGS[@]}"}
    )

    # An installed quickshell already provides the same binary, so the git
    # build is only needed when quickshell is missing entirely. Rebuilding it
    # from source would additionally pull in build dependencies through
    # pacman, which needs a password and would abort the whole installer.
    if command -v quickshell &>/dev/null; then
        echo "[install-system] quickshell is already installed, skipping the git build."
        local filtered_aur=()
        for pkg in "${aur_pkgs[@]}"; do
            [[ "$pkg" == "quickshell-git" ]] && continue
            filtered_aur+=("$pkg")
        done
        aur_pkgs=("${filtered_aur[@]}")
    fi

    [[ $CLI_NO_AUR -eq 1 ]] && aur_pkgs=()

    if [[ ${EUID:-$(id -u)} -eq 0 && $DRY_RUN -eq 0 ]]; then
        echo "[install-system] Running as root: skipping AUR package(s) ${aur_pkgs[*]} (makepkg refuses root)."
        if ! pacman -Q quickshell >/dev/null 2>&1; then
            echo "[install-system] ERROR: quickshell is not installed and the AUR build was skipped." >&2
            echo "[install-system] Install it as a normal user with: yay -S quickshell-git" >&2
            return 1
        fi
        aur_pkgs=()
    fi

    local all_pkgs=("${pkgs[@]}" "${aur_pkgs[@]}")

    local to_install=()
    local pkg_total=${#all_pkgs[@]}
    local pkg_i=0
    pkg_stage "Checking $pkg_total packages"
    for pkg in "${all_pkgs[@]}"; do
        pkg_i=$((pkg_i + 1))
        # pacman -Qi reads the unified local database, so it detects AUR packages
        # too, and unlike yay -Qi it emits no root warning.
        if ! pacman -Qi "$pkg" &>/dev/null; then
            to_install+=("$pkg")
            printf '[install-system]   %d/%d %s: missing\n' "$pkg_i" "$pkg_total" "$pkg"
        else
            printf '[install-system]   %d/%d %s: ok\n' "$pkg_i" "$pkg_total" "$pkg"
        fi
    done

    if ((${#to_install[@]} == 0)); then
        echo "[install-system] All packages already installed."
        return 0
    fi

    if [[ $DRY_RUN -eq 1 ]]; then
        echo "[install-system] DRY RUN: would install ${#to_install[@]} package(s): ${to_install[*]}"
        return 0
    fi

    pkg_stage "Installing ${#to_install[@]} missing package(s)"
    echo "[install-system] Installing ${#to_install[@]} package(s): ${to_install[*]}"
    if [[ ${EUID:-$(id -u)} -eq 0 ]]; then
        pacman -S --noconfirm --needed "${to_install[@]}"
    else
        yay -S --noconfirm "${to_install[@]}"
    fi

    pkg_stage "Verifying installed packages"
    local still_missing=()
    for pkg in "${to_install[@]}"; do
        pacman -Qi "$pkg" &>/dev/null || still_missing+=("$pkg")
    done
    if ((${#still_missing[@]})); then
        echo "[install-system] ERROR: still missing after install: ${still_missing[*]}" >&2
        return 1
    fi
    echo "[install-system] All requested packages are present."
}

# Direct execution: CLI flags were parsed at the top; sourcing stops here so
# install.sh keeps exactly its old behaviour.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    install_packages
    install_session_restore_pkg
fi
