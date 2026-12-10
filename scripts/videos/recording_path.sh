#!/usr/bin/env bash
#
# Resolve the configured recording directory.
#
# The layered config stores machine-dependent defaults as @runtime: markers.
# They are resolved by the QML shell, but this script (and anything else that
# reads the merged JSON) must resolve them too: using the marker literally
# created a relative directory such as ./@runtime:Directories.videos and the
# recording never appeared in the user's Videos folder.

resolve_recording_dir() {
    local path="${1:-}"
    local videos

    case "$path" in
        ""|"null"|"@runtime:Directories.videos/Screencasts")
            # xdg-user-dir falls back to $HOME when no user-dirs file exists,
            # while the QML default is $HOME/Videos/Screencasts.
            videos="$(xdg-user-dir VIDEOS 2>/dev/null || true)"
            if [[ -z "$videos" || "$videos" == "$HOME" ]]; then
                videos="$HOME/Videos"
            fi
            path="$videos/Screencasts"
            ;;
        "@runtime:Directories.videos")
            # Legacy marker from before the Screencasts default.
            videos="$(xdg-user-dir VIDEOS 2>/dev/null || true)"
            if [[ -z "$videos" || "$videos" == "$HOME" ]]; then
                videos="$HOME/Videos"
            fi
            path="$videos"
            ;;
        "@runtime:"*)
            path="$HOME/Videos/Screencasts"
            ;;
    esac

    case "$path" in
        "~") path="$HOME" ;;
        "~/"*) path="$HOME/${path#\~/}" ;;
    esac

    [[ "$path" == /* ]] || path="$HOME/$path"
    printf '%s\n' "$path"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    resolve_recording_dir "$@"
fi
