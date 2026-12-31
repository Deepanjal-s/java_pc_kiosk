#!/bin/bash
# Ubuntu, after the workshop: sudo bash 9-REMOVE-UBUNTU.sh
exec bash "$(dirname "$(readlink -f "$0")")/ubuntu/remove.sh" "$@"
