#!/usr/bin/env bash
# Start a minimal XFCE session on the current DISPLAY, then run the given command in it.
set -euo pipefail
xfconfd >/dev/null 2>&1 &
xfsettingsd >/dev/null 2>&1 &
xfwm4 >/dev/null 2>&1 &
xfce4-panel >/dev/null 2>&1 &
sleep 5
# give the test the stock two-panel Xubuntu layout so hiding the bottom bar is exercised
xfconf-query -c xfce4-panel -p /panels >/dev/null 2>&1 || xfce4-panel -r >/dev/null 2>&1 || true
sleep 3
"$@"
