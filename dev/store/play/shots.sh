#!/usr/bin/env bash
# Capture the Google Play tablets on the emulator host. See README.md here.

play_scenes() {
  local scene
  for scene in 01-main 02-split 03-macos-style 04-linux-style 05-transfers 06-dark; do
    if [ "$scene" != 04-linux-style ] || [ "$PLAY_LINUX" = 1 ]; then
      printf '%s\n' "$scene"
    fi
  done
}

play_caption() {
  case "$1" in
    01-main) echo 'All your clouds in one app' ;;
    02-split) echo 'See two clouds at once with Split' ;;
    03-macos-style) echo 'Switch to macOS Style' ;;
    04-linux-style) echo 'Switch to Linux Style' ;;
    05-transfers) echo 'See how far every copy is' ;;
    06-dark) echo 'Light or dark, as you like' ;;
    *) return 2 ;;
  esac
}

play_sizes() {
  printf '%s\n' 'tablet-10in tablet10 2080x1172 240' 'tablet-7in tablet7 1560x880 180'
}

play_preferences() {
  "${PLAY_PYTHON:-python3}" - "$1" "$2" <<'PY'
import json
import sys
from xml.etree import ElementTree as ET

scene, output = sys.argv[1:]
home, archive = "Home server", "Photo archive"

def place(name, path=""):
    return dict(name=name, type="sftp" if name == home else "webdav",
                fs=f"{name}:", isLocal=False, path=path)

layout = {"03-macos-style": "mac", "04-linux-style": "linux"}.get(scene, "explorer")
gallery = {"a": place(archive, "Best of summer")}
tabs = [gallery]
if scene == "02-split":
    tabs = [{"a": place(home, "Photos/Summer trip"),
             "b": place(archive, "Summer trip"), "side": 1}]
elif scene == "05-transfers":
    tabs += [{"a": place(home)}, {"a": place(archive)}]

view = dict(sortKey="name", ascending=True)
prefs = {
    "layout_tablet": layout,
    "layout_desktop": layout,
    "themeMode": "dark" if scene == "06-dark" else "light",
    "look_intro_seen": 1_000_000,
    "restore_tabs": True,
    "mac_enter_hint_seen": True,
    "recents_enabled": False,
    "explorer_view_v1": json.dumps({name: dict(view, view="large") for name in (home, archive)}),
    "view_memory_v1": json.dumps({
        scope + name: dict(view, viewMode="grid", gridSize=112 if scope == "linux:" else 128)
        for scope in ("", "mac:", "linux:") for name in (home, archive)
    }),
    "window_tabs_v1": json.dumps({"current": 0, "tabs": tabs}),
}
# Omit fold memory so the real 1.3.1 first-start defaults apply.
root = ET.Element("map")
for key, value in prefs.items():
    attr = {"name": f"flutter.{key}"}
    if isinstance(value, bool):
        ET.SubElement(root, "boolean", attr | {"value": str(value).lower()})
    elif isinstance(value, int):
        ET.SubElement(root, "long", attr | {"value": str(value)})
    else:
        ET.SubElement(root, "string", attr).text = value
ET.ElementTree(root).write(output, encoding="utf-8", xml_declaration=True)
PY
}

play_adb() {
  timeout 35 "$ADB" -s "$SERIAL" "$@"
}

play_seed() {
  local prefs="$1" base="/data/user/0/$PKG" owner context
  play_adb shell am force-stop --user 0 "$PKG"
  play_adb shell pm clear --user 0 "$PKG" | tr -d '\r' | grep -qx 'Success'
  owner=$(play_adb shell stat -c '%u:%g' "$base" | tr -d '\r')
  [[ "$owner" =~ ^[0-9]+:[0-9]+$ ]]
  context=$(play_adb shell ls -Zd "$base" | awk '{print $1}')
  [[ "$context" =~ ^u:object_r:[a-z_]+:s0(:c[0-9]+(,c[0-9]+)*)?$ ]]

  play_adb shell mkdir -p "$base/files" "$base/shared_prefs"
  play_adb shell -T "cat > '$base/files/rclone.conf'" < "$PLAY_RUN/rclone.conf"
  play_adb shell -T "cat > '$base/shared_prefs/FlutterSharedPreferences.xml'" < "$prefs"
  local files=("$base/files/rclone.conf" "$base/shared_prefs/FlutterSharedPreferences.xml")
  play_adb shell chown "$owner" "$base/files" "$base/shared_prefs" "${files[@]}"
  play_adb shell chcon "$context" "$base/files" "$base/shared_prefs" "${files[@]}"
  play_adb shell chmod 700 "$base/files" "$base/shared_prefs"
  play_adb shell chmod 600 "${files[@]}"
  play_adb shell appops set "$PKG" MANAGE_EXTERNAL_STORAGE allow
  # A first copy would otherwise open the notification prompt over the app.
  play_adb shell pm grant --user 0 "$PKG" android.permission.POST_NOTIFICATIONS
}

