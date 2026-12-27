#!/usr/bin/env bash
# Starts a built app on its own virtual display, with sample data.
#
#   run.sh WxH [options]
#     --build NAME                 which build (default main)
#     --name NAME                  name of this run (default: made up)
#     --light | --dark             default light
#     --layout NAME                explorer (default), mac, linux or airclone
#     --text-scale N               the desktop's text size, e.g. 1.5
#     --ui-scale N                 Airclone's own Interface size, e.g. 1.25
#     --pref KEY=JSON              any other stored setting; may be repeated
#     --screen WxH                 the display, for resizing (default 2560x1600)
#     --sample VOLUME              other sample data: a Docker volume with a setup.sh
#     --script FILE                run it, save a contact sheet, then stop
#     --keep                       leave the app running after the script
#     --out DIR                    default tool/headless/out/<name>
#
# Without --script the app stays up: act.sh NAME ..., and act.sh NAME stop.
source "$(dirname "$0")/common.sh"

usage() { sed -n '2,/^source/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 2; }
[[ "${1:-}" =~ ^[0-9]+x[0-9]+$ ]] || usage
size="$1"; shift
build=main name="" theme=light layout=explorer text=1.0 ui="" prefs="" screen=2560x1600 script="" keep="" out="" sample=()
while [ $# -gt 0 ]; do
  case "$1" in
    --light|--dark) theme="${1#--}"; shift; continue ;;
    --keep) keep=1; shift; continue ;;
  esac
  [ $# -ge 2 ] || usage
  case "$1" in
    --build) build="$2" ;;
    --name) name="$2" ;;
    --layout) layout="$2" ;;
    --text-scale) text="$2" ;;
    --ui-scale) ui="$2" ;;
    --pref) prefs+="$2"$'\n' ;;
    --screen) screen="$2" ;;
    --sample) sample=(-v "$2:/sample:ro") ;;
    --script) script="$2" ;;
    --out) out="$2" ;;
    *) usage ;;
  esac
  shift 2
done
[[ "$layout" =~ ^(explorer|mac|linux|airclone)$ ]] || usage
[ -z "$script" ] || [ -r "$script" ] || die "no such script: $script"
name="${name:-run-$(date +%H%M%S)-$RANDOM}"
usable_name "$name"; usable_name "$build"
docker volume inspect "$PREFIX-build-$build" >/dev/null 2>&1 || die "no build called $build, use build.sh first"

out="${out:-$LAB/out/$name}"
mkdir -p "$out"
[ -z "$(ls -A "$out")" ] || die "not empty, choose another --name or --out: $out"
out="$(cd "$out" && pwd)"

box="$PREFIX-run-$name"
docker run -d --rm --init --name "$box" "${limit[@]}" \
  --network none --cap-drop ALL --security-opt no-new-privileges \
  --shm-size 256m --memory "$(memory 6g)" \
  -v "$PREFIX-build-$build:/work:ro" -v "$PREFIX-shaders:/shaders" -v "$(hostpath "$out"):/out" "${sample[@]}" \
  -e HOME=/home/sample -e DISPLAY=:99 -e LIBGL_ALWAYS_SOFTWARE=1 -e GALLIUM_DRIVER=llvmpipe \
  -e MESA_SHADER_CACHE_DIR=/shaders \
  -e GDK_BACKEND=x11 -e NO_AT_BRIDGE=1 -e GSETTINGS_BACKEND=keyfile \
  -e XDG_CONFIG_HOME=/home/sample/.config -e XDG_DATA_HOME=/home/sample/.local/share \
  -e XDG_CACHE_HOME=/home/sample/.cache -e XDG_RUNTIME_DIR=/tmp/xdg-runtime \
  -e LAB_SIZE="$size" -e LAB_SCREEN="$screen" -e LAB_LAYOUT="$layout" -e LAB_THEME="$theme" \
  -e LAB_TEXT_SCALE="$text" -e LAB_UI_SCALE="$ui" -e LAB_PREFS="$prefs" \
  "$IMAGE" bash /opt/lab/start.sh >/dev/null
stop() { docker rm -f "$box" >/dev/null 2>&1 || true; }
trap '[ $? = 0 ] || [ -n "$keep" ] || stop' EXIT

docker exec "$box" bash /opt/lab/act.sh ready "${size%x*}" "${size#*x}"
if [ -z "$script" ]; then
  echo "running: $name   pictures: $out"
  exit 0
fi

cp "$script" "$out/script.sh"
code=0
docker exec "$box" bash /opt/lab/act.sh --script /out/script.sh 2>&1 | tee "$out/log.txt" || code=$?
[ -n "$keep" ] || stop
echo "pictures: $out"
exit "$code"
