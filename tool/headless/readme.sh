#!/usr/bin/env bash
# Takes the pictures of the README again, into docs/screenshots/.
#
#   readme.sh BUILD [options]
#     --linux BUILD    another build for the Linux Style pictures
#     --only TEXT      just the pictures with TEXT in their name
#     --out DIR        default docs/screenshots
#
# BUILD is a name given to build.sh. The clouds, files and photos are made up:
# readme/sample.py draws them, readme/setup.sh sets up the clouds. dev/headless-lab.md
# "The pictures of the README" says how to add one.
source "$(dirname "$0")/common.sh"

usage() { sed -n '2,/^source/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 2; }
[ $# -ge 1 ] && [[ "$1" != -* ]] || usage
build="$1"; linux="$1"; shift
only="" to="$LAB/../../docs/screenshots"
while [ $# -gt 0 ]; do
  [ $# -ge 2 ] || usage
  case "$1" in
    --linux) linux="$2" ;;
    --only) only="$2" ;;
    --out) to="$2" ;;
    *) usage ;;
  esac
  shift 2
done
mkdir -p "$to"; to="$(cd "$to" && pwd)"

runs="$LAB/out/readme"
rm -rf "$runs"; mkdir -p "$runs"
# Other runs share the lab, so everything here has "readme" and this number in its name.
sample="$PREFIX-readme-sample-$$"
trap 'docker volume rm -f "$sample" >/dev/null 2>&1 || true' EXIT
in_lab() { docker run --rm "${limit[@]}" --memory "$(memory 6g)" --network none --cap-drop ALL --security-opt no-new-privileges "$@"; }

echo "== the sample data"
docker volume create "$sample" >/dev/null
docker run --rm "${limit[@]}" --network none --user root -v "$sample:/sample" "$IMAGE" chown lab:lab /sample
in_lab -v "$sample:/sample" -v "$(hostpath "$LAB/readme"):/readme:ro" "$IMAGE" \
  bash -c 'python3 /readme/sample.py /sample && tr -d "\r" </readme/setup.sh >/sample/setup.sh'

# --- Settings, as the app stores them: which folders are open and how they look.
text() { local s="${1//\\/\\\\}"; printf '"%s"' "${s//\"/\\\"}"; }
server() { echo "{\"name\":\"Home server\",\"type\":\"sftp\",\"fs\":\"Home server:\",\"isLocal\":false,\"path\":\"$1\"}"; }
archive() { echo "{\"name\":\"Photo archive\",\"type\":\"s3\",\"fs\":\"Photo archive:\",\"isLocal\":false,\"path\":\"$1\"}"; }
trip="$(server 'Photos/Summer trip')"
one="{\"current\":0,\"tabs\":[{\"a\":$trip}]}"
split="{\"current\":0,\"tabs\":[{\"a\":$trip,\"b\":$(archive family-photos),\"side\":0}]}"
same="{\"current\":0,\"tabs\":[{\"a\":$(archive family-photos/2023)},{\"a\":$trip}]}"
sync="{\"current\":0,\"tabs\":[{\"a\":$trip},{\"a\":$(archive family-photos)}]}"
best="{\"current\":0,\"tabs\":[{\"a\":$(archive best-of-summer)}]}"
home='{"current":0,"tabs":[{}]}'
two="{\"current\":0,\"tabs\":[{\"a\":$(server Photos)},{\"a\":$(archive family-photos)}]}"

# Large thumbnails in both clouds, as each style remembers them.
pane="" explorer=""
for remote in "Home server" "Photo archive"; do
  for scope in "" mac: linux:; do
    pane+=",\"$scope$remote\":{\"viewMode\":\"grid\",\"sortKey\":\"name\",\"ascending\":true,\"gridSize\":128}"
  done
  explorer+=",\"$remote\":{\"view\":\"large\",\"sortKey\":\"name\",\"ascending\":true}"
done
settings=(--pref "view_memory_v1=$(text "{${pane#,}}")" --pref "explorer_view_v1=$(text "{${explorer#,}}")"
  --pref restore_tabs=true --pref mac_enter_hint_seen=true)

# --- One picture: NAME LAYOUT light|dark TABS SCRIPT. The run's last picture is it.
failed=0
picture() {
  local name="$1" layout="$2" theme="$3" tabs="$4" script="$LAB/readme/$5" with="$build"
  [[ "$name" == *"$only"* ]] || return 0
  [ "$layout" != linux ] || with="$linux"
  if "$LAB/run.sh" 1280x800 --build "$with" --name "readme-$$-$name" --out "$runs/$name" --"$theme" \
    --layout "$layout" --sample "$sample" "${settings[@]}" --pref "window_tabs_v1=$(text "$tabs")" \
    --script "$script" >"$runs/$name.log" 2>&1; then
    echo "  $name"
  else
    echo "  FAILED: $name, see $runs/$name.log" >&2; failed=1
  fi
}

echo "== the pictures"
for theme in light dark; do
  picture "style-windows-$theme" explorer "$theme" "$one" still.sh
  picture "style-macos-$theme" mac "$theme" "$one" still.sh
  picture "style-linux-$theme" linux "$theme" "$one" still-linux.sh
  picture "two-folders-$theme" explorer "$theme" "$split" still.sh
  picture "transfers-$theme" mac "$theme" "$two" transfers.sh
done
picture quick-connect explorer light "$home" quick-connect.sh
picture conflict-guard explorer light "$same" same-name.sh
picture sync-dry-run explorer light "$sync" sync.sh
picture thumbnails-grid explorer light "$best" still.sh

echo "== saved in $to"
in_lab -v "$(hostpath "$runs"):/runs:ro" -v "$(hostpath "$to"):/to" -v "$(hostpath "$LAB/readme"):/readme:ro" \
  "$IMAGE" python3 /readme/save.py /runs /to || failed=1
exit "$failed"
