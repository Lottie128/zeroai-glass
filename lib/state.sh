# shellcheck shell=bash disable=SC2034  # variables are used by the scripts that source this file
# Shared by install.sh and uninstall.sh: record the original state once, change, and undo exactly.
#
# ~/.local/share/zeroai-glass/
#   settings.tsv   channel  property  type  old-value | __unset__     (XFCE settings)
#   arrays.tsv     channel  property  type  old values | __unset__    (XFCE list settings)
#   files.tsv      id  path  backup | created                         (files, folders, links)
#   backup/<id>    the user's original file, folder or link, copied with cp -a
#   plank.dconf    the dock's original settings
#   browsers.tsv   Preferences-file  old browser.custom_chrome_frame (true | false | __unset__)

DATA=${XDG_DATA_HOME:-$HOME/.local/share}/zeroai-glass
CACHE=${XDG_CACHE_HOME:-$HOME/.cache}/zeroai-glass
CONFIG=${XDG_CONFIG_HOME:-$HOME/.config}
SETTINGS=$DATA/settings.tsv
ARRAYS=$DATA/arrays.tsv
FILES=$DATA/files.tsv
BROWSERS=$DATA/browsers.tsv
BACKUP=$DATA/backup
TAB=$'\t'

blue=$'\e[1;34m'; green=$'\e[1;32m'; red=$'\e[1;31m'; plain=$'\e[0m'
step() { printf '\n%s==>%s %s\n' "$blue" "$plain" "$*"; }
ok()   { printf '%s  ✓%s %s\n' "$green" "$plain" "$*"; }
die()  { printf '%sError:%s %s\n' "$red" "$plain" "$*" >&2; exit 1; }

require_desktop_session() {
  [ "$(id -u)" -ne 0 ] || die "run this as your normal user, not with sudo. It asks for your password when it needs it."
  command -v xfconf-query >/dev/null && command -v xfce4-panel >/dev/null \
    || die "this needs the XFCE desktop (Xubuntu). Lubuntu, GNOME and KDE are not supported."
  [ -n "${DISPLAY:-}" ] || die "open a terminal on your desktop and run it there (it changes your desktop settings)."
  xfconf-query -c xsettings -l >/dev/null 2>&1 || die "XFCE settings are not reachable. Are you logged in to an XFCE session?"
}

state_init() {
  mkdir -p "$DATA" "$BACKUP"
  touch "$SETTINGS" "$ARRAYS" "$FILES" "$BROWSERS"
}

recorded() {  # file key1 key2 -> true if this setting/path is already recorded
  awk -F'\t' -v a="$2" -v b="$3" '$1==a && $2==b {f=1} END {exit !f}' "$1"
}

# ---- XFCE settings ----
set_prop() {  # channel property type value
  local ch=$1 prop=$2 type=$3 value=$4 old
  if ! recorded "$SETTINGS" "$ch" "$prop"; then
    if old=$(xfconf-query -c "$ch" -p "$prop" 2>/dev/null); then
      printf '%s\t%s\t%s\t%s\n' "$ch" "$prop" "$type" "$old" >> "$SETTINGS"
    else
      printf '%s\t%s\t%s\t%s\n' "$ch" "$prop" "$type" "__unset__" >> "$SETTINGS"
    fi
  fi
  xfconf-query -c "$ch" -p "$prop" -n -t "$type" -s "$value" 2>/dev/null \
    || xfconf-query -c "$ch" -p "$prop" -s "$value"
}

get_array() {  # channel property -> values on one line, separated by spaces (empty if unset)
  local out
  # LC_ALL=C: the "Value is an array" header is translated in other languages
  out=$(LC_ALL=C xfconf-query -c "$1" -p "$2" 2>/dev/null) || return 0
  if [[ $out == "Value is an array"* ]]; then
    printf '%s\n' "$out" | tail -n +3 | tr '\n' ' ' | sed 's/ *$//'
  else
    printf '%s' "$out"
  fi
}

write_array() {  # channel property type values...  (replaces only this list; nothing under it is touched)
  local ch=$1 prop=$2 type=$3 args=() v
  shift 3
  for v in "$@"; do args+=(-t "$type" -s "$v"); done
  xfconf-query -c "$ch" -p "$prop" -n -a "${args[@]}"
}

set_array() {  # channel property type values...
  local ch=$1 prop=$2 type=$3 old
  if ! recorded "$ARRAYS" "$ch" "$prop"; then
    if xfconf-query -c "$ch" -p "$prop" >/dev/null 2>&1; then
      old=$(get_array "$ch" "$prop")
    else
      old=__unset__
    fi
    printf '%s\t%s\t%s\t%s\n' "$ch" "$prop" "$type" "$old" >> "$ARRAYS"
  fi
  write_array "$@"
}

# ---- files, folders and links ----
save_path() {  # path: remember what is there now (or that nothing is), once
  local p=$1 id
  awk -F'\t' -v p="$p" '$2==p {f=1} END {exit !f}' "$FILES" && return 0
  id=$(( $(wc -l < "$FILES") + 1 ))
  if [ -e "$p" ] || [ -L "$p" ]; then
    cp -a "$p" "$BACKUP/$id"
    printf '%s\t%s\tbackup\n' "$id" "$p" >> "$FILES"
  else
    printf '%s\t%s\tcreated\n' "$id" "$p" >> "$FILES"
  fi
}

install_file() {  # source destination (replaces a link instead of writing through it)
  save_path "$2"
  rm -rf "$2"
  mkdir -p "$(dirname "$2")"
  cp "$1" "$2"
}

write_file() {  # destination, content on stdin
  save_path "$1"
  rm -rf "$1"
  mkdir -p "$(dirname "$1")"
  cat > "$1"
}

link_file() {  # target linkname
  save_path "$2"
  rm -rf "$2"
  mkdir -p "$(dirname "$2")"
  ln -s "$1" "$2"
}

# ---- Chrome-family browsers ----
# Each browser keeps its settings in <config>/<profile>/Preferences, one folder of profiles per browser.
BROWSER_DIRS=(google-chrome google-chrome-beta google-chrome-unstable chromium BraveSoftware/Brave-Browser microsoft-edge vivaldi)

browser_prefs() {  # every profile's Preferences file, one per line
  local dir f
  for dir in "${BROWSER_DIRS[@]}"; do
    for f in "$CONFIG/$dir"/*/Preferences; do
      [ -f "$f" ] && printf '%s\n' "$f"
    done
  done
  return 0
}

browser_open() {  # Preferences-file -> true while that browser is running (it rewrites the file when it closes)
  local top=${1%/*/Preferences}
  [ -L "$top/SingletonLock" ] || [ -e "$top/SingletonLock" ]
}
