#!/usr/bin/env bash
# End-to-end test on a minimal XFCE session (see .github/workflows/ci.yml):
# seed a customised desktop, install twice, check every change, uninstall,
# and check that the full desktop state is exactly what it was before.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "FAIL: $*" >&2; exit 1; }
get() { xfconf-query -c "$1" -p "$2"; }
C=$HOME/.config

# ---------- 1. a customised desktop the user cares about ----------
xfconf-query -c xsettings -p /Net/ThemeName -n -t string -s Adwaita
xfconf-query -c xsettings -p /Gtk/FontName -n -t string -s "Sans 11"
xfconf-query -c xfwm4 -p /general/button_layout -n -t string -s "O|HMC"
# two panels, each with its own settings and items
xfconf-query -c xfce4-panel -p /panels -n -a -t int -s 1 -t int -s 2
xfconf-query -c xfce4-panel -p /panels/panel-1/size -n -t uint -s 30
xfconf-query -c xfce4-panel -p /panels/panel-1/position -n -t string -s "p=6;x=0;y=0"
xfconf-query -c xfce4-panel -p /panels/panel-2/size -n -t uint -s 48
xfconf-query -c xfce4-panel -p /panels/panel-2/position -n -t string -s "p=10;x=0;y=0"
xfconf-query -c xfce4-panel -p /plugins/plugin-1 -n -t string -s applicationsmenu
xfconf-query -c xfce4-panel -p /plugins/plugin-2 -n -t string -s tasklist
xfconf-query -c xfce4-panel -p /plugins/plugin-3 -n -t string -s separator
xfconf-query -c xfce4-panel -p /plugins/plugin-4 -n -t string -s clock
xfconf-query -c xfce4-panel -p /plugins/plugin-5 -n -t string -s power-manager-plugin
xfconf-query -c xfce4-panel -p /plugins/plugin-6 -n -t string -s showdesktop
xfconf-query -c xfce4-panel -p /panels/panel-1/plugin-ids -n -a -t int -s 1 -t int -s 2 -t int -s 3 -t int -s 4 -t int -s 5
xfconf-query -c xfce4-panel -p /panels/panel-2/plugin-ids -n -a -t int -s 6
# the user's own files that the installer also wants to write
mkdir -p "$C/autostart" "$C/fontconfig" "$C/picom" "$C/plank/dock1" "$HOME/.local/bin" "$HOME/.local/share/icons/WhiteSur"
printf '[Desktop Entry]\nType=Application\nName=My Plank\nExec=plank --name mine\n' > "$C/autostart/plank.desktop"
echo '<fontconfig><!-- mine --></fontconfig>' > "$HOME/my-fonts.conf"
ln -s "$HOME/my-fonts.conf" "$C/fontconfig/fonts.conf"            # a link must stay a link
echo 'shadow = false; # mine' > "$C/picom/picom.conf"
# the dock launcher folder is a link to a folder elsewhere (as with a dotfiles repo)
mkdir -p "$HOME/external-launchers"
ln -s "$HOME/external-launchers" "$C/plank/dock1/launchers"
printf '[PlankDockItemPreferences]\nLauncher=file:///usr/share/applications/mine.desktop\n' > "$HOME/external-launchers/mine.dockitem"
printf '[PlankDockItemPreferences]\nLauncher=file:///opt/my-thunar.desktop\n' > "$HOME/external-launchers/thunar.dockitem"
echo 'my own icon theme' > "$HOME/.local/share/icons/WhiteSur/index.theme"
# an unrelated theme whose name looks similar must not be touched
mkdir -p "$HOME/.themes/WhiteSur-Dark-blue-custom"
echo 'my own notice' > "$HOME/.themes/WhiteSur-Dark-blue-custom/COPYING"
# browser profiles: one closed Chrome profile with other settings, one open Chromium profile
mkdir -p "$C/google-chrome/Default" "$C/google-chrome/Profile 1" "$C/chromium/Default"
printf '%s' '{"browser":{"custom_chrome_frame":true,"window_placement":{"top":1}},"zoom":{"level":2}}' > "$C/google-chrome/Default/Preferences"
printf '%s' '{"profile":{"name":"Work"}}' > "$C/google-chrome/Profile 1/Preferences"
printf '%s' '{"browser":{"custom_chrome_frame":true}}' > "$C/chromium/Default/Preferences"
ln -s "$(hostname)-12345" "$C/chromium/SingletonLock"     # what a running browser leaves
browsers_before=$(cat "$C/google-chrome/Default/Preferences" "$C/google-chrome/Profile 1/Preferences" "$C/chromium/Default/Preferences" | sha256sum)
dconf write /net/launchpad/plank/docks/dock1/icon-size 40
dconf write /net/launchpad/plank/docks/dock1/dock-items "['mine.dockitem']"

