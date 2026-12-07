#!/usr/bin/env bash
#
# Regressions for the final whole-branch review of the compatible theme stack.
# Covers env delivery to D-Bus/KDE Connect, installer opt-out, theme-family
# pinning, scheme-name drift and settings labels that overpromise installs.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
APP_THEMING="$REPO_ROOT/scripts/theming/app-theming.sh"
PROVISION="$REPO_ROOT/scripts/theming/theme-provision.sh"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
export HOME="$TMP_DIR/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_STATE_HOME="$HOME/.local/state"
export SHELL_CONFIG_FILE="$XDG_CONFIG_HOME/illogical-impulse/config.json"
export CAPTURE="$TMP_DIR/capture"

mkdir -p "$XDG_CONFIG_HOME/illogical-impulse" \
         "$XDG_CONFIG_HOME/gtk-3.0" \
         "$XDG_CONFIG_HOME/hypr/hyprland" \
         "$XDG_STATE_HOME/quickshell/user/generated" \
         "$XDG_DATA_HOME/themes/adw-gtk3" \
         "$XDG_DATA_HOME/themes/adw-gtk3-dark" \
         "$XDG_DATA_HOME/themes/OtherFamily" \
         "$XDG_DATA_HOME/Kvantum/Colloid" \
         "$XDG_DATA_HOME/Kvantum/MaterialAdw" \
         "$TMP_DIR/bin" "$CAPTURE" "$TMP_DIR/base"
printf '[Settings]\ngtk-theme-name=OtherFamily\n' > "$XDG_CONFIG_HOME/gtk-3.0/settings.ini"
printf '# Colloid\n' > "$XDG_DATA_HOME/Kvantum/Colloid/Colloid.kvconfig"
printf '# Colloid dark\n' > "$XDG_DATA_HOME/Kvantum/Colloid/ColloidDark.kvconfig"
printf '# MaterialAdw\n' > "$XDG_DATA_HOME/Kvantum/MaterialAdw/MaterialAdw.kvconfig"
printf '{}\n' > "$SHELL_CONFIG_FILE"
cat > "$XDG_STATE_HOME/quickshell/user/generated/material_colors.scss" <<'SCSS'
$darkmode: true;
$primary: #00ff00;
$onPrimary: #003300;
$background: #101410;
$surface: #181c18;
$onSurface: #e0e2e0;
$surfaceContainer: #202420;
$outline: #8a918a;
$error: #ff0000;
SCSS

export APP_THEMING_THEME_ROOTS="$XDG_DATA_HOME/themes"
export APP_THEMING_KVANTUM_ROOTS="$XDG_DATA_HOME/Kvantum"
# Skip materialQT.sh / the provisioner; file writes and signals still run.
export APP_THEMING_SCRIPT_DIR="$TMP_DIR/base"
export APP_THEMING_FEATURE_DIR="$REPO_ROOT/features/app-theming"

for cmd in systemctl dbus-update-activation-environment dbus-send pkill gsettings plasma-apply-colorscheme; do
    cat > "$TMP_DIR/bin/$cmd" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$CAPTURE/$(basename "$0")"
exit 0
EOF
    chmod +x "$TMP_DIR/bin/$cmd"
done
cat > "$TMP_DIR/bin/pacman" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "$TMP_DIR/bin/pacman"
export PATH="$TMP_DIR/bin:$PATH"

pass=0
fail=0
check() {
    local name="$1" condition="$2"
    if eval "$condition"; then
        printf 'PASS %s\n' "$name"
        pass=$((pass + 1))
    else
        printf 'FAIL %s\n' "$name"
        fail=$((fail + 1))
    fi
}

