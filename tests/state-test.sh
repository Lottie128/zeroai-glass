#!/usr/bin/env bash
# lib/state.sh with XFCE answering in another language: lists must still be read and restored correctly.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
# a stand-in xfconf-query that stores values in files and translates its messages unless LC_ALL=C
cat > "$work/bin/xfconf-query" <<'STUB'
#!/usr/bin/env bash
store=${STUB_STORE:?}; ch="" prop="" args=() mode=get
while [ $# -gt 0 ]; do
  case $1 in
    -c) ch=$2; shift ;; -p) prop=$2; shift ;; -n|-a) ;; -t) shift ;; -s) mode=set; args+=("$2"); shift ;;
    -r) mode=reset ;; -R) ;; -l) mode=list ;;
  esac; shift
done
f="$store/$ch$(echo "$prop" | tr / _)"
case $mode in
  set) printf '%s\n' "${args[@]}" > "$f" ;;
  reset) rm -f "$f" ;;
  list) ls "$store" ;;
  get) [ -f "$f" ] || exit 1
       if [ "$(wc -l < "$f")" -gt 1 ]; then
         if [ "${LC_ALL:-}" = C ]; then echo "Value is an array with $(wc -l < "$f") items:"; else echo "La valeur est un tableau de $(wc -l < "$f") éléments :"; fi
         echo; cat "$f"
       else cat "$f"; fi ;;
esac
STUB
chmod +x "$work/bin/xfconf-query"
export PATH="$work/bin:$PATH" STUB_STORE="$work/store" HOME="$work/home" LANG=fr_FR.UTF-8 LC_ALL=fr_FR.UTF-8
mkdir -p "$STUB_STORE" "$HOME"
# shellcheck source=../lib/state.sh
. lib/state.sh
state_init
printf '%s\n' 1 2 3 4 > "$STUB_STORE/xfce4-panel_panels_panel-1_plugin-ids"
[ "$(get_array xfce4-panel /panels/panel-1/plugin-ids)" = "1 2 3 4" ] || { echo "FAIL: translated list header not handled"; exit 1; }
set_array xfce4-panel /panels/panel-1/plugin-ids int 1 9 4
grep -q $'\t1 2 3 4$' "$ARRAYS" || { echo "FAIL: saved list is wrong: $(cat "$ARRAYS")"; exit 1; }
read -r -a values <<< "$(cut -f4 "$ARRAYS")"
write_array xfce4-panel /panels/panel-1/plugin-ids int "${values[@]}"
[ "$(get_array xfce4-panel /panels/panel-1/plugin-ids)" = "1 2 3 4" ] || { echo "FAIL: list not restored"; exit 1; }
echo "PASS: lists are read, saved and restored with translated XFCE messages"
