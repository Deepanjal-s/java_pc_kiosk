#!/bin/bash
# The watchdog, run by the system. Writes down who is at the screen, for the kiosk's service, and keeps that service running.
# Starts the kiosk's session program in every signed-in desktop that has none. No calls to the server.
# The session program runs as the student, but it is a service of the system. So the student cannot stop it through their own services.
T=/opt/workshop-kiosk; U=workshop-kiosk-desktop; AGENT=workshop-kiosk-agent; R=/run/workshop-kiosk; declare -A tries
owner() { stat -c %u "/proc/$1" 2>/dev/null; }
# The session programs. The service is the same Java program, but of root, and is left alone.
kiosks() { for p in $(pgrep "$@" -x java); do if [[ $(readlink "/proc/$p/exe") == "$T/runtime/bin/java" && $(owner "$p") != 0 ]]; then echo "$p"; fi; done; }
# A paused kiosk goes on.
running() { local p found=1; for p in $(kiosks -u "$1"); do found=0; if grep -q '^State:[[:space:]]*[Tt]' "/proc/$p/status" 2>/dev/null; then kill -CONT "$p"; fi; done; return $found; }
screen='^(DISPLAY|XAUTHORITY|WAYLAND_DISPLAY|XDG_SESSION_TYPE|XDG_CURRENT_DESKTOP)='
# Only a screen that is really there counts.
there() { local d; d=$(printf '%s\n' "${found[@]}" | sed -n 's/^DISPLAY=[^:]*:\([0-9]*\).*/\1/p'); [[ $d && -S /tmp/.X11-unix/X$d ]]; }
from_manager() { mapfile -t found < <(timeout 5 runuser -u "$Name" -- env "${bus[@]}" systemctl --user show-environment 2>/dev/null | grep -E "$screen"); there; }
from_programs() { local p; for p in $(pgrep -u "$User"); do mapfile -t found < <(tr '\0' '\n' < "/proc/$p/environ" 2>/dev/null | grep -E "$screen"); if there; then return 0; fi; done; return 1; }
install -d -m 755 "$R"
while sleep 5; do
    systemctl is-active -q $AGENT || systemctl start --no-block $AGENT
    # The service needs this port. A program of a student that sits on it, for example since before the service started, has to go.
    for p in $(ss -Hltnp 'sport = :48731' | grep -o 'pid=[0-9]*' | cut -d= -f2 | sort -u); do [[ $(owner "$p") == 0 ]] || kill -9 "$p" 2>/dev/null; done
    # Without an answer nothing is known about the screen, so nothing changes.
    list=$(loginctl list-sessions --no-legend) || continue
    desktops=' ' screens=() at='' at_seat=''
    for session in $(awk '{print $1}' <<< "$list"); do
        unset User Name Type Class State Seat
        while IFS='=' read -r key value; do case $key in User|Name|Type|Class|State|Seat) declare "$key=$value";; esac; done < <(loginctl show-session "$session" 2>/dev/null)
        [[ $Class == user && $State == active && $User -ge 1000 && $User -ne 65534 ]] || continue
        # A desktop can also be started by hand from a text screen. And a student can give their own session another type.
        [[ $Type =~ ^(x11|wayland)$ ]] || pgrep -u "$User" -x 'Xorg|Xwayland|gnome-shell' >/dev/null || continue
        desktops+="$User "; [[ $Type =~ ^(x11|wayland)$ ]] || Type=-; screens+=("$session $User $Name $Type")
        # A sign-in over the network has no seat and is always active. The one with the seat is at the screen.
        if [[ ! $at || $Seat && ! $at_seat ]]; then at="$session $User $Name" at_seat=$Seat; fi
    done
    # First of all the file, so that a slow desktop cannot hold it up. Moved, so that nobody reads half a line.
    { [[ ! $at ]] || echo "$at"; } > "$R/at-screen.new" && chmod 644 "$R/at-screen.new" && mv -f "$R/at-screen.new" "$R/at-screen"
    for screen_of in "${screens[@]}"; do
        read -r session User Name kind <<< "$screen_of"
        if running "$User"; then tries[$User]=0; continue; fi
        bus=(XDG_RUNTIME_DIR="/run/user/$User" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$User/bus"); found=()
        # The desktop tells the account's own manager which screen it has. If a start with that did not last, a program on the screen tells it.
        tries[$User]=$((${tries[$User]:-0} + 1))
        if ((tries[$User] % 2)); then from_manager || from_programs || continue; else from_programs || from_manager || continue; fi
        # The system knows which kind of desktop this is. A program left over from an earlier sign-in can say something old.
        if [[ $kind != - ]]; then mapfile -t found < <(printf '%s\n' "${found[@]}" | grep -vE "^XDG_SESSION_TYPE=$([[ $kind == x11 ]] && echo '|^WAYLAND_DISPLAY=')"; echo "XDG_SESSION_TYPE=$kind"); fi
        systemd-run --quiet --collect --unit="$U-$User" --uid="$Name" "${bus[@]/#/--setenv=}" "${found[@]/#/--setenv=}" "$T/start.sh" || echo "Could not start the kiosk for session $session."
    done
    # The session program of an account that is not on the screen ends: after a sign-out, and when somebody else uses the PC.
    for p in $(kiosks); do [[ $desktops == *" $(owner "$p") "* ]] || kill "$p" 2>/dev/null; done
done