# --- C1/I5/I6: signal_apps pushes explicit values into systemd + D-Bus --------
QQC="$XDG_CONFIG_HOME/qtquickcontrols2.conf"
: > "$CAPTURE/systemctl"
: > "$CAPTURE/dbus-update-activation-environment"
: > "$CAPTURE/pkill"
APP_THEMING_NO_EXTERNAL=0 bash "$APP_THEMING" dark
check 'systemd receives the four Qt Quick variables with values' \
    "grep -qx -- '--user set-environment QT_QPA_PLATFORMTHEME=qt6ct QT_QUICK_CONTROLS_STYLE=Material QT_QUICK_CONTROLS_CONF=$QQC QT_QUICK_CONTROLS_MATERIAL_THEME=Dark' '$CAPTURE/systemctl'"
check 'D-Bus activation environment gets the same variables' \
    "grep -qx -- '--systemd QT_QPA_PLATFORMTHEME=qt6ct QT_QUICK_CONTROLS_STYLE=Material QT_QUICK_CONTROLS_CONF=$QQC QT_QUICK_CONTROLS_MATERIAL_THEME=Dark' '$CAPTURE/dbus-update-activation-environment'"
check 'KDE Connect processes are restarted on a mode apply' \
    "grep -qx -- '-TERM -x kdeconnect-app' '$CAPTURE/pkill' && grep -qx -- '-TERM -x kdeconnectd' '$CAPTURE/pkill'"

# --- I2: --refresh regenerates palette-derived config but never kills apps ----
sed -i 's/^\$primary:.*/\$primary: #ff00ff;/' \
    "$XDG_STATE_HOME/quickshell/user/generated/material_colors.scss"
: > "$CAPTURE/systemctl"
: > "$CAPTURE/dbus-update-activation-environment"
: > "$CAPTURE/pkill"
APP_THEMING_NO_EXTERNAL=0 bash "$APP_THEMING" dark --refresh
check 'refresh updates the palette-derived QQC2 accent' \
    "grep -qx 'Accent=#ff00ff' '$QQC'"
check 'refresh updates the qt6ct palette from the same source' \
    "grep -q 'ff00ff' '$XDG_CONFIG_HOME/qt6ct/colors/Matugen.conf'"
check 'refresh updates the KDE colour scheme from the same source' \
    "grep -qi '#ff00ff' '$XDG_DATA_HOME/color-schemes/Matugen.colors'"
check 'refresh keeps KDE app scheme pins' \
    "grep -q '^ColorScheme=Matugen$' '$XDG_CONFIG_HOME/dolphinrc' && grep -q '^ColorScheme=Matugen$' '$XDG_CONFIG_HOME/konsolerc'"
check 'refresh does not push Qt Quick environment or restart KDE Connect' \
    "! grep -q -- '--user set-environment' '$CAPTURE/systemctl' && ! grep -q -- '--systemd QT_QPA_PLATFORMTHEME=' '$CAPTURE/dbus-update-activation-environment' && test ! -s '$CAPTURE/pkill'"
check 'refresh still clears a stale QT_STYLE_OVERRIDE' \
    "grep -qx -- '--user unset-environment QT_STYLE_OVERRIDE' '$CAPTURE/systemctl' && grep -qx -- '--systemd QT_STYLE_OVERRIDE=' '$CAPTURE/dbus-update-activation-environment'"
check 'refresh still sends the KDE palette-change signal' \
    "grep -q -- '--session --type=signal /KGlobalSettings' '$CAPTURE/dbus-send'"

# --- C2: --no-theme-packages really removes packages -------------------------
out="$(APP_THEME_PACKAGES=0 bash "$REPO_ROOT/install-system.sh" --dry-run 2>&1)"
check 'opt-out removes official theme packages' \
    "! grep -Eq 'adw-gtk-theme|kvantum|qt6ct' <<< \"$out\""
check 'opt-out removes the Colloid AUR theme' \
    "! grep -qF 'plasma6-themes-colloid-git' <<< \"$out\""
out="$(APP_THEME_PACKAGES=1 bash "$REPO_ROOT/install-system.sh" --dry-run 2>&1)"
check 'default still installs the theme packages' \
    "grep -qF 'adw-gtk-theme' <<< \"$out\" && grep -qF 'plasma6-themes-colloid-git' <<< \"$out\""