play_status_bar() {
  play_adb shell settings put global sysui_demo_allowed 1
  local prefix=(shell am broadcast -a com.android.systemui.demo -e command)
  # A density change keeps the old demo icons; leave demo mode before entering.
  play_adb "${prefix[@]}" exit
  sleep 1
  play_adb "${prefix[@]}" enter
  play_adb "${prefix[@]}" clock -e hhmm 0930
  play_adb "${prefix[@]}" battery -e level 100 -e plugged false
  play_adb "${prefix[@]}" network -e wifi show -e level 4 -e fully true -e mobile hide
  play_adb "${prefix[@]}" notifications -e visible false
}

play_copy_folder() {
  local name="$1" xy x y
  ui_tap_text "Home server" exact || return
  ui_wait_text "File folder, $name" 20 || return
  xy=$(ui_xy_text "File folder, $name" exact) || return
  read -r x y <<< "$xy"
  play_adb shell input swipe "$x" "$y" "$x" "$y" 850 || return
  ui_tap_text "Copy" exact || ui_tap_text "Copy" contains || return
  ui_tap_text "Photo archive" exact || return
  ui_wait_text 'Read me.txt' 20 || return
  ui_tap_text "Paste" exact || ui_tap_text "Paste" contains
}

play_transfers() {
  play_copy_folder Music || return
  local song="Evening by the lake.mp3"
  local deadline=$((SECONDS + 30))
  until cmp -s "$PLAY_RUN/kit/cloud-a/Music/$song" "$PLAY_RUN/kit/cloud-b/Music/$song"; do
    [ "$SECONDS" -lt "$deadline" ] || return 1
    sleep 1
  done
  play_copy_folder Films || return
  ui_tap_text "Best of summer" exact || return
  if ! ui_dump || ! python3 "$UI_PY" has "$UI_XML" "Copying Films"; then
    ui_tap_text "Transfers" contains || return
  fi
  ui_wait_text "Copying Films" 25 && ui_wait_text "Copied Music" 12 || return
  # The picture shows a copy well under way, not one that has just started.
  local percent deadline=$((SECONDS + 60))
  while [ "$SECONDS" -lt "$deadline" ]; do
    if ui_dump; then
      percent=$(grep -oE 'Copying Films&#10;[^"]*&#10;[0-9]+%' "$UI_XML" |
        grep -oE '[0-9]+%$' | tr -d '%' | head -1) || percent=
      if [ -n "$percent" ] && [ "$percent" -ge 20 ] && [ "$percent" -le 60 ]; then
        return 0
      fi
    fi
    sleep 2
  done
  echo "error: the copy of Films was not between 20% and 60% in time" >&2
  return 1
}

play_scroll_side_bar() {
  # The listing shows the clouds, so scroll the side bar to its end.
  local w="${1%x*}" h="${1#*x}" x
  x=$((w * 5 / 100))
  for _ in 1 2 3; do
    play_adb shell input swipe "$x" "$((h * 80 / 100))" "$x" "$((h * 30 / 100))" 600
    sleep 1
  done
}

play_scene() {
  local scene="$1" device="$2" size="$3" prefs="$PLAY_RUN/$1.xml"
  play_preferences "$scene" "$prefs"
  play_seed "$prefs"
  launch_app
  # If the restored gallery is missing, a home or error page is not a capture.
  ui_wait_text "At the pier.jpg" 45 || return
  if [ "$scene" = 02-split ]; then ui_wait_text "Postcards" 15 || return; fi
  play_scroll_side_bar "$size"
  if [ "$scene" = 05-transfers ]; then play_transfers || return; else sleep 5; fi
  play_status_bar > "$OUT/status-bar.log"
  sleep 1
  local shot="$PLAY_OUT/raw/$device/$scene.png"
  screenshot "$scene"
  "${PLAY_PYTHON:-python3}" - "$SHOT_DIR/$scene.png" "$size" <<'PY'
import sys
from PIL import Image

with Image.open(sys.argv[1]) as image:
    expected = tuple(map(int, sys.argv[2].split("x")))
    if image.size != expected or image.format != "PNG":
        sys.exit(f"Expected a {sys.argv[2]} PNG, got {image.size} {image.format}")
    image.verify()
PY
  cp "$SHOT_DIR/$scene.png" "$shot"
}

