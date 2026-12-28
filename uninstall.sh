#!/usr/bin/env bash
# Undo ZeroAI Glass: put back every setting, list and file that install.sh changed.
# If anything cannot be restored, the saved state is kept and you can run this again.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/state.sh
. "$HERE/lib/state.sh"

[ "$(id -u)" -ne 0 ] || die "run this as your normal user, not with sudo."
[ -d "$DATA" ] && [ -f "$FILES" ] || { echo "ZeroAI Glass is not installed for this user (nothing saved in $DATA)."; exit 0; }
require_desktop_session

FAILED=0
try() { "$@" 2>/dev/null || { printf '%s  ✗%s could not: %s\n' "$red" "$plain" "$*" >&2; FAILED=$((FAILED + 1)); }; }

restore_prop() {  # channel property type old-value
  if [ "$4" = "__unset__" ]; then
    if xfconf-query -c "$1" -p "$2" >/dev/null 2>&1; then try xfconf-query -c "$1" -p "$2" -r -R; fi
  else
    xfconf-query -c "$1" -p "$2" -n -t "$3" -s "$4" 2>/dev/null || try xfconf-query -c "$1" -p "$2" -s "$4"
  fi
}

step "Stopping the dock and glass effects"
pkill -x picom 2>/dev/null || true
pkill -x plank 2>/dev/null || true

step "Restoring your XFCE settings"
# lists first (they decide which panels and items exist), then single settings, newest first
if [ -s "$ARRAYS" ]; then
  while IFS=$TAB read -r ch prop type old; do
    [ -n "$ch" ] || continue
    if [ "$old" = "__unset__" ]; then
      if xfconf-query -c "$ch" -p "$prop" >/dev/null 2>&1; then try xfconf-query -c "$ch" -p "$prop" -r -R; fi
    else
      read -r -a values <<< "$old"
      try write_array "$ch" "$prop" "$type" "${values[@]}"
    fi
  done < <(tac "$ARRAYS")
fi
if [ -s "$SETTINGS" ]; then
  while IFS=$TAB read -r ch prop type old; do
    [ -n "$ch" ] || continue
    restore_prop "$ch" "$prop" "$type" "$old"
  done < <(tac "$SETTINGS")
fi

step "Restoring the dock settings"
if [ -f "$DATA/plank.dconf" ]; then
  try dconf reset -f /net/launchpad/plank/docks/dock1/
  if [ -s "$DATA/plank.dconf" ]; then try dconf load /net/launchpad/plank/docks/dock1/ < "$DATA/plank.dconf"; fi
fi

step "Restoring your browser title bars"
if [ -s "${BROWSERS:-}" ]; then
  while IFS=$TAB read -r prefs old; do
    [ -n "$prefs" ] && [ -f "$prefs" ] || continue
    if browser_open "$prefs"; then
      printf '%s  ✗%s close the browser that uses %s, then run ./uninstall.sh again\n' "$red" "$plain" "$prefs" >&2
      FAILED=$((FAILED + 1)); continue
    fi
    try python3 "$HERE/lib/browser-frame.py" set "$prefs" "$old"
  done < "$BROWSERS"
fi

step "Restoring your files"
if [ -s "$FILES" ]; then
  while IFS=$TAB read -r id path kind; do
    [ -n "$id" ] || continue
    try rm -rf "$path"
    if [ "$kind" = backup ]; then
      mkdir -p "$(dirname "$path")"
      try cp -a "$BACKUP/$id" "$path"
    fi
  done < <(tac "$FILES")
fi
fc-cache -f >/dev/null 2>&1 || true

if [ -f "$DATA/created-i2c-dev.sha256" ] && [ -f /etc/modules-load.d/i2c-dev.conf ]; then
  if [ "$(sha256sum /etc/modules-load.d/i2c-dev.conf | cut -d' ' -f1)" = "$(cat "$DATA/created-i2c-dev.sha256")" ]; then
    echo "  Removing the brightness setting it added to /etc (you may be asked for your password)"
    try sudo rm -f /etc/modules-load.d/i2c-dev.conf
  fi
fi

step "Restarting the top bar"
(xfce4-panel -r >/dev/null 2>&1 &) || true

echo
if [ "$FAILED" -gt 0 ]; then
  printf '%s%d item(s) could not be restored.%s Your saved state is kept in %s.\n' "$red" "$FAILED" "$plain" "$DATA"
  echo "Run ./uninstall.sh again from a terminal on your desktop. Nothing has been lost."
  exit 1
fi
mv "$DATA" "$DATA.removed-$(date +%Y%m%d%H%M%S)"
printf '%sZeroAI Glass is removed and your previous settings are back.%s\n' "$green" "$plain"
echo "Log out and back in to finish: apps that were running, and any dock you had before, start again with your old look."
