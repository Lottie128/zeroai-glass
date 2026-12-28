#!/usr/bin/env bash
# ZeroAI Glass: a Mac-style look for Xubuntu (XFCE).
# Run it from a terminal inside your desktop session:   ./install.sh
# Undo everything with:                                 ./uninstall.sh
#
# Rule: nothing is changed before its original state is recorded in
# ~/.local/share/zeroai-glass, so uninstall.sh can put every change back.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/state.sh
. "$HERE/lib/state.sh"

# WhiteSur by Vince Liuice, downloaded at install time and pinned to tested versions.
# GTK theme: MIT. Icons and cursors: GPL-3.0. See NOTICE.md.
WHITESUR_GTK=d5782652d412137e26fb8ff55b55a5572e4c6995
WHITESUR_ICONS=73d8040da51a9ed74e47c7366e7e9ff437601a5c
WHITESUR_CURSORS=e190baf618ed95ee217d2fd45589bd309b37672b

PACKAGES=(git sassc libglib2.0-dev-bin libxml2-utils plank picom dconf-cli fonts-inter fonts-jetbrains-mono
          python3-gi gir1.2-gtk-3.0 gir1.2-nm-1.0 ddcutil blueman)

YES=0
SKIP_PACKAGES=0
for arg in "$@"; do
  case $arg in
    -y|--yes) YES=1 ;;
    --skip-packages) SKIP_PACKAGES=1 ;;
    -h|--help) sed -n '2,3p' "$0"; echo "Options: --yes (no questions), --skip-packages (do not run apt)"; exit 0 ;;
    *) echo "Unknown option: $arg (try --help)" >&2; exit 2 ;;
  esac
done

# ---------- checks ----------
step "Checking your system"
require_desktop_session
if [ -r /etc/os-release ]; then . /etc/os-release; ok "${PRETTY_NAME:-Linux} with XFCE"; fi

if [ "$YES" -eq 0 ]; then
  echo
  echo "This will change your theme, icons, fonts, top bar, dock and wallpaper."
  echo "Your current settings are saved first, and ./uninstall.sh puts them back."
  read -r -p "Continue? [Y/n] " answer
  case ${answer:-y} in [Yy]*) ;; *) echo "Nothing changed."; exit 0 ;; esac
fi

