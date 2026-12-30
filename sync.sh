#!/usr/bin/env bash
#
# sync.sh -- push this checkout into the live config of the current user.
#
# The shell never runs from this repo: it runs from
# ~/.config/quickshell/end4-pC, and Hyprland reads ~/.config/hypr. An edit
# here is invisible until it is copied across, which is why this exists --
# the same job install.sh does, but for a working tree instead of a fresh
# install, and without touching the parts of the live config that belong to
# the running system rather than to this checkout.
#
# Full option list and exit codes: ./sync.sh --help
# Common examples:
#   ./sync.sh --dry-run --check
#   ./sync.sh --keybinds-only --no-reload
#   ./sync.sh --user NAME --no-reload
#
# User files are declared in defaults/sync/user-files.json. Only those are
# preserved in <qs_dest>/.sync/user/ and restored on top of a fresh deploy;
# generated files, caches and system defaults always come from the checkout.
# A version bump runs scripts/migrations/vN.sh once and records it in
# <qs_dest>/.sync/user-version. A timestamped copy of every saved file is kept
# in <qs_dest>/.sync/backups/.
#
set -uo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# -c compares by checksum, so a file whose content already matches is left
# alone even when its timestamp differs -- several live files are owned by root
# from an old install, and touching those would only produce permission errors.
# --no-times keeps rsync from rewriting timestamps for the same reason.
rsync_flags=(-a -c --no-times --delete --itemize-changes)

PROG=${0##*/}
VERSION=dev

usage() {
    cat <<'EOF'
Usage: sync.sh [OPTIONS]

Push this checkout into the live config of the current (or selected) user.
Run install.sh first; the deployed trees must already exist.

Options:
  -h, --help           Show this help and exit.
  --version            Print version and exit.
  -n, --dry-run        Show what would change, write nothing, reload nothing.
  --no-reload          Skip `hyprctl reload`.
  --no-audio-restart   Deploy the WirePlumber fragment but do not restart
                       WirePlumber (takes effect at next login).
  --check              Run tests/qml-compile-check.sh first; abort on failure.
  --force              Sync even while the session is locked (dangerous: a
                       hot-reload can kill the lock screen).
  --no-session-restore Skip the hypr-persist autostart/config deploy (env:
                       SESSION_RESTORE=0).
  --keybinds-only      Skip the tree sync; only regenerate the keybind Lua
                       files and the command bridge, then reload.
  --user NAME          Target NAME's config instead of the detected user.
  --user=NAME          Same, single-token form.
  --sddm               Also deploy the SDDM greeter and register it as the
                       current theme (opt-in: rewrites /etc/sddm.conf.d).
  --reload-sddm        With a TTY, ask to restart SDDM after --sddm. This ends
                       active graphical sessions; opt-in.
  --                   Stop option parsing.

User edits in the live tree are saved to <qs_dest>/.sync/user/ and restored
after each deploy; timestamped copies live in <qs_dest>/.sync/backups/.

Exit status:
  0  sync complete (also used when a locked session stopped the sync)
  1  sync finished with problems, or --check found compile errors
  2  invalid command line, unknown user, or missing deployment directory
EOF
}

die() { printf '%s: error: %s\n' "$PROG" "$*" >&2; exit 2; }
need_value() { [[ $# -ge 2 ]] || die "$1 needs a value"; }

dry_run=0
do_reload=1
audio_restart=1
do_check=0
force=0
SESSION_RESTORE="${SESSION_RESTORE:-1}"
keybinds_only=0
do_sddm=0
reload_sddm=0
target_user_override=""
while (($#)); do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        --version) printf 'end4-pC sync %s\n' "$VERSION"; exit 0 ;;
        --dry-run|-n) dry_run=1 ;;
        --no-reload)  do_reload=0 ;;
        --no-audio-restart) audio_restart=0 ;;
        --check)      do_check=1 ;;
        --force)      force=1 ;;
        --no-session-restore) SESSION_RESTORE=0 ;;
        --keybinds-only) keybinds_only=1 ;;
        --sddm) do_sddm=1 ;;
        --reload-sddm) reload_sddm=1 ;;
        --user=*) target_user_override="${1#*=}" ;;
        --user) need_value "$@"; target_user_override="$2"; shift ;;
        --) shift; break ;;
        -*) die "unknown option: $1 (try --help)" ;;
        *) die "unexpected argument: $1 (try --help)" ;;
    esac
    shift
done

if [[ -n "$target_user_override" ]] \
   && ! getent passwd "$target_user_override" >/dev/null 2>&1; then
    die "unknown user: $target_user_override"
fi

