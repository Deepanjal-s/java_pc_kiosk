#!/bin/bash
# The watchdog, run by the system. Starts the kiosk in every signed-in desktop that has none. No calls to the server.
# The kiosk runs as the student, but it is a service of the system. So the student cannot stop it through their own services.
T=/opt/workshop-kiosk; U=workshop-kiosk-desktop; declare -A tries
kiosks() { for p in $(pgrep "$@" -x java); do if [[ $(readlink "/proc/$p/exe") == "$T/runtime/bin/java" ]]; then echo "$p"; fi; done; }
# A paused kiosk goes on.
running() { local p found=1; for p in $(kiosks -u "$1"); do found=0; if grep -q '^State:[[:space:]]*[Tt]' "/proc/$p/status" 2>/dev/null; then kill -CONT "$p"; fi; done; return $found; }
screen='^(DISPLAY|XAUTHORITY|WAYLAND_DISPLAY|XDG_SESSION_TYPE|XDG_CURRENT_DESKTOP)='
# Only a screen that is really there counts.
there() { local d; d=$(printf '%s\n' "${found[@]}" | sed -n 's/^DISPLAY=[^:]*:\([0-9]*\).*/\1/p'); [[ $d && -S /tmp/.X11-unix/X$d ]]; }
from_manager() { mapfile -t found < <(timeout 5 runuser -u "$Name" -- env "${bus[@]}" systemctl --user show-environment 2>/dev/null | grep -E "$screen"); there; }
from_programs() { local p; for p in $(pgrep -u "$User"); do mapfile -t found < <(tr '\0' '\n' < "/proc/$p/environ" 2>/dev/null | grep -E "$screen"); if there; then return 0; fi; done; return 1; }
while sleep 5; do
    desktops=' '
    for session in $(loginctl list-sessions --no-legend | awk '{print $1}'); do
        unset User Name Type Class State
        while IFS='=' read -r key value; do case $key in User|Name|Type|Class|State) declare "$key=$value";; esac; done < <(loginctl show-session "$session" 2>/dev/null)
        [[ $Class == user && $State == active && $User -ge 1000 && $User -ne 65534 ]] || continue
        # A desktop can also be started by hand from a text screen.
        [[ $Type =~ ^(x11|wayland)$ ]] || { [[ $Type == tty ]] && pgrep -u "$User" -x 'Xorg|Xwayland|gnome-shell' >/dev/null; } || continue
        desktops+="$User "
        if running "$User"; then tries[$User]=0; continue; fi
        bus=(XDG_RUNTIME_DIR="/run/user/$User" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$User/bus"); found=()
        # The desktop tells the account's own manager which screen it has. If a start with that did not last, a program on the screen tells it.
        tries[$User]=$((${tries[$User]:-0} + 1))
        if ((tries[$User] % 2)); then from_manager || from_programs || continue; else from_programs || from_manager || continue; fi
        systemd-run --quiet --collect --unit="$U-$User" --uid="$Name" "${bus[@]/#/--setenv=}" "${found[@]/#/--setenv=}" "$T/start.sh" || echo "Could not start the kiosk for session $session."
    done
    # The kiosk of an account that is not on the screen ends: after a sign-out, and when somebody else uses the PC. The pages would get the wrong name.
    for p in $(kiosks); do [[ $desktops == *" $(stat -c %u "/proc/$p" 2>/dev/null) "* ]] || kill "$p" 2>/dev/null; done
done
