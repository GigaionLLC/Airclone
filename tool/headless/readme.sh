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
in_lab() { docker run --rm --network none --cap-drop ALL --security-opt no-new-privileges "$@"; }

echo "== the sample data"
docker volume create "$sample" >/dev/null
docker run --rm --network none --user root -v "$sample:/sample" "$IMAGE" chown lab:lab /sample
in_lab -v "$sample:/sample" -v "$(hostpath "$LAB/readme"):/readme:ro" "$IMAGE" \
  bash -c 'python3 /readme/sample.py /sample && tr -d "\r" </readme/setup.sh >/sample/setup.sh && tr -d "\r" </readme/linux.sh >/sample/linux.sh'

# --- Settings, as the app stores them: which folders are open and how they look.
text() { local s="${1//\\/\\\\}"; printf '"%s"' "${s//\"/\\\"}"; }
server() { echo "{\"name\":\"Home server\",\"type\":\"sftp\",\"fs\":\"Home server:\",\"isLocal\":false,\"path\":\"$1\"}"; }
archive() { echo "{\"name\":\"Photo archive\",\"type\":\"s3\",\"fs\":\"Photo archive:\",\"isLocal\":false,\"path\":\"$1\"}"; }
trip="$(server 'Photos/Summer trip')"
one="{\"current\":0,\"tabs\":[{\"a\":$trip}]}"
split="{\"current\":0,\"tabs\":[{\"a\":$trip,\"b\":$(archive family-photos),\"side\":0}]}"
two="{\"current\":0,\"tabs\":[{\"a\":$(server Photos)},{\"a\":$(archive family-photos)}]}"

views() { # MODE EXPLORER-VIEW SIZE
  local remote scope pane="" explorer=""
  for remote in "Home server" "Photo archive"; do
    for scope in "" mac: linux:; do
      pane+=",\"$scope$remote\":{\"viewMode\":\"$1\",\"sortKey\":\"name\",\"ascending\":true,\"gridSize\":$3}"
    done
    explorer+=",\"$remote\":{\"view\":\"$2\",\"sortKey\":\"name\",\"ascending\":true}"
  done
  settings=(--pref "view_memory_v1=$(text "{${pane#,}}")" --pref "explorer_view_v1=$(text "{${explorer#,}}")"
    --pref restore_tabs=true --pref mac_enter_hint_seen=true)
}

# --- One picture: NAME LAYOUT light|dark WxH TABS SCRIPT. The run's last picture is it.
failed=0
picture() {
  local name="$1" layout="$2" theme="$3" size="$4" tabs="$5" script="$LAB/readme/$6" with="$build"
  [[ "$name" == *"$only"* ]] || return 0
  [ "$layout" != linux ] || with="$linux"
  (
    if "$LAB/run.sh" "$size" --build "$with" --name "readme-$$-$name" --out "$runs/$name" --"$theme" \
      --layout "$layout" --sample "$sample" "${settings[@]}" --pref "window_tabs_v1=$(text "$tabs")" \
      --script "$script" >"$runs/$name.log" 2>&1; then
      echo "  $name"
    else
      echo "  FAILED: $name, see $runs/$name.log" >&2; exit 1
    fi
  ) &
  waiting+=($!)
  [ "${#waiting[@]}" -lt 4 ] || finish
}
waiting=()
finish() { local p; for p in "${waiting[@]}"; do wait "$p" || failed=1; done; waiting=(); }

echo "== the pictures"
declare -A layouts=([windows]=explorer [macos]=mac [linux]=linux)
for style in windows macos linux; do
  layout="${layouts[$style]}"
  views grid large 128
  still=still.sh; sidebyside=still.sh
  if [ "$style" = linux ]; then still=still-linux.sh; sidebyside=split-linux.sh; settings+=(--pref restore_tabs=false); fi
  for theme in light dark; do
    picture "style-$style-$theme" "$layout" "$theme" 1280x800 "$one" "$still"
  done
  picture "narrow-$style" "$layout" light 620x800 "$one" "$still"
  picture "copy-$style" "$layout" light 1280x800 "$two" "copy-$style.sh"
  picture "split-$style" "$layout" light 1280x800 "$split" "$sidebyside"
done
finish

echo "== saved in $to"
in_lab -v "$(hostpath "$runs"):/runs:ro" -v "$(hostpath "$to"):/to" -v "$(hostpath "$LAB/readme"):/readme:ro" \
  "$IMAGE" python3 /readme/save.py /runs /to || failed=1
exit "$failed"
