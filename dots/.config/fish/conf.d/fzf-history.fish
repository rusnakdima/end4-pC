# end4-pC Material You history block for fish/kitty.
#
# Ctrl+R -> fzf history browser, themed from the wallpaper palette, with a
# short traditional timestamp (12 Dec 20:11) beside each command. The feed
# carries only that timestamp and the command -- never an epoch value.
# Alt+T toggles timestamp+command / command-only; Shift+Del deletes.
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

    # Own copies of fzf's two tiny internal helpers, so the history picker
    # below does not depend on upstream private function names: height
    # floor and ctrl-z ignore, then opts file, then $FZF_DEFAULT_OPTS.
    function __end4pc_fzf_defaults
        test -n "$FZF_TMUX_HEIGHT"; or set -l FZF_TMUX_HEIGHT 40%
        string join ' ' -- \
          "--height $FZF_TMUX_HEIGHT --min-height=20+ --bind=ctrl-z:ignore" $argv[1] \
          (test -r "$FZF_DEFAULT_OPTS_FILE"; and string join -- ' ' <$FZF_DEFAULT_OPTS_FILE) \
          $FZF_DEFAULT_OPTS $argv[2..]
    end

    function __end4pc_fzf_cmd
        test -n "$FZF_TMUX_HEIGHT"; or set -l FZF_TMUX_HEIGHT 40%
        if test -n "$FZF_TMUX_OPTS"
            echo "fzf-tmux $FZF_TMUX_OPTS -- "
        else if test "$FZF_TMUX" = "1"
            echo "fzf-tmux -d$FZF_TMUX_HEIGHT -- "
        else
            echo "fzf"
        end
    end

    # Own history picker, adapted from fzf's fish widget for a two-field
    # feed: field 1 is the short traditional time, field 2.. the command.
    function __end4pc_fzf_history
        __end4pc_fzf_refresh
        set -gx FZF_CTRL_R_OPTS $__end4pc_fzf_common --border-label=HISTORY --prompt=⌕

        set -l -- command_line (commandline)
        set -l -- current_line (commandline -L)
        set -l -- total_lines (count $command_line)
        set -l -- fzf_query (string escape -- $command_line[$current_line])

        set -lx -- FZF_DEFAULT_COMMAND "builtin history -z --show-time=(set_color $fish_color_comment 2>/dev/null; or set_color normal)\"%d %b %H:%M%t\"(set_color normal)"

        # Enable syntax highlighting colors on fish v4.3.3 and newer
        if string match -qr -- '^\\d\\d+|^4\\.[4-9]|^4\\.3\\.[3-9]' $version
            set -a -- FZF_DEFAULT_COMMAND "--color=always"
        end

        set -lx -- FZF_DEFAULT_OPTS (__end4pc_fzf_defaults '' \
          '--with-nth=1.. --nth=1.. --scheme=history --multi --no-multi-line' \
          '--no-wrap --wrap-sign="\t\t\t↳ " --preview-wrap-sign="↳ "' \
          '--bind="alt-enter:become(set -g fzf_temp {+sf2..}; string join0 -- (string split0 -- <$fzf_temp | fish_indent -i); unlink $fzf_temp &>/dev/null)"' \
          '--bind="alt-t:change-with-nth(1..|2..)"' \
          "--bind='shift-delete:execute-silent(eval builtin history delete -Ce -- (string escape -n -- (string split0 -- <{+sf2..})))+reload($FZF_DEFAULT_COMMAND)'" \
          "--bind=ctrl-r:toggle-sort,alt-r:toggle-raw --highlight-line $FZF_CTRL_R_OPTS" \
          '--accept-nth=2.. --delimiter="\t" --tabstop=4 --ansi --read0 --print0 --with-shell="'(status fish-path)' -c"')

        # Add dynamic preview options if preview command isn't already set by user
        if string match -qvr -- '--preview[= ]' "$FZF_DEFAULT_OPTS"
            # Prepend the options to allow user overrides
            set -p -- FZF_DEFAULT_OPTS \
              '--bind="focus,multi,resize:bg-transform:if test \\"$FZF_COLUMNS\\" -gt 100 -a \\( \\"$FZF_SELECT_COUNT\\" -gt 0 -o \\( -z \\"$FZF_WRAP\\" -a (string join0 -- <{f2..} | string length) -gt (math $FZF_COLUMNS - (switch $FZF_WITH_NTH; case 1..; echo 16; case 2..; echo 1; end)) \\) -o (string split0 -- <{sf2..} | fish_indent | count) -gt 1 \\); echo show-preview; else; echo hide-preview; end"' \
              '--preview="test \\"$FZF_SELECT_COUNT\\" -gt 0; and string split0 -- <{+sf2..} | fish_indent (string match -q -- 3.\\* $version; or echo -- --only-indent) --ansi; and echo -n \\n; string collect -- \\#\\ {1} (string split0 -- <{sf2..}) | fish_indent --ansi"' \
              '--preview-window="right,50%,wrap-word,follow,info,hidden"'
        end

        set -lx FZF_DEFAULT_OPTS_FILE

        # Merge history from other sessions before searching
        test -z "$fish_private_mode"; and builtin history merge

        if set -l result (eval $FZF_DEFAULT_COMMAND \| (__end4pc_fzf_cmd) --query=$fzf_query | string split0)
            if test "$total_lines" -eq 1
                commandline -- $result
            else
                set -l a (math $current_line - 1)
                set -l b (math $current_line + 1)
                commandline -- $command_line[1..$a] $result
                commandline -a -- '' $command_line[$b..-1]
            end
        end

        commandline -f repaint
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
