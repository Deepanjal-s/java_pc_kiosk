#!/bin/bash
# The screen of a made-up sign-in: X without a monitor. Runs as the account, inside its own session. Usage: screen.sh :5
export DISPLAY=$1 XAUTHORITY=$XDG_RUNTIME_DIR/screen-key
rm -f "$XAUTHORITY"; xauth -q -f "$XAUTHORITY" add "$DISPLAY" . "$(od -An -tx1 -N16 /dev/urandom | tr -d ' \n')"
Xvfb "$DISPLAY" -screen 0 1280x800x24 -nolisten tcp -auth "$XAUTHORITY" & screen=$!
trap 'kill $screen' EXIT; trap exit TERM   # signing out closes the screen
until xdpyinfo > /dev/null 2>&1; do kill -0 $screen || exit 1; sleep 0.2; done
if command -v openbox > /dev/null; then openbox & fi   # tells which window is in front, like a desktop
# A real desktop tells the account's user manager about its screen in the same way.
systemctl --user import-environment DISPLAY XAUTHORITY XDG_SESSION_TYPE
wait $screen