# --- I1: preferredFamily pins the detected family -----------------------------
# Earlier applies rewrote settings.ini; restore a deliberate user selection.
printf '[Settings]\ngtk-theme-name=OtherFamily\n' > "$XDG_CONFIG_HOME/gtk-3.0/settings.ini"
out="$TMP_DIR/pin-adw.json"
APP_THEMING_PREFERRED_FAMILY=adw-gtk3 APP_THEMING_RESOLVED_FILE="$out" \
    bash "$PROVISION" dark --detect
check 'adw-gtk3 pin overrides a deliberately chosen GTK family' \
    "test \"\$(jq -r .gtkTheme '$out')\" = adw-gtk3-dark"
out="$TMP_DIR/pin-colloid.json"
APP_THEMING_PREFERRED_FAMILY=Colloid APP_THEMING_RESOLVED_FILE="$out" \
    bash "$PROVISION" dark --detect
check 'Colloid pin selects the Colloid Kvantum source' \
    "test \"\$(jq -r .kvantumSourceDir '$out')\" = Colloid"

# --- I3/I4: scheme drift and settings labels ---------------------------------
check 'switchwall.sh no longer writes stale MaterialYou schemes' \
    "! grep -q 'MaterialYou' '$REPO_ROOT/scripts/colors/switchwall.sh'"
check 'settings action does not promise package installation' \
    "! grep -q -- '--install --refresh' '$REPO_ROOT/modules/ii/settings/DashboardSettingsCatalog.qml'"
check 'settings toggle is labelled as detection, not installation' \
    "! grep -qF 'Auto-install themes' '$REPO_ROOT/modules/ii/settings/DashboardSettingsCatalog.qml'"
check 'installer log does not claim packages were provisioned' \
    "! grep -qF 'Provisioning compatible app themes' '$REPO_ROOT/install.sh'"

# --- live regressions: generated destination must never be a source ----------
mkdir -p "$XDG_CONFIG_HOME/Kvantum"
printf '[General]\ntheme=MaterialAdw\n' > "$XDG_CONFIG_HOME/Kvantum/kvantum.kvconfig"
out="$TMP_DIR/generated-source.json"
APP_THEMING_RESOLVED_FILE="$out" bash "$PROVISION" dark --detect
check 'generated MaterialAdw is never selected as the Kvantum source' \
    "test \"\$(jq -r .kvantumSourceDir '$out')\" = Colloid"
check 'generated source keeps the real Colloid dark kvconfig' \
    "test \"\$(jq -r .kvantumDarkSource '$out')\" = ColloidDark.kvconfig"

# --- live regressions: broken qt6ct symlink must not abort app theming --------
rm -rf "$XDG_CONFIG_HOME/qt6ct"
ln -s "$TMP_DIR/missing-qt6ct" "$XDG_CONFIG_HOME/qt6ct"
err="$TMP_DIR/stderr"
APP_THEMING_NO_EXTERNAL=1 bash "$APP_THEMING" dark 2>"$err" >/dev/null
check 'broken qt6ct symlink is skipped with a clear warning' \
    "grep -qF 'broken symlink' '$err' && ! grep -q 'cannot create directory' '$err'"
check 'other app settings are still written with a broken qt6ct symlink' \
    "grep -q '^ColorScheme=Matugen' '$XDG_CONFIG_HOME/kdeglobals'"

# --- KDE ColorScheme must exist, otherwise Dolphin falls back to Breeze ------
KDE_SCHEME="$XDG_DATA_HOME/color-schemes/Matugen.colors"
check 'KDE: Matugen.colors is generated from the palette' \
    "test -f '$KDE_SCHEME'"
check 'KDE: scheme name matches kdeglobals' \
    "grep -q '^ColorScheme=Matugen$' '$KDE_SCHEME'"
check 'KDE: view background follows palette background' \
    "grep -q '^BackgroundNormal=#101410$' '$KDE_SCHEME'"