# Resolve the target the same way install.sh does, so a sync started under
# sudo still updates the invoking user's config instead of /root.
resolve_target_home() {
    local user home
    # Explicit escape hatch for hosted tests and containers: when the caller
    # supplies a target home, never fall back to the first /home user.
    if [[ -n "${SYNC_TARGET_HOME:-}" ]]; then
        TARGET_USER="${SYNC_TARGET_USER:-$(id -un)}"
        TARGET_HOME="$SYNC_TARGET_HOME"
        return
    fi
    if [[ $(id -u) -eq 0 ]]; then
        if [[ -n "${SUDO_USER:-}" ]]; then
            user="$SUDO_USER"
            home=$(eval echo "~$user")
        else
            # Never guess "the first user under /home": deploying into a
            # stranger's home (or silently nowhere) reads exactly like the
            # user's own configs were dropped. Prefer the sole candidate
            # that already owns a deployed quickshell tree; require an
            # explicit --user/SUDO_USER/SYNC_TARGET_HOME otherwise.
            local home_root="${SYNC_HOME_ROOT:-/home}"
            local -a candidates=() owners=()
            mapfile -t candidates < <(find "$home_root" -maxdepth 1 -mindepth 1 -type d -printf '%f\n' 2>/dev/null | sort)
            local c
            for c in ${candidates[@]+"${candidates[@]}"}; do
                [[ -d "$home_root/$c/.config/quickshell/end4-pC" ]] && owners+=("$c")
            done
            if [[ ${#owners[@]} -eq 1 ]]; then
                user="${owners[0]}"
                home="$home_root/$user"
            elif [[ ${#candidates[@]} -eq 1 ]]; then
                user="${candidates[0]}"
                home="$home_root/$user"
            else
                echo "sync.sh: cannot detect the target user (running as root, SUDO_USER unset)." >&2
                echo "         Candidates: ${candidates[*]:-<none>}; with an existing deploy: ${owners[*]:-<none>}" >&2
                echo "         Re-run with --user NAME, or set SYNC_TARGET_HOME (the right home directory)." >&2
                exit 2
            fi
        fi
    else
        user=$(id -un)
        home="$HOME"
    fi
    TARGET_USER="$user"
    TARGET_HOME="$home"
}
resolve_target_home
if [[ -n "$target_user_override" ]]; then
    TARGET_USER="$target_user_override"
    TARGET_HOME=$(getent passwd "$TARGET_USER" 2>/dev/null | cut -d: -f6)
    if [[ -z "$TARGET_HOME" || ! -d "$TARGET_HOME" ]]; then
        echo "sync.sh: unknown user: $TARGET_USER" >&2
        exit 2
    fi
fi
export TARGET_USER TARGET_HOME

config_home="$TARGET_HOME/.config"
qs_dest="$config_home/quickshell/end4-pC"
hypr_dest="$config_home/hypr"
sddm_hook="/usr/local/lib/end4pc/sddm-wallpaper-sync.sh"
default_keybind_snippet="$src/defaults/hyprland/keybinds-snippet.lua"
custom_keybinds="$hypr_dest/custom/keybinds.lua"
# The live keybind Lua files and the quickshell command bridge are generated
# from the frozen catalog plus the optional user overlay. Every path below is
# derived from TARGET_USER/TARGET_HOME, never from a bare $HOME.
keybind_catalog="$src/defaults/hyprland/keybinds.json"
keybind_generator="$src/scripts/hyprland/generate_keybinds.py"
keybind_overlay="$hypr_dest/custom/keybind-overlay.json"
main_keybinds="$hypr_dest/hyprland/keybinds.lua"
commands_json="$qs_dest/state/generated-commands.json"
# Persistent user layer + safety backups, deliberately inside the deployed
# quickshell config but under a dot-directory rsync/QML both ignore.
sync_state="$qs_dest/.sync"
user_layer="$sync_state/user"
backups_dir="$sync_state/backups"
# The layered config's user file. Every Settings choice (including the app
# window rules) lives here, outside every synced tree. The guard around the
# deploy proves no step touched it and restores it if one ever does.
user_config_file="$TARGET_HOME/.config/illogical-impulse/user-overrides.json"
user_config_backup="$sync_state/user-config.sync-backup"

# Never write to a locked session. quickshell hot-reloads on every config
# file change, and reloading while the session-lock surface is up destroys
# that surface: Hyprland then shows its "lockscreen app died" screen and the
# session cannot be recovered without a relogin (incident: 2026-11-12, when
# a mid-lock sync bricked the DE). Read-only --dry-run is still allowed.
session_locked() {
    local st=""
    if command -v qs >/dev/null 2>&1; then
        # qs needs the compositor env to discover the running instance;
        # sync.sh is often run from bare/ssh shells or with sudo, so derive
        # the runtime dir from the TARGET user, not from root's id. The
        # mid-lock incident happened exactly that way.
        local runtime_dir="/run/user/$(id -u "$TARGET_USER" 2>/dev/null || echo 0)"
        [[ -n "${XDG_RUNTIME_DIR:-}" && -d "$XDG_RUNTIME_DIR" ]] && runtime_dir="$XDG_RUNTIME_DIR"
        # The newest hypr/* directory can belong to a compositor that crashed
        # on startup. Ask the shared resolver which instance owns a socket.
        local signature display sock shell_id
        signature="$(XDG_RUNTIME_DIR="$runtime_dir" \
            bash "$qs_dest/scripts/hyprland/live-hypr-instance.sh" 2>/dev/null)" || signature=""
        display="${WAYLAND_DISPLAY:-}"
        if [[ -z "$display" || ! -S "$runtime_dir/$display" ]]; then
            display=""
            for sock in "$runtime_dir"/wayland-*; do
                [[ -S "$sock" ]] && { display="${sock##*/}"; break; }
            done
        fi
        local -a env_args=("XDG_RUNTIME_DIR=$runtime_dir")
        [[ -n "$display" ]] && env_args+=("WAYLAND_DISPLAY=$display")
        [[ -n "$signature" ]] && env_args+=("HYPRLAND_INSTANCE_SIGNATURE=$signature")
        local -a run_prefix=()
        if [[ $(id -u) -eq 0 && "$TARGET_USER" != root ]] && command -v runuser >/dev/null 2>&1; then
            run_prefix=(runuser -u "$TARGET_USER" --)
        fi
        # The live shell is path-launched; `qs -c end4-pC` cannot see it.
        shell_id="$("${run_prefix[@]}" env "${env_args[@]}" \
            bash "$qs_dest/scripts/hyprland/live-shell-id.sh" "$qs_dest/shell.qml" 2>/dev/null)" || shell_id=""
        if [[ -n "$shell_id" ]]; then
            st=$("${run_prefix[@]}" env "${env_args[@]}" \
                qs ipc --id "$shell_id" call lock status 2>/dev/null) || st=""
        else
            st=$("${run_prefix[@]}" env "${env_args[@]}" \
                qs -c end4-pC ipc call lock status 2>/dev/null) || st=""
        fi
    fi
    [[ "$st" == locked* ]] && return 0
    pgrep -x hyprlock >/dev/null 2>&1 && return 0
    return 1
}
if [[ $force -eq 0 && $dry_run -eq 0 ]] && session_locked; then
    echo "sync.sh: the session is LOCKED -- nothing was copied, nothing reloaded."
    echo "         Touching the live config would hot-reload quickshell and kill"
    echo "         the lock screen (Hyprland 'lockscreen app died' screen)."
    echo "         Unlock the screen and run again, or pass --force to override."
    exit 0
fi

command -v rsync >/dev/null 2>&1 || { echo "sync.sh: rsync is required" >&2; exit 2; }
[[ -d "$qs_dest" ]]   || { echo "sync.sh: $qs_dest does not exist -- run install.sh first" >&2; exit 2; }
[[ -d "$hypr_dest" ]] || { echo "sync.sh: $hypr_dest does not exist -- run install.sh first" >&2; exit 2; }

# ---------------------------------------------------------------------------
# What stays on the live side
# ---------------------------------------------------------------------------

# The colour pipeline (matugen, applied through scripts/colors) rewrites these
# from the wallpaper; the copies in the repo are only as fresh as the last time
# the checkout was touched, so copying them back would silently revert the
# theme. shellOverrides carries local tuning (gaps, blur) that must not be
# overwritten. custom/, monitors.lua and profiles/ exist only in the live tree.
# hypridle.conf is generated: the shell writes it from config.json whenever an
# idle timeout changes and reconciles the file back to config.json, so the
# repo copy is a stale snapshot that would fight that reconciliation.
hypr_keep=(
    --exclude='/custom/'
    --exclude='/monitors.lua'
    --exclude='/profiles/'
    # hypridle.conf is generated by the shell from config.json.
    --exclude='/hypridle.conf'
)

# Development artifacts that have no business in the deployed tree. .git is
# excluded because install.sh copied the whole checkout once and the live tree
# therefore carries a stale 57M repository: without this every commit would
# push object files into the config and the verification pass would then
# report them as unsynced forever. .sync/ is our own user layer/backups.
qs_keep=(
    --exclude='/dots/'
    --exclude='/.omp/'
    --exclude='/file:/'
    --exclude='/.git/'
    --exclude='/verification_complete.txt'
    --exclude='/.backup-*/'
    --exclude='/.sync/'
    --exclude='/.superpowers/'
    --exclude='/.cache/'
    --exclude='/.cargo/'
    # state/generated-commands.json is written by generate_keybind_lua(); it is
    # runtime output, not part of the checkout, so --delete must not eat it.
    --exclude='/state/'
    --exclude='__pycache__/'
)

# diff's --exclude takes a pattern relative to the root and no leading slash,
# so the same exclusions are spelled out again for the verification pass.
qs_diff_keep=(--exclude=dots --exclude=.omp --exclude='file:'
              --exclude=.git --exclude=verification_complete.txt --exclude='.backup-*'
              --exclude=.sync --exclude=.superpowers --exclude=.cache --exclude=.cargo --exclude=state --exclude=__pycache__)
hypr_diff_keep=(--exclude=custom --exclude=monitors.lua --exclude=profiles
                --exclude=hypr-persist.toml
                --exclude=shellOverrides --exclude=colors.lua --exclude=colors.conf
                --exclude=hypridle.conf --exclude=hyprland.lua --exclude=hyprland
                --exclude=hyprlock --exclude=hyprlock.conf
                --exclude='hyprlock.conf.*' --exclude=scripts)

# ---------------------------------------------------------------------------
# install.sh writes into the deployed copy of a few scripts, so the checkout
# never equals the live tree for those. patch_form() reproduces exactly what
# install.sh writes, which lets the sync compare like with like:
#
#   1. QUICKSHELL_CONFIG_NAME "ii" (upstream's name) -> this config's name
#   2. the SDDM wallpaper hook appended after the switch() call
#
# See install.sh:126 (name) and install.sh:606 (SDDM hook).
# ------------------------------------------------------------------------

patch_form() {
    local f="$1" hook=""
    [[ "$f" == */scripts/colors/switchwall.sh ]] && hook="$sddm_hook"
    sed 's/QUICKSHELL_CONFIG_NAME="ii"/QUICKSHELL_CONFIG_NAME="end4-pC"/g' "$f" \
    | awk -v hook="$hook" '
        { buf[NR] = $0; if ($0 ~ /^    switch "\$imgpath"/) last = NR }
        END {
            for (i = 1; i <= NR; i++) {
                print buf[i]
                if (hook != "" && i == last) {
                    print ""
                    print "# SDDM wallpaper sync (installed by end4-pC install.sh)"
                    print "sudo -n " hook " &"
                }
            }
        }'
}

# Scripts install.sh patches, and the per-file skip list: a script is skipped
# only when the live copy already equals its patched form, so a real edit in
# the checkout still gets through while an untouched file is not rewritten and
# re-patched on every single run.
qs_patched=()
qs_rsync_skip=()
while IFS= read -r f; do
    rel="${f#"$src"/}"
    qs_patched+=("$rel")
    live="$qs_dest/$rel"
    # `awk '1'` on the live side only so the two streams are compared with the
    # same end-of-file style: patch_form() goes through awk, which always ends
    # the last line with a newline, and a checkout file that does not would
    # otherwise read as different on every single run.
    if [[ -f "$live" ]] && diff -q <(patch_form "$f") <(awk '1' "$live") >/dev/null 2>&1; then
        qs_rsync_skip+=(--exclude="/$rel")
    fi
done < <(grep -rl 'QUICKSHELL_CONFIG_NAME="ii"' "$src/scripts" --include='*.sh' 2>/dev/null | sort)

# They are always excluded from the plain diff below; verify_patched() checks
# them properly instead, against their patched form.
qs_diff_skip=()
for rel in ${qs_patched[@]+"${qs_patched[@]}"}; do
    qs_diff_skip+=(--exclude="$(basename "$rel")")
done

# Live files another user owns cannot be updated: rsync would have to chmod or
# chgrp them, which fails with EPERM and takes the whole transfer down (exit 23)
# even when the content already matches. Skipping them keeps a clean sync clean;
# the verification pass still compares their content, so a root-owned file that
# genuinely needs changing still shows up as out of sync.
root_owned_note=()
collect_root_owned() {
    local dest="$1" prefix="$2" live rel
    local -n out="$3"
    # Root can always chmod/chown, so there is no EPERM risk to avoid. The old
    # `! -user $(id -u)` check flagged every target-user file when sync.sh ran
    # as root, silently excluded the whole tree, and printed a misleading
    # "owned by root" warning with a chown suggestion.
    [[ $(id -u) -eq 0 ]] && return 0
    while IFS= read -r live; do
        [[ -n "$live" ]] || continue
        rel="${live#"$prefix"/}"
        out+=(--exclude="/$rel")
        root_owned_note+=("$prefix/$rel")
    done < <(find "$dest" -type f -not -path '*/.cache/*' -not -path '*/.cargo/*' -not -user "$(id -u)" 2>/dev/null)
}
qs_root_owned=()
hypr_root_owned=()
collect_root_owned "$qs_dest"   "$qs_dest"   qs_root_owned
collect_root_owned "$hypr_dest" "$hypr_dest" hypr_root_owned

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

fail=0

# rsync one tree, then print only what actually changed. itemize-changes emits
# ">f... path" for a transfer, "*deleting path" for a removal, "cd... path" for
# a directory; everything else is a no-op and is dropped from the report.
# Pass --no-delete as the first argument for trees that own live-only files:
# the hypr tree must never have files erased by a --delete pass.
sync_tree() {
    local label="$1"; shift
    local no_delete=0
    if [[ "${1:-}" == "--no-delete" ]]; then no_delete=1; shift; fi
    local log err rc changes
    log=$(mktemp) err=$(mktemp)

    # rsync has no `--no-delete`; build the flag list without --delete for
    # trees whose live side owns files the checkout does not carry.
    local -a flags=()
    local flag
    for flag in "${rsync_flags[@]}"; do
        if [[ $no_delete -eq 1 && "$flag" == "--delete" ]]; then continue; fi
        flags+=("$flag")
    done
    [[ $dry_run -eq 1 ]] && flags+=(-n)

    rsync "${flags[@]}" "$@" >"$log" 2>"$err"
    rc=$?

    echo "== $label =="
    # With --itemize-changes rsync prints nothing for a file it left alone, so
    # every line here is a real change: a transfer, a deletion, or a pure
    # attribute update (">f" / "*deleting" / a leading "." for perms/owner).
    changes=$(sed -E 's/^\*deleting /deleted /; s/^>f[^ ]* /copied  /; s/^cd[^ ]* /mkdir  /; s/^cL[^ ]* /link   /; s/^\.[a-zA-Z][^ ]* /updated /' "$log")
    if [[ -n "$changes" ]]; then
        printf '%s\n' "$changes"
    else
        echo "       (no changes)"
    fi

    if [[ $rc -ne 0 ]]; then
        echo "  !! rsync exited $rc:" >&2
        sed 's/^/       /' "$err" | head -25 >&2
        fail=1
    fi

    rm -f "$log" "$err"
}

verify_tree() {
    local label="$1"; shift
    local leftovers
    leftovers=$(diff -rq "$@" 2>&1 || true)
    if [[ -n "$leftovers" ]]; then
        echo "!! $label is NOT in sync:" >&2
        printf '%s\n' "$leftovers" | sed 's/^/       /' >&2
        fail=1
    else
        echo "OK  $label matches the checkout"
    fi
}

# The install-patched scripts cannot be compared with a plain diff, so each one
# is checked against what it is supposed to look like after install.sh ran.
verify_patched() {
    local rel live bad=0
    for rel in ${qs_patched[@]+"${qs_patched[@]}"}; do
        live="$qs_dest/$rel"
        if [[ ! -f "$live" ]] || ! diff -q <(patch_form "$src/$rel") <(awk '1' "$live") >/dev/null 2>&1; then
            echo "!! $rel is NOT in sync (expected its install-patched form):" >&2
            diff -u <(patch_form "$src/$rel") <(awk '1' "$live") 2>&1 | sed 's/^/       /' | head -30 >&2
            bad=1
        fi
    done
    if [[ $bad -eq 0 ]]; then
        echo "OK  ${#qs_patched[@]} install-patched scripts match their patched form"
    else
        fail=1
    fi
}

# Re-apply what install.sh writes, after a copy has replaced it.
deploy_patches() {
    local f
    while IFS= read -r -d '' f; do
        if grep -q 'QUICKSHELL_CONFIG_NAME="ii"' "$f" 2>/dev/null; then
            sed -i 's/QUICKSHELL_CONFIG_NAME="ii"/QUICKSHELL_CONFIG_NAME="end4-pC"/g' "$f"
            echo "patched QUICKSHELL_CONFIG_NAME in ${f#"$qs_dest"/}"
        fi
    done < <(find "$qs_dest/scripts" -type f -name '*.sh' -print0 2>/dev/null)

    # install.sh:606 -- refresh the SDDM greeter wallpaper after switch().
    local switchwall="$qs_dest/scripts/colors/switchwall.sh" line tmp mode
    if [[ -f "$switchwall" ]] && ! grep -q 'sddm-wallpaper-sync.sh' "$switchwall"; then
        line=$(grep -nF '    switch "$imgpath' "$switchwall" | tail -1 | cut -d: -f1)
        if [[ -n "$line" ]]; then
            tmp=$(mktemp); mode=$(stat -c '%a' "$switchwall")
            head -n "$line" "$switchwall" > "$tmp"
            printf '\n# SDDM wallpaper sync (installed by end4-pC install.sh)\nsudo -n %s &\n' "$sddm_hook" >> "$tmp"
            tail -n +"$((line + 1))" "$switchwall" >> "$tmp"
            mv "$tmp" "$switchwall"; chmod "$mode" "$switchwall"
            echo "reinstalled the SDDM wallpaper hook in scripts/colors/switchwall.sh"
        else
            echo "!! switch() call not found; SDDM wallpaper hook was not installed" >&2
            fail=1
        fi
    fi

    # install.sh:242 -- qsConfig drives every `qs -c $qsConfig` call in the
    # Hyprland config, so it must never end up as upstream's "ii".
    for f in "$hypr_dest/hyprland/env.lua" "$hypr_dest/hyprland/variables.lua"; do
        if [[ -f "$f" ]] && grep -q 'hl\.env("qsConfig", "ii")' "$f"; then
            sed -i 's/hl\.env("qsConfig", "ii")/hl.env("qsConfig", "end4-pC")/' "$f"
            echo "patched qsConfig in ${f#"$hypr_dest"/}"
        fi
    done
}

# ---------------------------------------------------------------------------
# User file registry and one-shot migrations.
#
# The old heuristic ("differs from the project and changed since the last
# manifest") mistook generated files and Python caches for user edits. Only
# files declared in defaults/sync/user-files.json may enter the user layer.
# A version bump in that file runs scripts/migrations/vN.sh exactly once and
# records the applied version in .sync/user-version.
# ---------------------------------------------------------------------------

registry="$src/defaults/sync/user-files.json"
migration_marker="$sync_state/user-version"
declare -a USER_FILES=()
registry_version=0
user_registry_loaded=0

load_user_registry() {
    [[ $user_registry_loaded -eq 1 ]] && return 0
    user_registry_loaded=1
    [[ -f "$registry" ]] || return 0
    local line key first second third
    while IFS=$'\t' read -r key first second third; do
        case "$key" in
            version) registry_version="${first//[^0-9]/}" ;;
            file)    USER_FILES+=("$first:$second") ;;
        esac
    done < <(python3 - "$registry" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as fh:
    data = json.load(fh)
print("version\t%s\t" % data.get("version", 0))
for entry in data.get("user_files", []):
    namespace, rel = entry.split("/", 1)
    print("file\t%s\t%s" % (namespace, rel))
PY
    )
    [[ -n "$registry_version" ]] || registry_version=0
}

is_declared_user_file() {
    local ns="$1" rel="$2" entry
    for entry in ${USER_FILES[@]+"${USER_FILES[@]}"}; do
        [[ "$entry" == "$ns:$rel" ]] && return 0
    done
    return 1
}

# Generated output, caches and project-owned defaults are never user files.
is_generated_path() {
    local ns="$1" rel="$2"
    # System defaults belong to the checkout; a locally modified copy must
    # never be restored over a newer project version.
    [[ "$rel" == defaults/* ]] && return 0
    case "$rel" in
        */__pycache__/*|*.pyc|state/*|defaults/*|.git/*|sync.sh|shellOverrides/*)
            return 0 ;;
    esac
    [[ "$ns" == "hypr" && "$rel" == "custom/keybinds.lua" ]] && return 0
    return 1
}

run_user_migrations() {
    [[ $dry_run -eq 1 ]] && return 0
    load_user_registry
    local current=0 version script
    if [[ -f "$migration_marker" ]]; then
        current=$(tr -dc '0-9' < "$migration_marker")
        [[ -n "$current" ]] || current=0
    fi
    for ((version = current + 1; version <= registry_version; version++)); do
        script="$src/scripts/migrations/v$version.sh"
        [[ -f "$script" ]] || continue
        echo "== user config migration v$version =="
        if ! END4PC_HOME="$TARGET_HOME" END4PC_SYNC_STATE="$sync_state" \
                END4PC_USER_LAYER="$user_layer" bash "$script"; then
            echo "sync.sh: user config migration v$version failed" >&2
            fail=1
            return 1
        fi
    done
    printf '%s\n' "$registry_version" > "$migration_marker"
}

# ---------------------------------------------------------------------------
# User layer: files declared as user-owned are kept across a fresh deploy.
# A timestamped backup is kept for every file saved.
# ---------------------------------------------------------------------------

manifest="$sync_state/manifest"

# Raw bytes, not `awk '1'` -- awk would mangle binary assets (fonts, sounds,
# images) into fake differences. Only the install-patched scripts are compared
# through awk so their EOF-newline style matches patch_form()'s output.
is_patched() {
    local rel="$1" p
    for p in ${qs_patched[@]+"${qs_patched[@]}"}; do
        [[ "$p" == "$rel" ]] && return 0
    done
    return 1
}

# Hashing files one at a time spawns sha256sum+awk per file: ~43s for the ~5k
# files in a deployed tree, and sync.sh hashes it three times. Hash whole
# trees in one process each and look the values up instead. -z emits NUL-
# terminated records, so paths with whitespace survive intact.
declare -A _SHA_CACHE=()
bulk_hash() {
    local root="$1" line hash path
    [[ -d "$root" ]] || return 0
    while IFS= read -r -d '' line; do
        [[ ${#line} -ge 66 ]] || continue
        hash="${line:0:64}"
        path="${line:66}"
        _SHA_CACHE["$path"]="$hash"
    done < <(find "$root" -type f -not -path '*/.cache/*' -not -path '*/.cargo/*' -print0 2>/dev/null \
             | xargs -0 -r sha256sum -z 2>/dev/null)
}
build_hash_cache() {
    _SHA_CACHE=()
    bulk_hash "$src"
    bulk_hash "$qs_dest"
    if [[ -d "$src/dots/.config/hypr" ]]; then
        bulk_hash "$src/dots/.config/hypr"
        bulk_hash "$hypr_dest"
    fi
}
# These helpers set RESULT_SHA instead of printing it. A `$(func ...)` call
# forks a subshell; with ~5k files hashed several times per sync that alone
# cost minutes. Only the handful of install-patched files still need a pipe.
RESULT_SHA=""
raw_sha() {
    local cached="${_SHA_CACHE[$1]:-}"
    if [[ -n "$cached" ]]; then RESULT_SHA="$cached"; return 0; fi
    # Rare: a file created after the cache was built.
    RESULT_SHA=$(sha256sum "$1" 2>/dev/null)
    RESULT_SHA="${RESULT_SHA%% *}"
    return 0
}

live_sha() {
    local ns="$1" rel="$2" live="$3"
    if [[ "$ns" == "quickshell" ]] && is_patched "$rel"; then
        RESULT_SHA=$(awk '1' "$live" | sha256sum)
        RESULT_SHA="${RESULT_SHA%% *}"
    else
        raw_sha "$live"
    fi
}

project_sha_of() {
    local ns="$1" rel="$2" srcfile="$3"
    [[ -f "$srcfile" ]] || { RESULT_SHA=""; return 1; }
    if [[ "$ns" == "quickshell" ]] && is_patched "$rel"; then
        RESULT_SHA=$(patch_form "$srcfile" | awk '1' | sha256sum)
        RESULT_SHA="${RESULT_SHA%% *}"
    else
        raw_sha "$srcfile"
    fi
}

declare -A MAN_LIVE=() MAN_PROJ=()
load_manifest() {
    MAN_LIVE=(); MAN_PROJ=()
    [[ -f "$manifest" ]] || return 0
    local k lv pv
    while IFS=$'\t' read -r k lv pv; do
        [[ -n "$k" ]] || continue
        MAN_LIVE["$k"]="$lv"
        MAN_PROJ["$k"]="$pv"
    done < "$manifest"
}

write_manifest() {
    [[ $dry_run -eq 1 ]] && return 0
    local tmp rel live srcfile lv pv
    tmp=$(mktemp)
    while IFS= read -r -d '' live; do
        rel="${live#"$qs_dest"/}"
        [[ "$rel" == .sync/* ]] && continue
        # A stale .git copy left by an old install is not user config.
        [[ "$rel" == .git/* ]] && continue
        [[ -f "$live" ]] || continue
        srcfile="$src/$rel"
        project_sha_of "quickshell" "$rel" "$srcfile" 2>/dev/null || true
        pv="$RESULT_SHA"
        live_sha "quickshell" "$rel" "$live"
        lv="$RESULT_SHA"
        printf 'quickshell/%s\t%s\t%s\n' "$rel" "$lv" "$pv" >> "$tmp"
    done < <(find "$qs_dest" -type f -not -path "$qs_dest/.sync/*" -not -path "$qs_dest/.cache/*" -not -path "$qs_dest/.cargo/*" -print0 2>/dev/null)
    if [[ -d "$src/dots/.config/hypr" ]]; then
        while IFS= read -r -d '' live; do
            rel="${live#"$hypr_dest"/}"
            [[ -f "$live" ]] || continue
            srcfile="$src/dots/.config/hypr/$rel"
            project_sha_of "hypr" "$rel" "$srcfile" 2>/dev/null || true
            pv="$RESULT_SHA"
            live_sha "hypr" "$rel" "$live"
            lv="$RESULT_SHA"
            printf 'hypr/%s\t%s\t%s\n' "$rel" "$lv" "$pv" >> "$tmp"
        done < <(find "$hypr_dest" -type f -print0 2>/dev/null)
    fi
    mv -f "$tmp" "$manifest"
}

# Return 0 when the live file is a genuine user edit.
is_user_edit() {
    local ns="$1" rel="$2" live="$3" project_sha="$4"
    # sync.sh is the sync tool itself, never user config.
    if [[ "$ns" == "quickshell" && "$rel" == "sync.sh" ]]; then return 1; fi
    local key="$ns/$rel" lv prev_live
    [[ -n "$project_sha" ]] || return 1
    live_sha "$ns" "$rel" "$live"
    lv="$RESULT_SHA"
    [[ "$lv" == "$project_sha" ]] && return 1
    prev_live="${MAN_LIVE[$key]:-}"
    if [[ -n "$prev_live" ]]; then
        # Live still equals what we deployed last time: the user did not
        # touch it, so let a newer project version replace it.
        [[ "$lv" == "$prev_live" ]] && return 1
        return 0
    fi
    # No baseline yet (first run): be conservative and keep the live copy.
    return 0
}

# Extend the persistent user layer with new edits and keep a timestamped copy.
snapshot_user_edits() {
    [[ $dry_run -eq 1 ]] && return 0
    load_user_registry
    load_manifest
    mkdir -p "$user_layer" "$backups_dir"
    local stamp rel live srcfile project_sha saved_count=0 lv
    local ns f key
    stamp=$(date +%Y%m%d-%H%M%S)
    : > "$sync_state/last-user-edits.txt"

    # Drop anything the registry does not declare (including old generated
    # and cache files saved by previous sync versions).
    for ns in quickshell hypr; do
        [[ -d "$user_layer/$ns" ]] || continue
        while IFS= read -r -d '' f; do
            rel="${f#"$user_layer/$ns"/}"
            if is_generated_path "$ns" "$rel" || ! is_declared_user_file "$ns" "$rel"; then
                rm -f "$f"
                continue
            fi
            if [[ "$ns" == "quickshell" ]]; then live="$qs_dest/$rel"; else live="$hypr_dest/$rel"; fi
            if [[ ! -f "$live" ]]; then rm -f "$f"; continue; fi
            if [[ "$ns" == "quickshell" ]]; then
                project_sha_of "quickshell" "$rel" "$src/$rel" 2>/dev/null || true
            else
                project_sha_of "hypr" "$rel" "$src/dots/.config/hypr/$rel" 2>/dev/null || true
            fi
            project_sha="$RESULT_SHA"
            live_sha "$ns" "$rel" "$live"
            lv="$RESULT_SHA"
            # Keep a known edit as long as live still differs from the project.
            if [[ -n "$project_sha" && "$lv" == "$project_sha" ]]; then rm -f "$f"; fi
        done < <(find "$user_layer/$ns" -type f -print0 2>/dev/null)
    done

    # Only declared files that the deploy can overwrite need a layer copy.
    # Live-only user files (the config overlay, hypr-persist.toml) are never
    # touched by deploy and stay where they are.
    for entry in ${USER_FILES[@]+"${USER_FILES[@]}"}; do
        ns="${entry%%:*}"
        rel="${entry#*:}"
        is_generated_path "$ns" "$rel" && continue
        case "$ns" in
            quickshell) live="$qs_dest/$rel"; srcfile="$src/$rel" ;;
            hypr)       live="$hypr_dest/$rel"; srcfile="$src/dots/.config/hypr/$rel" ;;
            *)          continue ;;
        esac
        [[ -f "$live" && -f "$srcfile" ]] || continue
        project_sha_of "$ns" "$rel" "$srcfile"
        project_sha="$RESULT_SHA"
        is_user_edit "$ns" "$rel" "$live" "$project_sha" || continue
        key="$ns/$rel"
        [[ -f "$user_layer/$key" ]] && continue   # already a known edit
        mkdir -p "$(dirname "$user_layer/$key")" "$(dirname "$backups_dir/$stamp/$key")"
        cp -p "$live" "$user_layer/$key"
        cp -p "$live" "$backups_dir/$stamp/$key"
        echo "$key" >> "$sync_state/last-user-edits.txt"
        saved_count=$((saved_count + 1))
    done

    if [[ $saved_count -gt 0 ]]; then
        echo "== user edits =="
        echo "       saved $saved_count file(s) to .sync/user/ and .sync/backups/$stamp/"
    fi
}

# Safety net for undeclared user edits. Only files declared in
# defaults/sync/user-files.json are auto-restored after the deploy, but a
# hand edit to any other project file in the live tree -- or a live-only
# file rsync --delete would remove -- must never be lost either. Before
# anything is copied, every live file the deploy is about to overwrite or
# delete gets a copy in .sync/backups/<stamp>/<ns>/ preserving its relative
# path: genuine edits (live differs from the project AND from the last
# deployed manifest baseline, so a merely stale copy is left alone) plus
# live-only quickshell files. The copies are not auto-restored -- declared
# files still win automatically and project files still update -- but the
# user's content stays recoverable in overwritten-files.txt next to them.
backup_overwritten_live_files() {
    [[ $dry_run -eq 1 ]] && return 0
    load_user_registry
    load_manifest
    local stamp count=0 list ns rel live srcfile dest_root backup project_sha root
    stamp=$(date +%Y%m%d-%H%M%S)
    mkdir -p "$backups_dir/$stamp"
    list="$backups_dir/$stamp/overwritten-files.txt"
    : > "$list"
    for ns in quickshell hypr; do
        if [[ $ns == quickshell ]]; then
            root="$qs_dest"; dest_root="$src"
        else
            root="$hypr_dest"; dest_root="$src/dots/.config/hypr"
        fi
        [[ -d "$root" ]] || continue
        while IFS= read -r -d '' live; do
            rel="${live#"$root"/}"
            # Paths rsync never touches (excluded/generated/state) cannot be
            # lost to the deploy, so there is nothing to rescue.
            case "$rel" in
                .sync/*|.cache/*|.cargo/*|.git/*|.backup-*/*|state/*|dots/*|.omp/*|.superpowers/*|"file:"/*|verification_complete.txt|__pycache__/*|*/__pycache__/*|*.pyc)
                    continue ;;
            esac
            is_generated_path "$ns" "$rel" && continue
            # Declared files are snapshotted and restored by the user layer.
            is_declared_user_file "$ns" "$rel" && continue
            case "$ns" in
                hypr)
                    case "$rel" in
                        custom/*|profiles/*|shellOverrides/*|monitors.lua|hypridle.conf|hypr-persist.toml|hyprland.lua|hyprland/keybinds.lua|hyprland/colors.lua|colors.lua|colors.conf|hyprlock/colors.conf|hyprlock.conf|hyprlock.conf.*)
                            continue ;;
                    esac ;;
            esac
            srcfile="$dest_root/$rel"
            backup="$backups_dir/$stamp/$ns/$rel"
            if [[ -f "$srcfile" ]]; then
                project_sha_of "$ns" "$rel" "$srcfile" 2>/dev/null || true
                project_sha="$RESULT_SHA"
                [[ -n "$project_sha" ]] || continue
                is_user_edit "$ns" "$rel" "$live" "$project_sha" || continue
            else
                # Live-only file. The hypr tree syncs without --delete, so
                # only the quickshell deploy can erase these.
                [[ $ns == quickshell ]] || continue
                [[ "$rel" == sync.sh ]] && continue
            fi
            mkdir -p "$(dirname "$backup")"
            if cp -p "$live" "$backup" 2>/dev/null; then
                printf '%s/%s\n' "$ns" "$rel" >> "$list"
                count=$((count + 1))
            fi
        done < <(find "$root" -type f -print0 2>/dev/null)
    done
    if [[ $count -gt 0 ]]; then
        echo "== user content safety backup =="
        echo "       saved $count overwritten/deleted live file(s) to .sync/backups/$stamp/ (see overwritten-files.txt)"
    else
        rm -f "$list"
        rmdir "$backups_dir/$stamp" 2>/dev/null || true
    fi
}

# Put the saved user edits back on top of the freshly deployed files.
restore_user_edits() {
    [[ $dry_run -eq 1 ]] && return 0
    load_user_registry
    local ns rel live f
    for ns in quickshell hypr; do
        [[ -d "$user_layer/$ns" ]] || continue
        while IFS= read -r -d '' f; do
            rel="${f#"$user_layer/$ns"/}"
            if is_generated_path "$ns" "$rel" || ! is_declared_user_file "$ns" "$rel"; then
                continue
            fi
            if [[ "$ns" == "quickshell" ]]; then live="$qs_dest/$rel"; else live="$hypr_dest/$rel"; fi
            mkdir -p "$(dirname "$live")"
            cp -p "$f" "$live"
            echo "  restored user edit: $ns/$rel"
        done < <(find "$user_layer/$ns" -type f -print0 2>/dev/null)
    done
}

# ---------------------------------------------------------------------------
# Keybind blocks. The theme's default binds are injected into the user-owned
# custom/keybinds.lua behind markers. Every -- >>> ... -- <<< block in the
# snippet is managed: refreshed in place when the project changes, appended
# when missing. Everything outside the markers (the user's own binds, the
# waydroid block, the panel-managed block) is never touched. This replaces the
# old append-only, four-hardcoded-marker logic, which could never update an
# existing install and ignored the image-preview window-rule block entirely.
# ---------------------------------------------------------------------------

declare -a kb_starts=() kb_ends=() kb_blocks=()
read_keybind_blocks() {
    kb_starts=(); kb_ends=(); kb_blocks=()
    [[ -f "$default_keybind_snippet" ]] || return 0
    local line start="" block=""
    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ -z "$start" && "$line" == "-- >>> "* ]]; then
            start="$line"
            block="$line"
        elif [[ -n "$start" ]]; then
            block+=$'\n'"$line"
            if [[ "$line" == "-- <<<"* ]]; then
                kb_starts+=("$start")
                kb_ends+=("$line")
                kb_blocks+=("$block")
                start=""
            fi
        fi
    done < "$default_keybind_snippet"
}

# Replace one marker block in a file. Return 0 = replaced, 2 = already
# identical, 1 = error (start marker without a matching end marker).
replace_managed_block() {
    local file="$1" start="$2" end="$3" replacement="$4"
    local tmp
    tmp=$(mktemp)
    if MSTART="$start" MEND="$end" REPL="$replacement" awk '
        BEGIN {
            inside = 0; done = 0
            MSTART = ENVIRON["MSTART"]; MEND = ENVIRON["MEND"]; REPL = ENVIRON["REPL"]
        }
        {
            if (!done && index($0, MSTART) == 1) {
                inside = 1
                printf "%s\n", REPL
                next
            }
            if (inside) {
                if (index($0, MEND) == 1) { inside = 0; done = 1 }
                next
            }
            print
        }
        END { exit inside ? 2 : 0 }
    ' "$file" > "$tmp"; then
        if cmp -s "$file" "$tmp"; then
            rm -f "$tmp"
            return 2
        fi
        cat "$tmp" > "$file"
        rm -f "$tmp"
        return 0
    fi
    rm -f "$tmp"
    return 1
}

# Pre-generator marker injector, kept only as documentation of the old format.
# The generated custom/keybinds.lua already reproduces every managed block, so
# this is a no-op: calling it on the generated path would duplicate them.
install_keybind_defaults() {
    return 0
    [[ -f "$default_keybind_snippet" ]] || return 0
    mkdir -p "$(dirname "$custom_keybinds")"
    touch "$custom_keybinds"
    read_keybind_blocks

    local i rc added=0 refreshed=0 unchanged=0 failed=0
    local start end block label
    echo "== default keybinds =="
    for i in "${!kb_starts[@]}"; do
        start="${kb_starts[$i]}"; end="${kb_ends[$i]}"; block="${kb_blocks[$i]}"
        label="${start#-- >>> }"
        if grep -qF -- "$start" "$custom_keybinds"; then
            replace_managed_block "$custom_keybinds" "$start" "$end" "$block"
            rc=$?
            case $rc in
                0) printf '  refreshed: %s\n' "$label"; refreshed=$((refreshed + 1)) ;;
                2) unchanged=$((unchanged + 1)) ;;
                *) printf '  !! could not refresh: %s\n' "$label" >&2; failed=$((failed + 1)) ;;
            esac
        else
            printf '\n%s\n' "$block" >> "$custom_keybinds"
            printf '  added: %s\n' "$label"
            added=$((added + 1))
        fi
    done
    printf '  keybind blocks: %d added, %d refreshed, %d unchanged\n' \
        "$added" "$refreshed" "$unchanged"
    [[ $failed -eq 0 ]] || fail=1
}

# Dry-run counterpart: report what the real run would add/refresh.
keybind_report() {
    [[ -f "$default_keybind_snippet" ]] || return 0
    read_keybind_blocks
    local i start label added=0 present=0
    echo "== default keybinds =="
    for i in "${!kb_starts[@]}"; do
        start="${kb_starts[$i]}"; label="${start#-- >>> }"
        if grep -qF -- "$start" "$custom_keybinds" 2>/dev/null; then
            present=$((present + 1))
        else
            printf '  would add: %s\n' "$label"
            added=$((added + 1))
        fi
    done
    printf '  keybind blocks: %d would be added, %d present (all refreshed on a real run)\n' \
        "$added" "$present"
}

# ---------------------------------------------------------------------------
# Generated keybind Lua.
#
# The frozen catalog plus the optional user overlay are now the single source
# of truth for both keybinds.lua files and for the quickshell command bridge.
# The generator rewrites those files wholesale, so install_keybind_defaults()
# (the old marker injector) must NOT run on this path: the generated
# custom/keybinds.lua already reproduces every managed block and appending the
# old blocks again would duplicate them.
# ---------------------------------------------------------------------------

keybind_gen_report() {
    echo "== generated keybind lua (dry run) =="
    echo "       catalog: $keybind_catalog"
    if [[ -f "$keybind_overlay" ]]; then
        echo "       overlay: $keybind_overlay (would be applied)"
    else
        echo "       overlay: none ($keybind_overlay not present)"
    fi
    echo "       would write: $main_keybinds"
    echo "       would write: $custom_keybinds"
    echo "       would write: $commands_json"
}

generate_keybind_lua() {
    if [[ $dry_run -eq 1 ]]; then
        keybind_gen_report
        return 0
    fi

    if [[ ! -f "$keybind_catalog" || ! -f "$keybind_generator" ]]; then
        echo "sync.sh: keybind catalog or generator is missing; nothing generated" >&2
        fail=1
        return 1
    fi

    local -a gen_cmd=(python3 "$keybind_generator"
                      --catalog "$keybind_catalog"
                      --main-out "$main_keybinds"
                      --custom-out "$custom_keybinds"
                      --commands-out "$commands_json")
    # The overlay is strictly opt-in: only feed it to the generator when the
    # user actually has one. The generator never writes back to it.
    local overlay_note="none (defaults only)"
    if [[ -f "$keybind_overlay" ]]; then
        gen_cmd+=(--overlay "$keybind_overlay")
        gen_cmd+=(--user-config "$TARGET_HOME/.config/illogical-impulse/user-overrides.json")
        overlay_note="$keybind_overlay (applied, never modified)"
    fi

    mkdir -p "$(dirname "$main_keybinds")" "$(dirname "$custom_keybinds")" \
             "$(dirname "$commands_json")"

    echo "== generated keybind lua =="
    echo "       catalog: $keybind_catalog"
    echo "       overlay: $overlay_note"

    local out rc
    out=$("${gen_cmd[@]}" 2>&1); rc=$?
    [[ -n "$out" ]] && printf '%s\n' "$out" | sed 's/^/       /'
    if [[ $rc -ne 0 ]]; then
        echo "  !! keybind generator exited $rc" >&2
        fail=1
        return 1
    fi

    # A sync started under sudo must leave the generated files (and the dir
    # holding the bridge JSON) owned by the target user -- same pattern as
    # install.sh's `chown "$TARGET_USER:" "$dest" 2>/dev/null || true`.
    if [[ $(id -u) -eq 0 ]]; then
        chown "$TARGET_USER:" "$(dirname "$commands_json")" "$commands_json" \
              "$main_keybinds" "$custom_keybinds" 2>/dev/null || true
    fi
    echo "OK  generated: ${main_keybinds#"$TARGET_HOME"/}, ${custom_keybinds#"$TARGET_HOME"/}, ${commands_json#"$TARGET_HOME"/}"
}

# ---------------------------------------------------------------------------
# Session restore (hypr-persist): same helper install.sh uses, so a re-sync
# can enable restore without a full reinstall. Live-only Hyprland files are
# deliberately not part of the rsync trees, hence this explicit step.
# ---------------------------------------------------------------------------
sync_session_restore() {
    [[ $SESSION_RESTORE -eq 1 ]] || {
        echo "== session restore =="
        echo "       skipped: SESSION_RESTORE=0"
        return 0
    }
    echo "== session restore =="
    local dry_args=()
    [[ $dry_run -eq 1 ]] && dry_args=(--dry-run)
    bash "$src/scripts/hypr-session-restore/deploy.sh" \
        --source-dir "$src" \
        --target-home "$TARGET_HOME" \
        --target-user "$TARGET_USER" \
        "${dry_args[@]}"
    if [[ $dry_run -eq 0 ]] && ! command -v hypr-persist >/dev/null 2>&1; then
        echo "  !! hypr-persist is not installed; session restore stays unavailable" >&2
        echo "     install it with: yay -S hypr-persist" >&2
    fi
}

# ---------------------------------------------------------------------------
# Session environment: the systemd user manager keeps the DISPLAY it imported
# at login, so a later Hyprland session can hand X11 clients a dead display.
# Live-only Hyprland files are not part of the rsync trees; patch execs.lua to
# refresh the manager from the live session at every compositor start.
# ---------------------------------------------------------------------------
sync_session_env() {
    echo "== session environment =="
    local dry_args=()
    [[ $dry_run -eq 1 ]] && dry_args=(--dry-run)
    bash "$src/scripts/hyprland/deploy-session-env.sh" \
        --source-dir "$src" \
        --target-home "$TARGET_HOME" \
        --target-user "$TARGET_USER" \
        "${dry_args[@]}"
}

# ---------------------------------------------------------------------------
# Run
# ---------------------------------------------------------------------------

if [[ $do_check -eq 1 && $dry_run -eq 0 ]]; then
    echo "== qml-compile-check =="
    if ! "$src/tests/qml-compile-check.sh"; then
        echo "sync.sh: the QML does not compile, nothing was copied" >&2
        exit 1
    fi
fi

echo "target: $TARGET_USER ($TARGET_HOME)"
[[ $dry_run -eq 1 ]] && echo "-- dry run: nothing will be written --"

if [[ $keybinds_only -eq 0 ]]; then
    # Snapshot user edits BEFORE rsync --delete can overwrite them.
    [[ $dry_run -eq 1 ]] || build_hash_cache
    # Keep a private copy of the layered user file across the deploy. It is
    # not part of any synced tree, so a change after the deploy means a step
    # wrote it behind the user's back; the guard after the restore puts it
    # back. The copy lives in .sync/, which rsync excludes.
    if [[ $dry_run -eq 0 && -f "$user_config_file" ]]; then
        mkdir -p "$sync_state"
        cp -p "$user_config_file" "$user_config_backup" || user_config_backup=""
    fi
    snapshot_user_edits
    # Undeclared edits and live-only files are not auto-restored, so keep a
    # recoverable copy of everything the deploy is about to overwrite/delete.
    backup_overwritten_live_files

    sync_tree "quickshell ($qs_dest)" \
        "${qs_keep[@]}" \
        ${qs_rsync_skip[@]+"${qs_rsync_skip[@]}"} \
        ${qs_root_owned[@]+"${qs_root_owned[@]}"} \
        "$src/" "$qs_dest/"

    # Keep-awake inhibitor unit: systemd owns its lifetime, so a shell reload
    # or crash can never leave an idle-inhibitor lock behind.
    if [[ $dry_run -eq 0 ]]; then
        install -Dm644 "$src/systemd/user/end4pc-keep-awake.service" \
            "$config_home/systemd/user/end4pc-keep-awake.service"
    fi

    # Lock screen watchdog: the themed lock is the only lock client, and this
    # guard restarts the shell after a crash until the theme lock is secure.
    # Enable through default.target.wants so it also works when sync runs for
    # another user (no `systemctl --user` session required to enable it).
    if [[ $dry_run -eq 0 ]]; then
        guard_bin="$TARGET_HOME/.local/bin/end4pc-lock-guard"
        guard_unit="$config_home/systemd/user/end4pc-lock-guard.service"
        guard_want="$config_home/systemd/user/default.target.wants/end4pc-lock-guard.service"
        install -Dm755 "$src/scripts/lock/end4pc-lock-guard" "$guard_bin"
        install -Dm644 "$src/systemd/user/end4pc-lock-guard.service" "$guard_unit"
        mkdir -p "$(dirname "$guard_want")"
        ln -sfn ../end4pc-lock-guard.service "$guard_want"
        if [[ $(id -u) -eq 0 ]]; then
            chown "$TARGET_USER:" "$guard_bin" "$guard_unit" "$guard_want" 2>/dev/null || true
        fi
    fi

    # Touchpad tap ripple observer: the observer script ships inside the
    # synced Quickshell config; only its unit is deployed here, enabled via
    # default.target.wants exactly like the lock guard above. Guarded on
    # python-evdev: enabling the unit without it is an ImportError
    # crash-loop, so skip with a warning instead (install.sh installs the
    # package before the unit).
    if [[ $dry_run -eq 0 ]]; then
        if python3 -c 'import evdev' 2>/dev/null; then
            tap_unit="$config_home/systemd/user/end4pc-touchpad-tap-ripple.service"
            tap_want="$config_home/systemd/user/default.target.wants/end4pc-touchpad-tap-ripple.service"
            install -Dm644 "$src/systemd/user/end4pc-touchpad-tap-ripple.service" "$tap_unit"
            mkdir -p "$(dirname "$tap_want")"
            ln -sfn ../end4pc-touchpad-tap-ripple.service "$tap_want"
            if [[ $(id -u) -eq 0 ]]; then
                chown "$TARGET_USER:" "$tap_unit" "$tap_want" 2>/dev/null || true
            fi
        else
            echo "== touchpad tap ripple == skipped: python-evdev missing (run install.sh or install python-evdev)"
        fi
    fi

    if [[ $dry_run -eq 0 ]]; then
        systemctl --user daemon-reload 2>/dev/null || true
    fi

    # dots/ is vendored and git-ignored, so a checkout that never carried it
    # (or lost it) must not turn the whole sync into a failure. The hypr tree
    # is synced WITHOUT --delete: live-only files (hyprland.lua, colors.lua,
    # monitors.lua, hypridle.conf) are never erased.
    if [[ -d "$src/dots/.config/hypr" ]]; then
        sync_tree "hyprland ($hypr_dest)" --no-delete \
            "${hypr_keep[@]}" \
            ${hypr_root_owned[@]+"${hypr_root_owned[@]}"} \
            "$src/dots/.config/hypr/" "$hypr_dest/"
    else
        echo "== hyprland ($hypr_dest) =="
        echo "       skipped: dots/.config/hypr is not in this checkout"
    fi

    # Bluetooth volume: copy only our WirePlumber fragment. That directory is
    # user-owned and may hold unrelated config, so never sync it with --delete.
    wp_src="$src/dots/.config/wireplumber/wireplumber.conf.d"
    wp_dest="$TARGET_HOME/.config/wireplumber/wireplumber.conf.d"
    wp_changed=0
    if [[ -d "$wp_src" ]]; then
        echo "== WirePlumber ($wp_dest) =="
        if [[ $dry_run -eq 1 ]]; then
            for f in "$wp_src"/*; do
                [[ -f "$f" ]] && echo "       would write: wireplumber.conf.d/${f##*/}"
            done
        else
            mkdir -p "$wp_dest"
            local_ok=1
            for f in "$wp_src"/*; do
                [[ -f "$f" ]] || continue
                dest="$wp_dest/${f##*/}"
                # Restarting WirePlumber drops the Bluetooth link. Only do it
                # when the fragment really changed, so an ordinary sync leaves
                # a connected headset alone.
                if cmp -s "$f" "$dest"; then
                    echo "       unchanged: wireplumber.conf.d/${f##*/}"
                    continue
                fi
                install -Dm644 "$f" "$dest" || local_ok=0
                wp_changed=1
                echo "       wrote: wireplumber.conf.d/${f##*/}"
            done
            [[ $local_ok -eq 1 ]] || { echo "  !! WirePlumber fragment copy failed" >&2; fail=1; }
            if [[ $(id -u) -eq 0 ]]; then
                chown "$TARGET_USER:" "$wp_dest"/* 2>/dev/null || true
            fi
        fi
    fi

    # Fish history: copy only the managed conf.d file. The rest of
    # ~/.config/fish is the user's own (config.fish, custom conf.d), so
    # never rsync the whole fish tree. This is the same single file
    # install.sh force-installs after its --ignore-existing rsync; the
    # generated fzf-theme.opts needs no step here -- the fish wrapper
    # regenerates it lazily when the palette is newer.
    fish_src="$src/dots/.config/fish/conf.d/fzf-history.fish"
    fish_dest="$TARGET_HOME/.config/fish/conf.d/fzf-history.fish"
    if [[ -f "$fish_src" ]]; then
        echo "== fish history ($fish_dest) =="
        if [[ $dry_run -eq 1 ]]; then
            if cmp -s "$fish_src" "$fish_dest" 2>/dev/null; then
                echo "       unchanged: fish/conf.d/fzf-history.fish"
            else
                echo "       would write: fish/conf.d/fzf-history.fish"
            fi
        elif cmp -s "$fish_src" "$fish_dest"; then
            echo "       unchanged: fish/conf.d/fzf-history.fish"
        else
            mkdir -p "$(dirname "$fish_dest")"
            local_ok=1
            install -Dm644 "$fish_src" "$fish_dest" || local_ok=0
            [[ $local_ok -eq 1 ]] || { echo "  !! fish history copy failed" >&2; fail=1; }
            if [[ $(id -u) -eq 0 ]]; then
                chown "$TARGET_USER:" "$fish_dest" 2>/dev/null || true
            fi
            echo "       wrote: fish/conf.d/fzf-history.fish"
        fi
    fi

    # User edits win: put them back on top of the fresh deploy.
    restore_user_edits

    # User choices outrank system defaults: the layered user file must be
    # byte-identical to what it was before the deploy. Restore the saved copy
    # if any deploy step touched it. Migrations below are the only code that
    # may change it deliberately, so this check runs before them.
    if [[ -n "$user_config_backup" && -f "$user_config_backup" ]]; then
        if ! cmp -s "$user_config_backup" "$user_config_file"; then
            echo "!! user config changed during the deploy; restoring the saved copy" >&2
            if cp -p "$user_config_backup" "$user_config_file"; then
                # cp as root would leave the restored file root-owned and the
                # shell could no longer persist settings into it.
                [[ $(id -u) -eq 0 && "$TARGET_USER" != root ]] \
                    && chown "$TARGET_USER:" "$user_config_file" 2>/dev/null || true
                echo "   restored $user_config_file"
            else
                echo "  !! could not restore $user_config_file" >&2
                fail=1
            fi
        fi
        rm -f "$user_config_backup"
        user_config_backup=""
    fi

    # Declared user config changes only through a versioned migration.
    run_user_migrations || true

    # After both copies, so nothing a copy just brought in is left unpatched.
    if [[ $dry_run -eq 0 ]]; then
        deploy_patches
        python3 "$src/scripts/hyprland/patch-pip-size.py" "$hypr_dest/hyprland/rules.lua" || fail=1
    fi

    # After user edits are restored: these touch live-only Hyprland files.
    sync_session_restore
    sync_session_env || fail=1

    # Files restored from the user layer are expected to differ from the
    # checkout, so exclude them from the drift check (they were reported above).
    verify_user_qs_skip=()
    verify_user_hypr_skip=()
    for ns in quickshell hypr; do
        [[ -d "$user_layer/$ns" ]] || continue
        while IFS= read -r -d '' f; do
            rel="${f#"$user_layer/$ns"/}"
            if [[ "$ns" == "quickshell" ]]; then
                verify_user_qs_skip+=(--exclude="$(basename "$rel")")
            else
                verify_user_hypr_skip+=(--exclude="$(basename "$rel")")
            fi
        done < <(find "$user_layer/$ns" -type f -print0 2>/dev/null)
    done

    verify_tree "quickshell" "$src" "$qs_dest" \
        "${qs_diff_keep[@]}" ${qs_diff_skip[@]+"${qs_diff_skip[@]}"} \
        ${verify_user_qs_skip[@]+"${verify_user_qs_skip[@]}"}
    verify_patched
    if [[ -d "$src/dots/.config/hypr" ]]; then
        verify_tree "hyprland" "$src/dots/.config/hypr" "$hypr_dest" \
            "${hypr_diff_keep[@]}" \
            ${verify_user_hypr_skip[@]+"${verify_user_hypr_skip[@]}"}
    fi
    if [[ -d "$src/dots/.config/wireplumber" ]]; then
        if diff -rq "$src/dots/.config/wireplumber/wireplumber.conf.d" \
                "$TARGET_HOME/.config/wireplumber/wireplumber.conf.d" >/dev/null 2>&1; then
            echo "OK  WirePlumber config matches the checkout"
        else
            echo "!! WirePlumber config is NOT in sync" >&2
            fail=1
        fi
    fi
    if [[ -f "$src/dots/.config/fish/conf.d/fzf-history.fish" ]]; then
        if [[ -f "$TARGET_HOME/.config/fish/conf.d/fzf-history.fish" ]] \
           && cmp -s "$src/dots/.config/fish/conf.d/fzf-history.fish" \
                     "$TARGET_HOME/.config/fish/conf.d/fzf-history.fish"; then
            echo "OK  Fish history config matches the checkout"
        else
            echo "!! Fish history config is NOT in sync" >&2
            fail=1
        fi
    fi
else
    echo "== tree sync skipped (--keybinds-only) =="
fi

# Regenerate the live keybind Lua from the frozen catalog + user overlay. This
# runs after deploy/restore (so a restored user edit cannot shadow it) and in
# --keybinds-only mode too. install_keybind_defaults() is deliberately NOT
# called: the generated custom/keybinds.lua already carries every managed
# block, and the old injected-block path would duplicate them.
generate_keybind_lua

# Record the deployed state so the next run can tell a user edit from a
# project update. Written after generation so the manifest's baseline is the
# generated bytes. Skipped in --keybinds-only mode, which never deploys trees.
if [[ $dry_run -eq 0 && $keybinds_only -eq 0 ]]; then
    build_hash_cache
    write_manifest
fi

# A sync started as root leaves root-owned files behind (rsync temp files,
# cp -p restores, generated Lua written above). The shell then cannot write
# its own config, and user settings appear to drop or revert. Hand the
# deployed trees (and the layered user config) back to the target user.
if [[ $dry_run -eq 0 && $(id -u) -eq 0 && "$TARGET_USER" != root ]]; then
    chown -R "$TARGET_USER:" "$qs_dest" "$hypr_dest" 2>/dev/null || true
    [[ -d "$TARGET_HOME/.config/illogical-impulse" ]] \
        && chown -R "$TARGET_USER:" "$TARGET_HOME/.config/illogical-impulse" 2>/dev/null || true
    for unit in "$config_home/systemd/user/end4pc-keep-awake.service" \
                "$config_home/systemd/user/end4pc-lock-guard.service"; do
        [[ -e "$unit" ]] && chown "$TARGET_USER:" "$unit" 2>/dev/null || true
    done
fi

# Colour output is owned by the runtime, not by this sync -- say so rather than
# leaving the reader to wonder why a few files still differ.
echo "kept on the live side (by design):"
echo "  hyprland/colors.lua, hyprlock/colors.conf  -- regenerated from the wallpaper"
echo "  hyprland/shellOverrides/                   -- local gaps/blur tuning"
echo "  hypridle.conf                              -- generated from config.json by the shell"
echo "  custom/, monitors.lua, profiles/           -- live-only, never in the repo
  illogical-impulse/user-overrides.json      -- user choices, never in the repo"
echo "  ${#qs_rsync_skip[@]} scripts unchanged since install.sh patched them"

if [[ ${#root_owned_note[@]} -gt 0 ]]; then
    echo "not synced -- owned by another user (content is compared anyway):"
    printf '  %s\n' "${root_owned_note[@]}"
    echo "  To let this script update them in future:"
    echo "    sudo chown -R $TARGET_USER:$TARGET_USER \"$hypr_dest\" \"$qs_dest\""
fi

if [[ -f "$qs_dest/scripts/colors/switchwall.sh" ]] \
   && grep -q 'sddm-wallpaper-sync.sh' "$qs_dest/scripts/colors/switchwall.sh" \
   && [[ ! -f "$sddm_hook" ]]; then
    echo "note: scripts/colors/switchwall.sh calls $sddm_hook"
    echo "      but that file does not exist, so the greeter wallpaper sync is dead."
    echo "      Re-run ./install.sh (or drop the hook from switchwall.sh)."
fi

if [[ $dry_run -eq 1 ]]; then
    echo "-- dry run finished --"
    exit $fail
fi

# Greeter deployment is opt-in: syncing the desktop theme must not silently
# rewrite a system config. The helper merges the drop-in and never clobbers
# unrelated SDDM keys.
if [[ $do_sddm -eq 1 ]]; then
    echo "== SDDM greeter =="
    local_args=()
    [[ $reload_sddm -eq 1 ]] && local_args+=(--reload-sddm)
    env END4PC_SOURCE_DIR="$src" \
        END4PC_TARGET_HOME="$TARGET_HOME" \
        END4PC_TARGET_USER="$TARGET_USER" \
        "$src/scripts/sddm/deploy-theme.sh" "${local_args[@]}" \
        || { echo "  !! SDDM deployment failed" >&2; fail=1; }

    echo "== SDDM account watcher =="
    elevate=()
    [[ $(id -u) -ne 0 ]] && elevate=(sudo)
    if "${elevate[@]}" install -Dm755 "$src/scripts/sddm/refresh-sddm-users.sh" \
        /usr/local/bin/end4pc-sddm-users-refresh 2>/dev/null; then
        "${elevate[@]}" install -Dm644 "$src/systemd/system/end4pc-sddm-users.service" \
            /etc/systemd/system/end4pc-sddm-users.service 2>/dev/null
        "${elevate[@]}" install -Dm644 "$src/systemd/system/end4pc-sddm-users.path" \
            /etc/systemd/system/end4pc-sddm-users.path 2>/dev/null
        "${elevate[@]}" systemctl daemon-reload 2>/dev/null || true
        "${elevate[@]}" systemctl enable --now end4pc-sddm-users.path 2>/dev/null \
            || { echo "  !! could not enable end4pc-sddm-users.path" >&2; fail=1; }

    echo "== avatar apply helper =="
    if "${elevate[@]}" install -Dm755 "$src/scripts/profile/apply-avatar.sh" \
        /usr/local/bin/end4pc-apply-avatar 2>/dev/null; then
        sudoers_file="/etc/sudoers.d/end4pc-apply-avatar-${TARGET_USER}"
        if [[ ! -f "$sudoers_file" ]]; then
            printf '%s ALL=(ALL) NOPASSWD: /usr/local/bin/end4pc-apply-avatar\n' "$TARGET_USER" \
                | "${elevate[@]}" tee "$sudoers_file" >/dev/null
            "${elevate[@]}" chmod 440 "$sudoers_file"
        fi
    else
        echo "  !! could not install avatar apply helper (run with sudo)" >&2
        fail=1
    fi
    else
        echo "  !! could not install SDDM account watcher (run with sudo)" >&2
        fail=1
    fi
fi

# Credential helpers: Settings calls /usr/local/bin/end4pc-set-password and
# end4pc-set-pin via sudo, passing secrets on stdin (NOPASSWD only).
# Syncing QML without these system files
# leaves a stale/broken helper behind, so provision them here too (mirrors
# the avatar-helper block above and install.sh install_credential_helpers).
# Passwordless sudo unavailable => warn with the remedy, do not fail sync.
echo "== credential helpers =="
cred_elevate=()
have_cred_sudo=0
if [[ $(id -u) -eq 0 ]]; then
    have_cred_sudo=1
elif sudo -n true 2>/dev/null; then
    cred_elevate=(sudo)
    have_cred_sudo=1
fi
if [[ $have_cred_sudo -eq 1 ]]; then
    if "${cred_elevate[@]}" install -Dm755 "$src/scripts/tpm-pin/set-pin-helper.sh" \
        /usr/local/bin/end4pc-set-pin 2>/dev/null \
        && "${cred_elevate[@]}" install -Dm755 "$src/scripts/tpm-pin/set-password-helper.sh" \
            /usr/local/bin/end4pc-set-password 2>/dev/null \
        && "${cred_elevate[@]}" install -Dm755 "$src/scripts/tpm-pin/verify.sh" \
            /usr/local/bin/end4pc-tpm-pin 2>/dev/null; then
        if getent group tss >/dev/null 2>&1 \
            && ! id -nG "$TARGET_USER" 2>/dev/null | grep -qw tss; then
            if "${cred_elevate[@]}" usermod -aG tss "$TARGET_USER"; then
                echo "  added $TARGET_USER to group tss — log out/in for TPM PIN unlock"
            else
                echo "  !! could not add $TARGET_USER to tss" >&2
            fi
        fi
        # Legacy layout: parent 0700 root blocks the as-user verifier from
        # traversing to any seal; 0711 is execute-only (no listing).
        if [[ -d /etc/tpm2-pin ]]; then
            "${cred_elevate[@]}" chmod 711 /etc/tpm2-pin 2>/dev/null \
                || echo "  !! could not chmod 711 /etc/tpm2-pin for TPM PIN verifier traversal" >&2
        fi
        if [[ -f /etc/tpm2-pin/seal.pub && -f /etc/tpm2-pin/seal.priv ]]; then
            "${cred_elevate[@]}" chown "$TARGET_USER:" /etc/tpm2-pin/seal.pub /etc/tpm2-pin/seal.priv 2>/dev/null \
                || echo "  !! could not chown flat legacy TPM PIN seal for $TARGET_USER" >&2
            "${cred_elevate[@]}" chmod 0600 /etc/tpm2-pin/seal.pub /etc/tpm2-pin/seal.priv 2>/dev/null || true
        fi
        if [[ -e "/etc/tpm2-pin/$TARGET_USER" ]]; then
            "${cred_elevate[@]}" chown -R "$TARGET_USER:" "/etc/tpm2-pin/$TARGET_USER" 2>/dev/null \
                || echo "  !! could not chown legacy TPM PIN seal for $TARGET_USER" >&2
            "${cred_elevate[@]}" chmod 0700 "/etc/tpm2-pin/$TARGET_USER" 2>/dev/null || true
            "${cred_elevate[@]}" chmod 0600 "/etc/tpm2-pin/$TARGET_USER"/* 2>/dev/null || true
        fi
        cred_sudoers="/etc/sudoers.d/end4pc-credentials-${TARGET_USER}"
        cred_tmp="$(mktemp)"
        printf '%s ALL=(root) NOPASSWD: /usr/local/bin/end4pc-set-pin\n%s ALL=(root) NOPASSWD: /usr/local/bin/end4pc-set-password\n' \
            "$TARGET_USER" "$TARGET_USER" >"$cred_tmp"
        if "${cred_elevate[@]}" visudo -cf "$cred_tmp"; then
            if [[ -f "$cred_sudoers" ]]; then
                "${cred_elevate[@]}" cp -p "$cred_sudoers" \
                    "$cred_sudoers.bak.$(date +%Y%m%d%H%M%S)" 2>/dev/null || true
            fi
            "${cred_elevate[@]}" install -m440 "$cred_tmp" "$cred_sudoers" 2>/dev/null \
                || { echo "  !! could not install credential sudoers rule" >&2; fail=1; }
        else
            echo "  !! visudo rejected credential sudoers candidate — leaving $cred_sudoers untouched" >&2
            fail=1
        fi
        rm -f "$cred_tmp"
    else
        echo "  !! could not install credential helpers (run with sudo)" >&2
        fail=1
    fi
else
    echo "  !! credential helpers not provisioned: passwordless sudo unavailable" >&2
    echo "     Remedy: sudo ./sync.sh  (or sudo ./install.sh --target-user=$TARGET_USER)" >&2
    echo "     Until then Settings password/TPM PIN changes will fail." >&2
fi

if [[ $do_reload -eq 1 ]]; then
    # hyprctl also needs the live instance: a stale signature inherited from a
    # caller (TTY, sudo, old session) makes reload fail with "Couldn't connect".
    live_runtime_dir="/run/user/$(id -u "$TARGET_USER" 2>/dev/null || echo 0)"
    [[ -n "${XDG_RUNTIME_DIR:-}" && -d "$XDG_RUNTIME_DIR" ]] && live_runtime_dir="$XDG_RUNTIME_DIR"
    live_signature="$(XDG_RUNTIME_DIR="$live_runtime_dir" \
        bash "$qs_dest/scripts/hyprland/live-hypr-instance.sh" 2>/dev/null)" || live_signature=""
    live_display="${WAYLAND_DISPLAY:-}"
    if [[ -z "$live_display" || ! -S "$live_runtime_dir/$live_display" ]]; then
        live_display=""
        for sock in "$live_runtime_dir"/wayland-*; do
            [[ -S "$sock" ]] && { live_display="${sock##*/}"; break; }
        done
    fi
    hypr_env=("XDG_RUNTIME_DIR=$live_runtime_dir")
    [[ -n "$live_display" ]] && hypr_env+=("WAYLAND_DISPLAY=$live_display")
    [[ -n "$live_signature" ]] && hypr_env+=("HYPRLAND_INSTANCE_SIGNATURE=$live_signature")
    if command -v hyprctl >/dev/null 2>&1; then
        echo "== hyprctl reload =="
        env "${hypr_env[@]}" hyprctl reload >/dev/null 2>&1 || { echo "  !! reload failed" >&2; fail=1; }
        sleep 0.5
        ce=$(env "${hypr_env[@]}" hyprctl configerrors 2>&1)
        if [[ -n "${ce// /}" ]]; then
            echo "!! Hyprland reports config errors:" >&2
            printf '%s\n' "$ce" | sed 's/^/       /' >&2
            fail=1
        else
            echo "OK  hyprctl configerrors is empty"
        fi
    else
        echo "!! hyprctl not found; run \`hyprctl reload\` yourself" >&2
        fail=1
    fi

    # Hyprland reloading is not enough: the QML files are read by the running
    # shell. Reload it through IPC, never by killing the process.
    env END4PC_TARGET_HOME="$TARGET_HOME" \
        END4PC_TARGET_USER="$TARGET_USER" \
        "$src/scripts/hyprland/reload-shell.sh" \
        || { echo "  !! shell reload failed" >&2; fail=1; }
fi

# Apply the WirePlumber fragment now. This briefly interrupts Bluetooth
# audio; --no-audio-restart leaves it for the next login. An unchanged
# fragment needs no restart at all, which keeps sync off the BT link.
if [[ $audio_restart -eq 1 && ${wp_changed:-0} -eq 0 ]]; then
    echo "== WirePlumber restart skipped (fragment unchanged) =="
fi
if [[ $audio_restart -eq 1 && ${wp_changed:-0} -eq 1 \
      && -n "${wp_dest:-}" && -d "$wp_dest" ]]; then
    echo "== WirePlumber restart =="
    wp_prefix=()
    if [[ $(id -u) -eq 0 && "$TARGET_USER" != root ]] && command -v runuser >/dev/null 2>&1; then
        wp_uid=$(id -u "$TARGET_USER" 2>/dev/null || echo 0)
        wp_prefix=(runuser -u "$TARGET_USER" -- env "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$wp_uid/bus")
    fi
    # The restart can drop the Bluetooth link; reconnect what was connected.
    wp_connected=""
    if command -v bluetoothctl >/dev/null 2>&1; then
        wp_connected=$("${wp_prefix[@]}" bluetoothctl devices Connected 2>/dev/null | awk '/^Device /{print $2}' | tr '\n' ' ')
    fi
    if "${wp_prefix[@]}" systemctl --user restart wireplumber >/dev/null 2>&1; then
        echo "OK  WirePlumber restarted (Bluetooth software volume active)"
        if [[ -n "$wp_connected" ]]; then
            sleep 2
            for mac in $wp_connected; do
                "${wp_prefix[@]}" timeout 15 bluetoothctl connect "$mac" >/dev/null 2>&1 || true
            done
        fi
    else
        echo "!! could not restart WirePlumber; log out and back in to apply" >&2
        fail=1
    fi
fi

# Final status: the live shell is path-launched, so `qs -c end4-pC` cannot
# see it. Resolve the live compositor/session and address it by instance id.
if command -v qs >/dev/null 2>&1; then
    final_runtime="/run/user/$(id -u "$TARGET_USER" 2>/dev/null || echo 0)"
    [[ -n "${XDG_RUNTIME_DIR:-}" && -d "$XDG_RUNTIME_DIR" ]] && final_runtime="$XDG_RUNTIME_DIR"
    final_sig="$(XDG_RUNTIME_DIR="$final_runtime" \
        bash "$qs_dest/scripts/hyprland/live-hypr-instance.sh" 2>/dev/null)" || final_sig=""
    final_display="${WAYLAND_DISPLAY:-}"
    if [[ -z "$final_display" || ! -S "$final_runtime/$final_display" ]]; then
        final_display=""
        for sock in "$final_runtime"/wayland-*; do
            [[ -S "$sock" ]] && { final_display="${sock##*/}"; break; }
        done
    fi
    final_env=("XDG_RUNTIME_DIR=$final_runtime")
    [[ -n "$final_display" ]] && final_env+=("WAYLAND_DISPLAY=$final_display")
    [[ -n "$final_sig" ]] && final_env+=("HYPRLAND_INSTANCE_SIGNATURE=$final_sig")
    final_id="$(env "${final_env[@]}" \
        bash "$qs_dest/scripts/hyprland/live-shell-id.sh" "$qs_dest/shell.qml" 2>/dev/null)" || final_id=""
    if [[ -n "$final_id" ]] && env "${final_env[@]}" qs ipc --id "$final_id" show >/dev/null 2>&1; then
        echo "OK  quickshell is running (instance $final_id)"
    elif [[ $fail -eq 0 ]]; then
        echo "note: quickshell is not running (QML is picked up on next start)"
    fi
fi

if [[ $fail -eq 0 ]]; then
    echo "sync complete"
else
    echo "sync finished with problems -- see above" >&2
fi
exit $fail
