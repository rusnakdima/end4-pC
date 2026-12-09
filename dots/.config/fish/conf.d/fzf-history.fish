# end4-pC Material You history block for fish/kitty.
#
# Ctrl+R -> fzf history browser, themed from the wallpaper palette.
# Ctrl+T -> file search, Alt+C -> cd, with the same colours.
# Without fzf nothing is rebound: fish keeps whatever Ctrl+R it already had.

set -g __end4pc_fzf_state "$HOME/.local/state/quickshell/user/generated"
if test -n "$XDG_STATE_HOME"
    set -g __end4pc_fzf_state "$XDG_STATE_HOME/quickshell/user/generated"
end
set -g __end4pc_fzf_palette "$__end4pc_fzf_state/colors.json"
set -g __end4pc_fzf_opts "$__end4pc_fzf_state/fzf-theme.opts"
set -g __end4pc_fzf_generator "$HOME/.config/quickshell/end4-pC/scripts/colors/fzf-theme.py"

# Used until the first palette-derived option file exists.
set -g __end4pc_fzf_common "--color=bg:#1b1b1f,fg:#e3e1e5,list-fg:#e3e1e5,bg+:#31303e,fg+:#c9c2ff,hl:#c9c2ff,hl+:#c9c2ff,pointer:#c9c2ff,prompt:#c9c2ff,spinner:#c9c2ff,query:#c9c2ff,border:#77737e,preview-border:#77737e,separator:#77737e,scrollbar:#77737e,preview-bg:#26252d,header-bg:#26252d,header:#c7c4cf,info:#c7c4cf,marker:#b4b4c0 --border rounded --height 55% --layout reverse --padding 1,2 --margin 3% --info inline"

function __end4pc_fzf_refresh
    if test -f "$__end4pc_fzf_palette"; and test -f "$__end4pc_fzf_generator"
        if test ! -f "$__end4pc_fzf_opts"; or test "$__end4pc_fzf_palette" -nt "$__end4pc_fzf_opts"
            python3 "$__end4pc_fzf_generator" "$__end4pc_fzf_opts" "$__end4pc_fzf_palette" >/dev/null 2>&1
        end
    end
    if test -r "$__end4pc_fzf_opts"
        set -g __end4pc_fzf_common (cat "$__end4pc_fzf_opts")
    end
end

if command -q fzf
    fzf --fish | source
    __end4pc_fzf_refresh

    set -gx FZF_CTRL_T_OPTS $__end4pc_fzf_common
    set -gx FZF_ALT_C_OPTS $__end4pc_fzf_common

    function __end4pc_fzf_history
        __end4pc_fzf_refresh
        set -gx FZF_CTRL_R_OPTS $__end4pc_fzf_common --border-label=HISTORY --prompt=⌕
        fzf-history-widget
    end

    function __end4pc_fzf_file
        __end4pc_fzf_refresh
        set -gx FZF_CTRL_T_OPTS $__end4pc_fzf_common
        fzf-file-widget
    end

    function __end4pc_fzf_cd
        __end4pc_fzf_refresh
        set -gx FZF_ALT_C_OPTS $__end4pc_fzf_common
        fzf-cd-widget
    end

    bind \cr __end4pc_fzf_history
    bind -M insert \cr __end4pc_fzf_history
    if not set -q FZF_CTRL_T_COMMAND; or test -n "$FZF_CTRL_T_COMMAND"
        bind \ct __end4pc_fzf_file
        bind -M insert \ct __end4pc_fzf_file
    end
    if not set -q FZF_ALT_C_COMMAND; or test -n "$FZF_ALT_C_COMMAND"
        bind \ec __end4pc_fzf_cd
        bind -M insert \ec __end4pc_fzf_cd
    end

    # Some systems ship /usr/share/fish/vendor_conf.d/fzf.fish, which is
    # sourced AFTER user conf.d and rebinds \cr to its own function. Override
    # that function too, so the Material You picker wins whichever binding
    # ends up installed.
    function _fzf_search_history --description 'end4-pC themed history search'
        __end4pc_fzf_history
    end
end
