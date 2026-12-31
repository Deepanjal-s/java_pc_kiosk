#!/bin/bash
# The watchdog, run by the system. Starts the kiosk in every signed-in desktop that has none. No calls to the server.
# The kiosk runs as the student, but it is a service of the system. So the student cannot stop it through their own services.
T=/opt/workshop-kiosk; U=workshop-kiosk-desktop
running() { for p in $(pgrep -u "$1" -x java); do [[ $(readlink "/proc/$p/exe") == "$T/runtime/bin/java" ]] && return 0; done; return 1; }
screen='^(DISPLAY|XAUTHORITY|WAYLAND_DISPLAY|XDG_SESSION_TYPE|XDG_CURRENT_DESKTOP)='
while sleep 5; do
    desktops=' '
    for session in $(loginctl list-sessions --no-legend | awk '{print $1}'); do
        unset User Name Type Class State
        while IFS='=' read -r key value; do case $key in User|Name|Type|Class|State) declare "$key=$value";; esac; done < <(loginctl show-session "$session" 2>/dev/null)
        [[ $Class == user && $Type =~ ^(x11|wayland)$ && $User -ge 1000 && $User -ne 65534 ]] || continue
        [[ $State == closing ]] || desktops+="$User "
        [[ $State == active ]] || continue
        running "$User" && continue
        bus=(XDG_RUNTIME_DIR="/run/user/$User" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$User/bus")
        # The desktop tells the account's own manager which screen it has. If that does not answer, a program on the screen tells it.
        mapfile -t found < <(timeout 5 runuser -u "$Name" -- env "${bus[@]}" systemctl --user show-environment 2>/dev/null | grep -E "$screen")
        if [[ " ${found[*]}" != *" DISPLAY="* ]]; then
            for p in $(pgrep -u "$User"); do
                mapfile -t found < <(tr '\0' '\n' < "/proc/$p/environ" 2>/dev/null | grep -E "$screen")
                [[ " ${found[*]}" == *" DISPLAY="* ]] && break; found=()
            done
        fi
        [[ ${#found[@]} -gt 0 ]] || continue   # the desktop is still starting
        systemd-run --quiet --collect --unit="$U-$User" --uid="$Name" "${bus[@]/#/--setenv=}" "${found[@]/#/--setenv=}" "$T/start.sh" || echo "Could not start the kiosk for session $session."
    done
    # After a sign-out the kiosk of that account ends too.
    for unit in $(systemctl list-units --plain --no-legend "$U-*" | awk '{print $1}'); do
        user=${unit#"$U"-}; [[ $desktops == *" ${user%.service} "* ]] || systemctl stop "$unit"
    done
done