# ---------- packages ----------
if [ "$SKIP_PACKAGES" -eq 0 ]; then
  step "Installing the packages it needs"
  missing=()
  for p in "${PACKAGES[@]}"; do
    status=$(dpkg-query -W -f='${Status}' "$p" 2>/dev/null || true)
    [[ $status == *"install ok installed"* ]] || missing+=("$p")
  done
  if [ ${#missing[@]} -gt 0 ]; then
    echo "  Installing: ${missing[*]} (you may be asked for your password)"
    sudo apt-get update -q || die "could not reach the Ubuntu package servers. Check your internet connection and try again."
    sudo apt-get install -y "${missing[@]}" || die "apt could not install: ${missing[*]}. Nothing else was changed."
  fi
  ok "packages ready"
fi

# ---------- WhiteSur theme, icons, cursors ----------
step "Downloading the Mac-style theme, icons and cursors (WhiteSur)"
mkdir -p "$CACHE"
fetch() {  # repo commit
  local dir=$CACHE/$1
  if [ ! -d "$dir/.git" ]; then
    git clone -q "https://github.com/vinceliuice/$1.git" "$dir" 2>/dev/null \
      || die "could not download $1 from GitHub. Check your internet connection and run ./install.sh again. Nothing has been changed yet."
  fi
  git -C "$dir" checkout -q "$2" 2>/dev/null || { git -C "$dir" fetch -q origin 2>/dev/null && git -C "$dir" checkout -q "$2"; } \
    || die "could not get the tested version of $1. Check your internet connection and try again."
}
fetch WhiteSur-gtk-theme "$WHITESUR_GTK"
fetch WhiteSur-icon-theme "$WHITESUR_ICONS"
fetch WhiteSur-cursors "$WHITESUR_CURSORS"

state_init   # from here on every change is recorded

# Record everything the WhiteSur installers write: an existing copy is kept for uninstall, new ones are removed.
THEME_DIRS=()
for color in Dark Light; do
  for solid in "" -solid; do
    for dpi in "" -hdpi -xhdpi; do THEME_DIRS+=("$HOME/.themes/WhiteSur-$color$solid-blue$dpi"); done
  done
done
for d in "${THEME_DIRS[@]}"; do save_path "$d"; done
for icons in WhiteSur WhiteSur-dark WhiteSur-light WhiteSur-cursors; do save_path "$HOME/.local/share/icons/$icons"; done
save_path "$HOME/.local/bin/gnome-theme-switcher"
save_path "$HOME/.local/share/applications/org.gnome.GTK4ThemeSwitcher.desktop"

export TERM=${TERM:-xterm-256color}
# The theme installer can return an error from an optional last step; we check the result instead.
(cd "$CACHE/WhiteSur-gtk-theme" && ./install.sh -c dark -c light -t blue >"$CACHE/whitesur-gtk.log" 2>&1) || true
[ -d "$HOME/.themes/WhiteSur-Dark-blue/xfwm4" ] && [ -d "$HOME/.themes/WhiteSur-Light-blue/xfwm4" ] \
  || die "the theme did not install. See $CACHE/whitesur-gtk.log, then run ./uninstall.sh to remove what was added."
(cd "$CACHE/WhiteSur-icon-theme" && ./install.sh -t default -a >"$CACHE/whitesur-icons.log" 2>&1) \
  || die "the icons did not install. See $CACHE/whitesur-icons.log, then run ./uninstall.sh to remove what was added."
(cd "$CACHE/WhiteSur-cursors" && ./install.sh >"$CACHE/whitesur-cursors.log" 2>&1) \
  || die "the cursors did not install. See $CACHE/whitesur-cursors.log, then run ./uninstall.sh to remove what was added."
# WhiteSur's installers don't copy their licences; keep each one with the installed files.
for d in "${THEME_DIRS[@]}"; do   # only the exact folders recorded above, never other themes
  [ -d "$d" ] && [ ! -L "$d" ] && cp "$CACHE/WhiteSur-gtk-theme/COPYING" "$d/COPYING"   # MIT
done
for icons in WhiteSur WhiteSur-dark WhiteSur-light; do
  d=$HOME/.local/share/icons/$icons
  [ -d "$d" ] || continue
  cp "$CACHE/WhiteSur-icon-theme/COPYING" "$d/COPYING"   # GPL-3.0
  [ -f "$CACHE/WhiteSur-icon-theme/AUTHORS" ] && cp "$CACHE/WhiteSur-icon-theme/AUTHORS" "$d/AUTHORS"
done
cp "$CACHE/WhiteSur-cursors/LICENSE" "$HOME/.local/share/icons/WhiteSur-cursors/LICENSE"   # GPL-3.0
ok "theme, icons and cursors installed"

# ---------- appearance ----------
step "Applying the theme, title bars and fonts"
set_prop xsettings /Net/ThemeName string WhiteSur-Dark-blue
set_prop xsettings /Net/IconThemeName string WhiteSur-dark
set_prop xsettings /Gtk/CursorThemeName string WhiteSur-cursors
set_prop xsettings /Gtk/FontName string "Inter 9.5"
set_prop xsettings /Gtk/MonospaceFontName string "JetBrains Mono 10"
set_prop xsettings /Xft/Antialias int 1
set_prop xsettings /Xft/HintStyle string hintslight
set_prop xsettings /Xft/RGBA string none
set_prop xfwm4 /general/theme string WhiteSur-Dark-blue
set_prop xfwm4 /general/button_layout string "CHM|"
set_prop xfwm4 /general/title_alignment string center
set_prop xfwm4 /general/title_font string "Inter SemiBold 9.5"
install_file "$HERE/config/fonts.conf" "$CONFIG/fontconfig/fonts.conf"
fc-cache -f >/dev/null 2>&1 || true
ok "traffic-light buttons on the left, Inter font with Mac-like smoothing"

# ---------- wallpaper ----------
step "Setting the wallpaper"
install_file "$HERE/wallpapers/refraction.jpg" "$DATA/refraction.jpg"
monitors=$(xfconf-query -c xfce4-desktop -l 2>/dev/null | sed -n 's#^/backdrop/screen0/monitor\([^/]*\)/.*#\1#p' | sort -u)
if command -v xrandr >/dev/null; then
  monitors="$monitors $(xrandr --listmonitors 2>/dev/null | awk 'NR>1{print $NF}')"
fi
for mon in $(echo "$monitors" | tr ' ' '\n' | sort -u); do
  for ws in 0 1 2 3; do
    set_prop xfce4-desktop "/backdrop/screen0/monitor$mon/workspace$ws/last-image" string "$DATA/refraction.jpg"
    set_prop xfce4-desktop "/backdrop/screen0/monitor$mon/workspace$ws/image-style" int 5
  done
done
ok "Refraction wallpaper on every screen"

# ---------- Control Center files ----------
install_file "$HERE/control-center/zeroai-control-center.py" "$DATA/zeroai-control-center.py"
chmod 755 "$DATA/zeroai-control-center.py"
link_file "$DATA/zeroai-control-center.py" "$HOME/.local/bin/zeroai-control-center"
write_file "$HOME/.local/share/applications/zeroai-control-center.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Control Center
Comment=Wi-Fi, Bluetooth, brightness, sound and quick settings
Exec=$HOME/.local/bin/zeroai-control-center
Icon=preferences-system-symbolic
Categories=Settings;
EOF

# ---------- top bar ----------
step "Styling the top bar and adding the Control Center"
read -r -a panels <<< "$(get_array xfce4-panel /panels)"
if [ ${#panels[@]} -gt 0 ]; then
  panel=${panels[0]}
  set_prop xfce4-panel "/panels/panel-$panel/size" uint 28
  set_prop xfce4-panel "/panels/panel-$panel/background-style" uint 1
  # Xubuntu ships a second launcher bar at the bottom; the dock replaces it.
  # Only the list of active panels changes; every panel keeps its own settings.
  if [ ${#panels[@]} -gt 1 ]; then set_array xfce4-panel /panels int "$panel"; fi

  read -r -a ids <<< "$(get_array xfce4-panel "/panels/panel-$panel/plugin-ids")"
  launcher_id=""
  keep=()
  for i in "${ids[@]}"; do
    kind=$(xfconf-query -c xfce4-panel -p "/plugins/plugin-$i" 2>/dev/null || true)
    if [ "$kind" = launcher ] && grep -qs zeroai-control-center "$CONFIG/xfce4/panel/launcher-$i/"*.desktop; then launcher_id=$i; fi
    # a desktop computer has no battery: hide the battery item from the bar
    if [ "$kind" = power-manager-plugin ] && ! ls /sys/class/power_supply/BAT* >/dev/null 2>&1; then continue; fi
    keep+=("$i")
  done
  if [ -z "$launcher_id" ]; then
    max=$(xfconf-query -c xfce4-panel -l | sed -n 's#^/plugins/plugin-\([0-9]*\).*#\1#p' | sort -n | tail -1)
    launcher_id=$(( ${max:-0} + 1 ))
    set_prop xfce4-panel "/plugins/plugin-$launcher_id" string launcher
    set_array xfce4-panel "/plugins/plugin-$launcher_id/items" string zeroai-control-center.desktop
    install_file "$HOME/.local/share/applications/zeroai-control-center.desktop" \
      "$CONFIG/xfce4/panel/launcher-$launcher_id/zeroai-control-center.desktop"
    placed=()
    for i in "${keep[@]}"; do
      [ "$(xfconf-query -c xfce4-panel -p "/plugins/plugin-$i" 2>/dev/null)" = clock ] && placed+=("$launcher_id")
      placed+=("$i")
    done
    [[ " ${placed[*]} " == *" $launcher_id "* ]] || placed+=("$launcher_id")
    keep=("${placed[@]}")
  fi
  set_array xfce4-panel "/panels/panel-$panel/plugin-ids" int "${keep[@]}"
fi
ok "Control Center icon next to the clock"

# ---------- brightness for external monitors (DDC/CI) ----------
if [ "$SKIP_PACKAGES" -eq 0 ] && [ ! -e /etc/modules-load.d/i2c-dev.conf ]; then
  if echo i2c-dev | sudo tee /etc/modules-load.d/i2c-dev.conf >/dev/null; then
    sha256sum /etc/modules-load.d/i2c-dev.conf | cut -d' ' -f1 > "$DATA/created-i2c-dev.sha256"
    sudo modprobe i2c-dev 2>/dev/null || true
  fi
fi

# ---------- dock ----------
step "Setting up the dock"
save_path "$HOME/.local/share/plank/themes/ZeroAI-Glass"
rm -rf "$HOME/.local/share/plank/themes/ZeroAI-Glass"
mkdir -p "$HOME/.local/share/plank/themes"
cp -R "$HOME/.themes/WhiteSur-Dark-blue/plank" "$HOME/.local/share/plank/themes/ZeroAI-Glass"
cp "$CACHE/WhiteSur-gtk-theme/COPYING" "$HOME/.local/share/plank/themes/ZeroAI-Glass/COPYING"  # MIT notice of the source
sed -i -e 's/^FillStartColor=.*/FillStartColor=38;;40;;52;;252/' -e 's/^FillEndColor=.*/FillEndColor=30;;32;;44;;255/' \
       -e 's/^OuterStrokeColor=.*/OuterStrokeColor=0;;0;;0;;120/' -e 's/^InnerStrokeColor=.*/InnerStrokeColor=255;;255;;255;;38/' \
       "$HOME/.local/share/plank/themes/ZeroAI-Glass/dock.theme"
# Plank deletes launcher files that are not in its list, so record every existing one first.
for f in "$CONFIG"/plank/dock1/launchers/*.dockitem; do
  [ -e "$f" ] && save_path "$f"
done
items=()
for app in thunar xfce4-terminal google-chrome firefox_firefox firefox chromium xfce-settings-manager; do
  f=/usr/share/applications/$app.desktop
  [ -e "$f" ] || f=/var/lib/snapd/desktop/applications/$app.desktop
  [ -e "$f" ] || continue
  # each launcher file is recorded on its own, so this is safe even if the folder is a link elsewhere
  printf '[PlankDockItemPreferences]\nLauncher=file://%s\n' "$f" | write_file "$CONFIG/plank/dock1/launchers/$app.dockitem"
  items+=("'$app.dockitem'")
done
dock=/net/launchpad/plank/docks/dock1/
[ -f "$DATA/plank.dconf" ] || dconf dump "$dock" > "$DATA/plank.dconf" 2>/dev/null || : > "$DATA/plank.dconf"
dconf write "${dock}theme" "'ZeroAI-Glass'"
dconf write "${dock}icon-size" 52
dconf write "${dock}zoom-enabled" false
dconf write "${dock}hide-mode" "'none'"
dconf write "${dock}position" "'bottom'"
if [ ${#items[@]} -gt 0 ]; then dconf write "${dock}dock-items" "[$(IFS=,; echo "${items[*]}")]"; fi
printf '[Desktop Entry]\nType=Application\nName=Plank\nExec=plank\nX-GNOME-Autostart-enabled=true\n' \
  | write_file "$CONFIG/autostart/plank.desktop"
ok "dock with Files, Terminal, your browser and Settings"

# ---------- browsers: full screen must be clickable above the dock ----------
# Chrome's own title bar leaves an unclickable strip along the bottom in full screen, where clicks
# reach the dock instead (see lib/browser-frame.py). The system title bar has no such strip.
step "Making Chrome and similar browsers clickable to the bottom edge in full screen"
browsers_open=0
while IFS= read -r prefs; do
  [ -n "$prefs" ] || continue
  if browser_open "$prefs"; then browsers_open=1; continue; fi
  old=$(python3 "$HERE/lib/browser-frame.py" get "$prefs" 2>/dev/null) || continue   # not readable: leave it alone
  awk -F'\t' -v p="$prefs" '$1==p {f=1} END {exit !f}' "$BROWSERS" || printf '%s\t%s\n' "$prefs" "$old" >> "$BROWSERS"
  python3 "$HERE/lib/browser-frame.py" set "$prefs" false || echo "  Could not change $prefs, so it was left as it was."
done < <(browser_prefs)
if [ "$browsers_open" -eq 1 ]; then
  echo "  A browser is open, so its setting was left alone. In it, right-click an empty part of the tab bar"
  echo "  and tick \"Use system title bar and borders\". Or close it and run ./install.sh again."
fi
ok "browsers use the system title bar"

# ---------- glass effects ----------
step "Turning on glass effects (blur, rounded corners, shadows)"
install_file "$HERE/config/picom.conf" "$CONFIG/picom/picom.conf"
printf '[Desktop Entry]\nType=Application\nName=Picom (glass effects)\nExec=picom --config %s\nX-GNOME-Autostart-enabled=true\n' \
  "$CONFIG/picom/picom.conf" | write_file "$CONFIG/autostart/picom.desktop"
set_prop xfwm4 /general/use_compositing bool false
ok "glass effects on"

# ---------- start everything now ----------
step "Restarting the top bar, dock and effects"
pkill -x picom 2>/dev/null || true
pkill -x plank 2>/dev/null || true
sleep 1
(setsid picom --config "$CONFIG/picom/picom.conf" >/dev/null 2>&1 < /dev/null &) || true
(setsid plank >/dev/null 2>&1 < /dev/null &) || true
(xfce4-panel -r >/dev/null 2>&1 &) || true
ok "done"

printf '\n%sZeroAI Glass is installed.%s\n' "$green" "$plain"
echo "Click the ⚙ icon next to the clock for Wi-Fi, Bluetooth, brightness and sound."
echo "If an app still looks old, close and reopen it, or log out and back in."
echo "To undo everything: ./uninstall.sh"
