#!/bin/bash
# The screen of a made-up sign-in: X without a monitor. Runs as the account, inside its own session. Usage: screen.sh :5
export DISPLAY=$1 XAUTHORITY=$XDG_RUNTIME_DIR/screen-key
rm -f "$XAUTHORITY"; xauth -q -f "$XAUTHORITY" add "$DISPLAY" . "$(od -An -tx1 -N16 /dev/urandom | tr -d ' \n')"
server=Xvfb; [ -x /srv/school/Xorg ] && server=/srv/school/Xorg   # the same program under the name of a real screen server
"$server" "$DISPLAY" -screen 0 1280x800x24 -noreset -nolisten tcp -auth "$XAUTHORITY" & screen=$!
trap 'kill $screen' EXIT; trap exit TERM   # signing out closes the screen
until xdpyinfo > /dev/null 2>&1; do kill -0 $screen || exit 1; sleep 0.2; done
if command -v openbox > /dev/null; then openbox & fi   # tells which window is in front, like a desktop
xhost +si:localuser:"$USER" > /dev/null 2>&1   # like GNOME; snaps cannot read the key
# A real desktop tells the account's user manager about its screen in the same way.
export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus
systemctl --user import-environment DISPLAY XAUTHORITY XDG_SESSION_TYPE XDG_RUNTIME_DIR DBUS_SESSION_BUS_ADDRESS
# Starts what the test asks for from inside the desktop, like a click on an icon.
if [ -d /srv/school/launch ]; then
    export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus PATH=$PATH:/snap/bin
    while kill -0 $screen; do for f in /srv/school/launch/*.go; do [ -f "$f" ] && { how=$(< "$f"); rm "$f"; cd "$HOME"; $how > /srv/school/launch/out 2>&1 < /dev/null & }; done; sleep 0.3; done &
fi
wait $screen
