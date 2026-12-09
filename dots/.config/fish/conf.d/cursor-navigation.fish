# end4-pC cursor navigation (fish inside kitty).
#
# Alt+Left/Right  -> one path component at a time. Fish's path-component logic
#                   applies on its own: inside a path it steps between '/'
#                   components, elsewhere it steps by word.
# Ctrl+Left/Right -> one whitespace-delimited word at a time.
# Shift+Left/Right -> one full command segment (fish token) at a time, so a
#                    whole quoted argument or a whole path is one unit.
#
# kitty sends CSI 1;3 {C,D} for Alt+arrows, CSI 1;5 {C,D} for Ctrl+arrows and
# CSI 1;2 {C,D} for Shift+arrows in its default (legacy) keyboard mode.

bind \e\[1\;3D backward-path-component
bind \e\[1\;3C forward-path-component
bind \e\[1\;5D backward-bigword
bind \e\[1\;5C forward-bigword
bind \e\[1\;2D backward-token
bind \e\[1\;2C forward-token
