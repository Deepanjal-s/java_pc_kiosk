#!/bin/bash
# The watchdog, run by the system. Starts the kiosk in every signed-in desktop that has none. No calls to the server.
T=/opt/workshop-kiosk
as() { runuser -u "$1" -- env XDG_RUNTIME_DIR="/run/user/$2" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$2/bus" "${@:3}"; }
running() { for p in $(pgrep -u "$1" -x java); do [[ $(readlink "/proc/$p/exe") == "$T/runtime/bin/java" ]] && return 0; done; return 1; }
while sleep 5; do
    for session in $(loginctl list-sessions --no-legend | awk '{print $1}'); do
        unset User Name Type Class State
        while IFS='=' read -r key value; do case $key in User|Name|Type|Class|State) declare "$key=$value";; esac; done < <(loginctl show-session "$session" 2>/dev/null)
        [[ $Class == user && $State == active && $Type =~ ^(x11|wayland)$ && $User -ge 1000 && $User -ne 65534 ]] || continue
        running "$User" && continue
        # A student can stop their own services. The system starts them again.
        systemctl is-active --quiet "user@$User" || systemctl start "user@$User"
        # The desktop hands its display to the account's own manager. If not, a program of the account tells it.
        extra=()
        if ! as "$Name" "$User" systemctl --user show-environment 2>/dev/null | grep -q '^DISPLAY='; then
            for p in $(pgrep -u "$User"); do
                mapfile -t extra < <(tr '\0' '\n' < "/proc/$p/environ" 2>/dev/null | grep -E '^(DISPLAY|XAUTHORITY|WAYLAND_DISPLAY|XDG_SESSION_TYPE)=' | sed 's/^/--setenv=/')
                [[ ${extra[*]} == *--setenv=DISPLAY=* ]] && break; extra=()
            done
            [[ ${#extra[@]} -gt 0 ]] || continue   # the desktop is still starting
        fi
        as "$Name" "$User" systemd-run --user --quiet --collect "${extra[@]}" "$T/start.sh" || echo "Could not start the kiosk for session $session."
    done
done