emulator_check_job() (
  # The harness starts and stops the emulator. Scope the fixtures and server
  # processes to this subshell, and preserve the harness's diagnostics on failure.
  set -Eeuo pipefail
  if [ "${APK_VERSION_NAME:-}" != 1.3.1 ] || [ "${APK_VERSION_CODE:-}" != 4174 ]; then
    echo "error: expected the installed Airclone 1.3.1 x86_64 APK (versionCode 4174)" >&2
    exit 1
  fi
  # adbd restarts as root and may drop the first request.
  local try
  for try in 1 2 3 4 5; do
    play_adb root || true
    play_adb wait-for-device || true
    [ "$(play_adb shell id -u | tr -d '\r')" != 0 ] || break
    sleep 3
  done
  if [ "$(play_adb shell id -u | tr -d '\r')" != 0 ] ||
     [ "$(play_adb shell am get-current-user | tr -d '\r')" != 0 ]; then
    echo "error: the disposable AVD must support adb root and run Android user 0" >&2
    exit 1
  fi

  PLAY_RUN=$(mktemp -d "$PLAY_OUT/.demo.XXXXXXXX")
  local servers=
  trap 'if [ -n "$servers" ]; then kill "$servers" 2>/dev/null || true; wait "$servers" 2>/dev/null || true; fi; rm -rf -- "$PLAY_RUN"' EXIT
  mkdir "$PLAY_RUN/kit"
  cp -a "$PLAY_KIT/"{cloud-a,cloud-b,times.tsv} "$PLAY_RUN/kit/"
  TZ=UTC bash "$PLAY_KIT/set-times.sh" "$PLAY_RUN/kit"
  sed 's/@HOST@/10.0.2.2/g' "$PLAY_KIT/rclone.server.conf" > "$PLAY_RUN/rclone.conf"

  mkdir "$PLAY_RUN/kit/cloud-a/Films"
  truncate -s 60MiB "$PLAY_RUN/kit/cloud-a/Films/Harbour tour.mp4"
  truncate -s 75MiB "$PLAY_RUN/kit/cloud-a/Films/Day at the lake.mp4"
  truncate -s 90MiB "$PLAY_RUN/kit/cloud-a/Films/Mountain hike.mp4"
  TZ=UTC touch -t 202608021930 "$PLAY_RUN/kit/cloud-a/Films" "$PLAY_RUN/kit/cloud-a/Films/"*.mp4

  # Refuse to borrow another process's listeners.
  python3 - <<'PYTHON'
import socket

for port in (8022, 8023):
    with socket.socket() as sock:
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        sock.bind(("127.0.0.1", port))
PYTHON
  env -i PATH="$PATH" LISTEN=127.0.0.1 BWLIMIT=2M \
    bash "$PLAY_KIT/serve.sh" "$PLAY_RCLONE" "$PLAY_RUN/kit" > "$OUT/demo-servers.log" 2>&1 &
  servers=$!
  python3 - <<'PYTHON'
import socket
import time
from urllib.request import ProxyHandler, build_opener

opener = build_opener(ProxyHandler({}))
deadline = time.monotonic() + 10
while True:
    try:
        with socket.create_connection(("127.0.0.1", 8022), timeout=1) as connection:
            if not connection.recv(64).startswith(b"SSH-"):
                raise OSError("demo SFTP did not send its SSH banner")
        with opener.open("http://127.0.0.1:8023/Read%20me.txt", timeout=1) as response:
            if response.status != 200:
                raise OSError("demo WebDAV did not serve the fixture")
        break
    except OSError:
        if time.monotonic() >= deadline:
            raise
        time.sleep(0.2)
PYTHON
  kill -0 "$servers"

  play_adb shell input keyevent 82
  play_adb shell settings put system accelerometer_rotation 0
  play_adb shell settings put system user_rotation 0
  local device frame size density scene
  while read -r device frame size density; do
    play_adb shell wm size "$size" < /dev/null
    play_adb shell wm density "$density" < /dev/null
    mkdir -p "$PLAY_OUT/raw/$device" "$PLAY_OUT/store-ready/$device"
    # Use a separate fixture destination for each size's transfer sequence.
    rm -rf -- "$PLAY_RUN/kit/cloud-b/Music" "$PLAY_RUN/kit/cloud-b/Films"
    while read -r scene; do
      say "$device $scene"
      # adb shell reads stdin, which here is the scene list of this loop.
      play_scene "$scene" "$device" "$size" < /dev/null
      "${PLAY_PYTHON:-python3}" "$PLAY_ROOT/dev/store/frame.py" --device "$frame" \
        --caption "$(play_caption "$scene")" "$PLAY_OUT/raw/$device/$scene.png" \
        "$PLAY_OUT/store-ready/$device/$scene.png"
    done < <(play_scenes)
  done < <(play_sizes)
  while read -r device frame size density; do
    while read -r scene; do
      if [ ! -s "$PLAY_OUT/store-ready/$device/$scene.png" ]; then
        echo "error: no picture for $device $scene" >&2
        exit 1
      fi
    done < <(play_scenes)
  done < <(play_sizes)
)

