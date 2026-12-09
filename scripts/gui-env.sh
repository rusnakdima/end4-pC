# Source this before launching X11 clients (TigerVNC's vncviewer, Remmina,
# xfreerdp, Discord, ...) when the calling shell did not inherit a usable
# DISPLAY/XAUTHORITY. Xwayland's display number can change between sessions,
# so prefer the live X socket owned by the current user instead of assuming a
# fixed number. A stale inherited DISPLAY must be replaced rather than trusted,
# or X11 apps fail with "Missing X server or $DISPLAY".
_gui_me=$(id -un)
_gui_runtime="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

_gui_wayland_sock=""
for _gui_wsock in "$_gui_runtime"/wayland-*; do
    [ -S "$_gui_wsock" ] || continue
    [ "$(stat -c %U "$_gui_wsock" 2>/dev/null || true)" = "$_gui_me" ] || continue
    if [ -z "$_gui_wayland_sock" ] || [ "$_gui_wsock" -nt "$_gui_wayland_sock" ]; then
        _gui_wayland_sock="$_gui_wsock"
    fi
done
case "${WAYLAND_DISPLAY:-}" in
    /*) ;; # absolute socket path — leave it alone
    *)
        if [ -n "$_gui_wayland_sock" ] &&
           { [ -z "${WAYLAND_DISPLAY:-}" ] || [ ! -S "$_gui_runtime/$WAYLAND_DISPLAY" ]; }; then
            WAYLAND_DISPLAY="${_gui_wayland_sock##*/}"
            export WAYLAND_DISPLAY
        fi
        ;;
esac

_gui_display=""
for _gui_sock in /tmp/.X11-unix/X[0-9]*; do
    [ -S "$_gui_sock" ] || continue
    [ "$(stat -c %U "$_gui_sock" 2>/dev/null || true)" = "$_gui_me" ] || continue
    _gui_display=":${_gui_sock##*/X}"
    break
done

# A stale Xvfb from a render test is live and user-owned too. Ask Xwayland
# itself for its DISPLAY instead of scanning every socket with fuser (that
# scan costs seconds on a machine with many leftover Xvfb displays).
_gui_xwayland_display=""
_gui_xwayland_xauth=""
for _gui_pid in $(pgrep -x Xwayland 2>/dev/null); do
    [ "$(stat -c %U "/proc/$_gui_pid" 2>/dev/null || true)" = "$_gui_me" ] || continue
    [ -r "/proc/$_gui_pid/environ" ] || continue
    _gui_xwayland_env=$(tr '\0' '\n' < "/proc/$_gui_pid/environ" 2>/dev/null)
    _gui_dispenv=$(printf '%s\n' "$_gui_xwayland_env" | grep '^DISPLAY=' | head -1)
    _gui_num="${_gui_dispenv#DISPLAY=}"
    case "$_gui_num" in
        :[0-9]*)
            [ -S "/tmp/.X11-unix/X${_gui_num#:}" ] || continue
            _gui_xwayland_display="$_gui_num"
            _gui_authenv=$(printf '%s\n' "$_gui_xwayland_env" | grep '^XAUTHORITY=' | head -1)
            _gui_xwayland_xauth="${_gui_authenv#XAUTHORITY=}"
            break
            ;;
    esac
done
[ -z "$_gui_xwayland_display" ] || _gui_display="$_gui_xwayland_display"
# No :1 fallback: if no live X socket exists, leave DISPLAY unset so clients
# fail fast instead of hanging on a dead display.

_gui_current="${DISPLAY:-}"
case "$_gui_current" in
    :*|unix:*)
        _gui_num="${_gui_current#unix:}"
        _gui_num="${_gui_num%%.*}"
        _gui_num="${_gui_num#:}"
        _gui_sock="/tmp/.X11-unix/X${_gui_num}"
        if [ -n "$_gui_xwayland_display" ]; then
            # A stale Xvfb inherited from the shell is live and user-owned, so
            # the socket check alone is not enough. Follow Xwayland instead.
            if [ ":${_gui_num}" != "$_gui_xwayland_display" ]; then
                DISPLAY="$_gui_xwayland_display"
                export DISPLAY
            fi
        elif [ -S "$_gui_sock" ] &&
             [ "$(stat -c %U "$_gui_sock" 2>/dev/null || true)" = "$_gui_me" ]; then
            : # inherited local DISPLAY points at a live socket owned by this user
        else
            if [ -n "$_gui_display" ]; then
                DISPLAY="$_gui_display"
                export DISPLAY
            else
                unset DISPLAY
            fi
        fi
        ;;
    "")
        if [ -n "$_gui_display" ]; then
            DISPLAY="$_gui_display"
            export DISPLAY
        fi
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

# Prefer the cookie file the live Xwayland actually uses. An inherited cookie
# from an older X generation yields "Invalid MIT-MAGIC-COOKIE-1 key" on X
# servers that do enforce auth. Remote displays keep their own cookie.
if [ -n "$_gui_xwayland_xauth" ] && [ -r "$_gui_xwayland_xauth" ]; then
    case "${DISPLAY:-}" in
        :[0-9]*|unix/:*)
            XAUTHORITY="$_gui_xwayland_xauth"
            export XAUTHORITY
            ;;
    esac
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

unset _gui_me _gui_sock _gui_wsock _gui_display _gui_xwayland_display \
    _gui_xwayland_xauth _gui_xwayland_env _gui_dispenv _gui_authenv \
    _gui_wayland_sock _gui_runtime _gui_current _gui_num _gui_bus _gui_pid
