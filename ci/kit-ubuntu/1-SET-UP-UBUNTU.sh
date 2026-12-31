#!/bin/bash
# Ubuntu. Open a terminal in this folder and type: sudo bash 1-SET-UP-UBUNTU.sh
exec bash "$(dirname "$(readlink -f "$0")")/ubuntu/setup.sh" "$@"
