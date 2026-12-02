# end4-pC control center -- short commands for the interactive TUIs.
# Deployed by install.sh into ~/.config/fish/conf.d/end4pc-tui.fish.
# All of them delegate to the single end4pc-ctl launcher in ~/.local/bin.

function end4pc --description 'end4-pC control center (interactive)'
    command end4pc-ctl $argv
end

function vnc --description 'end4-pC VNC service and configurator TUI'
    command end4pc-ctl vnc $argv
end

function wifi --description 'end4-pC Wi-Fi TUI (scan, connect, forget)'
    command end4pc-ctl wifi $argv
end

function bt --description 'end4-pC Bluetooth TUI (power, scan, pair, connect)'
    command end4pc-ctl bt $argv
end

function ap --description 'end4-pC hotspot / AP TUI'
    command end4pc-ctl ap $argv
end

# AP actions are separate commands: starting reuses the saved config,
# editing changes it without touching the running hotspot.
function ap-start --description 'Start AP with the saved config (no prompts)'
    command end4pc-ctl ap-start $argv
end

function ap-stop --description 'Stop the AP'
    command end4pc-ctl ap-stop $argv
end

function ap-status --description 'Show AP status only'
    command end4pc-ctl ap-status $argv
end

function ap-edit --description 'Edit saved AP SSID / passphrase / channel'
    command end4pc-ctl ap-edit $argv
end

function end4pc-sys --description 'end4-pC system quick actions TUI'
    command end4pc-ctl sys $argv
end

function end4pc-status --description 'Quick status of VNC, Wi-Fi, Bluetooth and AP'
    command end4pc-ctl status $argv
end

function end4pc-help --description 'List every end4pc-ctl command and shortcut'
    command end4pc-ctl help $argv
end

# Fast sync: push AI/task changes into the live shell config in ~0.3s.
function end4pc-sync --description 'Fast sync AI/task changes into the live config'
    command end4pc-ctl sync $argv
end

function end4pc-sync-check --description 'Show the files fast sync would change'
    command end4pc-ctl sync-check $argv
end

function end4pc-sync-reload --description 'Fast sync and reload the shell'
    command end4pc-ctl sync-reload $argv
end

function end4pc-speed --description 'Measure end4-pC script execution speed'
    command end4pc-ctl speed $argv
end

# A shell started from an old terminal inherits a stale HYPRLAND_INSTANCE_SIGNATURE
# and loses IPC, shortcuts and workspace data. Resolve the live instance before
# launching the end4-pC config; other configs are passed through untouched.
function qs --description 'Launch Quickshell with the live Hyprland instance'
    set -l end4pc 0
    for arg in $argv
        if test "$arg" = end4-pC
            set end4pc 1
        end
    end
    if test $end4pc -eq 1
        set -l resolver "$HOME/.config/quickshell/end4-pC/scripts/hyprland/live-hypr-instance.sh"
        if test -x "$resolver"
            set -l sig ($resolver)
            if test -n "$sig"
                set -lx HYPRLAND_INSTANCE_SIGNATURE "$sig"
            end
        end
    end
    command qs $argv
end