check 'KDE: selection accent follows palette primary' \
    "grep -q '^BackgroundNormal=#ff00ff$' '$KDE_SCHEME'"
check 'KDE: no false claim that matugen generates the scheme' \
    "! grep -q 'matugen generates' '$APP_THEMING'"

# XDG_DATA_HOME is optional in the XDG spec; live shell sessions may not export it
unset_err="$TMP_DIR/unset-xdg-data.err"
env -u XDG_DATA_HOME APP_THEMING_NO_EXTERNAL=1 \
    HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" XDG_STATE_HOME="$XDG_STATE_HOME" \
    bash "$APP_THEMING" dark 2>"$unset_err" >/dev/null
check 'XDG_DATA_HOME unset: no unbound-variable error' \
    "! grep -q 'unbound variable' '$unset_err'"
check 'XDG_DATA_HOME unset: scheme written to ~/.local/share' \
    "test -f '$HOME/.local/share/color-schemes/Matugen.colors'"

# --- qt6ct needs a real palette file and correct keys, otherwise QtWidgets ---
# falls back to a light palette (white alternating rows in Dolphin).
QT6CT_CONF="$XDG_CONFIG_HOME/qt6ct/qt6ct.conf"
QT6CT_SCHEME="$XDG_CONFIG_HOME/qt6ct/colors/Matugen.conf"
check 'qt6ct: broken config symlink is replaced so config can be written' \
    "test -f '$QT6CT_CONF'"
check 'qt6ct: config points at the generated palette file' \
    "grep -q '^color_scheme_path=$QT6CT_SCHEME$' '$QT6CT_CONF'"
check 'qt6ct: custom palette is enabled' \
    "grep -q '^custom_palette=true$' '$QT6CT_CONF'"
check 'qt6ct: Matugen palette file is generated' \
    "test -f '$QT6CT_SCHEME'"
check 'qt6ct: palette has opaque active colors' \
    "grep -q '^active_colors=#ffe0e2e0,' '$QT6CT_SCHEME' && grep -q '#ff101410,' '$QT6CT_SCHEME'"
check 'qt6ct: palette has 21 QPalette roles' \
    "test \"\$(grep '^active_colors=' '$QT6CT_SCHEME' | cut -d= -f2 | tr ',' '\\n' | wc -l)\" -eq 21"

# --- stale QT_STYLE_OVERRIDE must be removed from systemd and D-Bus -----------
: > "$CAPTURE/systemctl"
: > "$CAPTURE/dbus-update-activation-environment"
APP_THEMING_NO_EXTERNAL=0 bash "$APP_THEMING" dark >/dev/null 2>&1
check 'systemd user environment drops stale QT_STYLE_OVERRIDE' \
    "grep -qx -- '--user unset-environment QT_STYLE_OVERRIDE' '$CAPTURE/systemctl'"
check 'D-Bus activation environment never receives a stale override value' \
    "! grep -Eq 'QT_STYLE_OVERRIDE=.+' '$CAPTURE/dbus-update-activation-environment'"
check 'D-Bus activation environment explicitly clears the stale override' \
    "grep -qx -- '--systemd QT_STYLE_OVERRIDE=' '$CAPTURE/dbus-update-activation-environment'"

check 'shell launch strips a stale Qt style override' \
    "grep -qF 'unset QT_STYLE_OVERRIDE' '$REPO_ROOT/scripts/launch-shell.sh'"

# --- an empty palette must never leak template placeholders -----------------
empty_palette="$TMP_DIR/empty-palette.scss"
: > "$empty_palette"
APP_THEMING_PALETTE_FILE="$empty_palette" APP_THEMING_NO_EXTERNAL=1 \
    bash "$APP_THEMING" dark >/dev/null 2>&1
check 'empty palette: QQC2 config has a real accent' \
    "grep -q '^Accent=#[0-9a-fA-F]\{6\}$' '$QQC'"
check 'empty palette: no unresolved template placeholders' \
    "! grep -q '{{' '$QQC'"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[[ "$fail" -eq 0 ]]