play_main() {
  set -euo pipefail
  local apk='' dry=0
  export PLAY_ROOT PLAY_KIT='' PLAY_OUT='' PLAY_RCLONE='' PLAY_LINUX=0
  PLAY_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd -P)
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --apk) apk="${2:?--apk needs a file}"; shift 2 ;;
      --kit) PLAY_KIT="${2:?--kit needs a directory}"; shift 2 ;;
      --out) PLAY_OUT="${2:?--out needs a directory}"; shift 2 ;;
      --rclone) PLAY_RCLONE="${2:?--rclone needs an executable}"; shift 2 ;;
      --include-linux) PLAY_LINUX=1; shift ;;
      --dry-run) dry=1; shift ;;
      -h|--help)
        echo 'usage: shots.sh --apk FILE --kit DIR --out NEW_DIR [--rclone FILE] [--include-linux] [--dry-run]'
        return 0 ;;
      *) echo "error: unknown option $1" >&2; return 2 ;;
    esac
  done
  if [ ! -f "$apk" ] || [ -z "$PLAY_KIT" ] || [ -z "$PLAY_OUT" ]; then
    echo "error: supply --apk FILE, --kit DIR and --out NEW_DIR" >&2
    return 2
  fi
  if [ -e "$PLAY_OUT" ] || [ -L "$PLAY_OUT" ]; then
    echo "error: --out must be a new directory" >&2
    return 2
  fi
  PLAY_KIT=$(cd "$PLAY_KIT" && pwd -P)
  local file
  for file in cloud-a cloud-b times.tsv rclone.server.conf serve.sh set-times.sh; do
    [ -r "$PLAY_KIT/$file" ] || { echo "error: demo kit is missing $file" >&2; return 2; }
  done
  local sha=d8a78f419d2e14b0a732bb0934f0ea28f7d76c20a36345bf609a79b54b5ef6c4
  printf '%s  %s\n' "$sha" "$apk" | sha256sum --check --status ||
    { echo "error: APK SHA-256 mismatch" >&2; return 2; }

  if [ "$dry" = 1 ]; then
    mkdir -p "$PLAY_OUT/preferences"
    local device frame size density scene
    while read -r device frame size density; do
      while read -r scene; do
        printf '%s\t%s\t%s\t%s\t%s\n' "$device" "$size" "$density" "$scene" "$(play_caption "$scene")"
        play_preferences "$scene" "$PLAY_OUT/preferences/$scene.xml"
      done < <(play_scenes)
    done < <(play_sizes)
    return
  fi

  [ "$(date -u +%H)" != 07 ] || { echo "error: emulator unavailable 07:00–08:00 UTC" >&2; return 2; }
  local harness="$PLAY_ROOT/dev/android/emulator-check.sh"
  if ! grep -q -- '--apk-sha256' "$harness"; then
    echo "error: emulator-check.sh needs the local APK support from da9023b7" >&2
    return 2
  fi
  PLAY_RCLONE=$(command -v "${PLAY_RCLONE:-rclone}") ||
    { echo "error: use --rclone FILE or put rclone on PATH" >&2; return 2; }
  PLAY_RCLONE=$(realpath "$PLAY_RCLONE")
  "${PLAY_PYTHON:-python3}" -c 'import PIL'
  local now cutoff
  now=$(date -u +%s)
  cutoff=$(date -u -d 'today 07:00' +%s)
  if [ "$now" -ge "$cutoff" ]; then cutoff=$(date -u -d 'tomorrow 07:00' +%s); fi
  if [ "$((cutoff - now))" -le 45 ]; then
    echo "error: too close to the 07:00 UTC emulator cutoff" >&2
    return 2
  fi
  mkdir -p "$PLAY_OUT"
  PLAY_OUT=$(cd "$PLAY_OUT" && pwd -P)
  # Leave time for cleanup before the window. Only the AVD and Xvfb are stopped.
  CHECK_OUT="$PLAY_OUT/logs" EMULATOR_CHECK_JOB="$(realpath "${BASH_SOURCE[0]}")" \
    EMULATOR_SERIAL=emulator-5554 timeout --kill-after=30s "$((cutoff - now - 45))" \
      bash "$harness" airclone_tab host --apk "$apk" --apk-sha256 "$sha"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  play_main "$@"
fi