snapshot() {  # the complete state the installer may touch
  for ch in xsettings xfwm4 xfce4-panel xfce4-desktop; do
    echo "## $ch"; xfconf-query -c "$ch" -lv 2>/dev/null | sort
    for p in $(xfconf-query -c "$ch" -l 2>/dev/null | sort); do
      v=$(xfconf-query -c "$ch" -p "$p" 2>/dev/null || true)
      [[ $v == "Value is an array"* ]] && printf '%s = [%s]\n' "$p" "$(echo "$v" | tail -n +3 | tr '\n' ',')"
    done
  done
  echo "## dconf"; dconf dump /net/launchpad/plank/docks/dock1/
  echo "## files"
  for f in "$C/autostart" "$C/fontconfig" "$C/picom" "$C/plank" "$HOME/external-launchers" "$C/xfce4/panel" "$HOME/.local/bin" \
           "$HOME/.local/share/applications" "$HOME/.local/share/plank" "$HOME/.local/share/icons" "$HOME/.themes"; do
    [ -e "$f" ] || continue
    find "$f" ! -type d -printf '%p %y %l\n' | sort   # empty folders left behind are harmless
    find "$f" -type f -exec sha256sum {} + | sort
  done
}
# let the running panel settle on this layout (it writes its own defaults for new panels)
xfce4-panel -r >/dev/null 2>&1 || true; sleep 4
before=$(snapshot)

# ---------- 2. install ----------
./install.sh --yes --skip-packages

[ "$(get xsettings /Net/ThemeName)" = WhiteSur-Dark-blue ] || fail "GTK theme not applied"
[ "$(get xfwm4 /general/theme)" = WhiteSur-Dark-blue ] || fail "window theme not applied"
[ "$(get xfwm4 /general/button_layout)" = "CHM|" ] || fail "traffic-light buttons not on the left"
[ "$(get xsettings /Net/IconThemeName)" = WhiteSur-dark ] || fail "icons not applied"
[ -x "$HOME/.local/bin/zeroai-control-center" ] || fail "Control Center not installed"
[ -f "$HOME/.local/share/plank/themes/ZeroAI-Glass/dock.theme" ] || fail "dock theme missing"
grep -q '^Exec=plank$' "$C/autostart/plank.desktop" || fail "dock does not start at login"
grep -q '^Exec=picom' "$C/autostart/picom.desktop" || fail "glass effects do not start at login"
[ ! -L "$C/fontconfig/fonts.conf" ] && grep -q Inter "$C/fontconfig/fonts.conf" || fail "font settings not installed"
grep -q mine "$HOME/my-fonts.conf" || fail "wrote through the user's fonts.conf link"
[ "$(get xfce4-panel /panels/panel-2/size)" = 48 ] || fail "the hidden bottom panel lost its settings"
[ "$(get xfce4-panel /panels/panel-1/position)" = "p=6;x=0;y=0" ] || fail "the top panel lost its position"
ids=$(get xfce4-panel /panels/panel-1/plugin-ids | grep -E '^[0-9]+$' | tr '\n' ' ')
launcher=""
for i in $ids; do grep -qs zeroai-control-center "$C/xfce4/panel/launcher-$i/"*.desktop && launcher=$i; done
[ -n "$launcher" ] || fail "Control Center icon not in the top bar"
[[ " $ids " == *" 1 2 3 $launcher 4 "* ]] || fail "Control Center icon not just before the clock (got: $ids)"
[[ " $ids " != *" 5 "* ]] || fail "battery item still shown on a computer with no battery"
pgrep -x picom >/dev/null || fail "glass effects (picom) are not running"
[ -L "$C/plank/dock1/launchers" ] || fail "the linked launcher folder was replaced"
grep -q 'Launcher=file:///usr/share/applications/thunar.desktop' "$HOME/external-launchers/thunar.dockitem" || fail "dock launcher not written"
for f in "$HOME/.themes/WhiteSur-Dark-blue/COPYING" "$HOME/.local/share/icons/WhiteSur-dark/COPYING" \
         "$HOME/.local/share/icons/WhiteSur-cursors/LICENSE" "$HOME/.local/share/plank/themes/ZeroAI-Glass/COPYING"; do
  [ -s "$f" ] || fail "licence file missing: $f"
