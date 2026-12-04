# Source this before launching X11 clients (TigerVNC's vncviewer, Remmina,
# xfreerdp, Discord, ...) when the calling shell did not inherit a usable
# DISPLAY/XAUTHORITY. Hyprland's Xwayland is :1 in this session; prefer the
# X socket owned by the current user and fall back to :1. A stale inherited
# DISPLAY (for example :0 from an earlier greeter) must be replaced rather
# than trusted, or X11 apps fail with "Missing X server or $DISPLAY".
_gui_me=$(id -un)
_gui_display=""
for _gui_sock in /tmp/.X11-unix/X[0-9]*; do
    [ -S "$_gui_sock" ] || continue
    case "$_gui_sock" in *_ ) continue ;; esac
    [ "$(stat -c %U "$_gui_sock" 2>/dev/null || true)" = "$_gui_me" ] || continue
    _gui_display=":${_gui_sock##*/X}"
    break
done
[ -n "$_gui_display" ] || _gui_display=:1

_gui_current="${DISPLAY:-}"
case "$_gui_current" in
    :*|unix:*)
        _gui_num="${_gui_current#unix:}"
        _gui_num="${_gui_num%%.*}"
        _gui_num="${_gui_num#:}"
        _gui_sock="/tmp/.X11-unix/X${_gui_num}"
        if [ -S "$_gui_sock" ] &&
           [ "$(stat -c %U "$_gui_sock" 2>/dev/null || true)" = "$_gui_me" ]; then
            : # inherited local DISPLAY points at a live socket owned by this user
        else
            DISPLAY="$_gui_display"
            export DISPLAY
        fi
        ;;
    "")
        DISPLAY="$_gui_display"
        export DISPLAY
        ;;
    *)
        : # host-qualified DISPLAY (remote X server) — leave it alone
        ;;
esac

if [ -z "${XAUTHORITY:-}" ]; then
    if [ -r /home/dmitriy/.Xauthority ]; then
        XAUTHORITY=/home/dmitriy/.Xauthority
        export XAUTHORITY
    elif [ -r "${HOME:-}/.Xauthority" ]; then
        XAUTHORITY="${HOME}/.Xauthority"
        export XAUTHORITY
    fi
fi

# Electron apps also need a valid session bus address; an inherited or
# malformed value shows up as "Could not parse server address".
_gui_bus="${DBUS_SESSION_BUS_ADDRESS:-}"
case "$_gui_bus" in
    unix:abstract=*) ;;
    unix:path=*) [ -S "${_gui_bus#unix:path=}" ] || _gui_bus="" ;;
    *) _gui_bus="" ;;
esac
if [ -z "$_gui_bus" ]; then
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus"
    export DBUS_SESSION_BUS_ADDRESS
fi

unset _gui_me _gui_sock _gui_display _gui_current _gui_num _gui_bus