done
grep -q "Permission is hereby granted" "$HOME/.themes/WhiteSur-Dark-blue/COPYING" || fail "GTK theme licence is not MIT text"
[ "$(cat "$HOME/.themes/WhiteSur-Dark-blue-custom/COPYING")" = "my own notice" ] || fail "an unrelated theme folder was changed"
grep -q "GNU GENERAL PUBLIC LICENSE" "$HOME/.local/share/icons/WhiteSur-dark/COPYING" || fail "icon licence is not GPL text"

frame() { python3 lib/browser-frame.py get "$1"; }
[ "$(frame "$C/google-chrome/Default/Preferences")" = false ] || fail "Chrome still draws its own title bar"
[ "$(frame "$C/google-chrome/Profile 1/Preferences")" = false ] || fail "a second Chrome profile was missed"
[ "$(frame "$C/chromium/Default/Preferences")" = true ] || fail "changed the settings of a browser that is open"
grep -q '"zoom":{"level":2}' "$C/google-chrome/Default/Preferences" || fail "lost other browser settings"

# ---------- 3. a second install must be safe ----------
./install.sh --yes --skip-packages
[ "$(awk -F'\t' '$1=="xsettings" && $2=="/Net/ThemeName"' "$HOME/.local/share/zeroai-glass/settings.tsv" | wc -l)" = 1 ] \
  || fail "second install recorded the setting twice"
grep -q $'\t/Net/ThemeName\tstring\tAdwaita$' "$HOME/.local/share/zeroai-glass/settings.tsv" \
  || fail "second install replaced the saved original theme"
[ "$(get xfce4-panel /panels/panel-1/plugin-ids | grep -cx "$launcher")" = 1 ] || fail "second install added a second icon"

# ---------- 4. uninstall outside a desktop session must fail safely ----------
if env -u DISPLAY ./uninstall.sh >/dev/null 2>&1; then fail "uninstall without a desktop claimed success"; fi
[ -f "$HOME/.local/share/zeroai-glass/files.tsv" ] || fail "failed uninstall threw away the saved state"

# ---------- 5. uninstall restores everything exactly ----------
./uninstall.sh
sleep 4   # the panel restarts in the background
after=$(snapshot)
if [ "$before" != "$after" ]; then
  diff <(echo "$before") <(echo "$after") >&2 || true
  fail "the desktop is not exactly as it was before install"
fi
[ -L "$C/fontconfig/fonts.conf" ] || fail "the fonts.conf link was not restored as a link"
grep -q 'my-thunar' "$HOME/external-launchers/thunar.dockitem" || fail "the user's own launcher behind the link was not restored"
[ ! -d "$HOME/.local/share/zeroai-glass" ] || fail "saved state left active after a successful uninstall"
browsers_after=$(cat "$C/google-chrome/Default/Preferences" "$C/google-chrome/Profile 1/Preferences" "$C/chromium/Default/Preferences" | sha256sum)
[ "$browsers_before" = "$browsers_after" ] || fail "browser settings are not exactly as they were before install"

echo "PASS: customised desktop survives install, reinstall and uninstall exactly"
