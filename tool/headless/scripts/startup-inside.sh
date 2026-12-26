#!/usr/bin/env bash
# Each container starts one fresh-profile run and one restart in the same home.
set -euo pipefail

support="$XDG_DATA_HOME/com.gigaionllc.airclone"
sample="$HOME/Documents/Startup sample"
mkdir -p "$XDG_CONFIG_HOME/rclone" "$XDG_RUNTIME_DIR" "$support/engine" "$sample"
chmod 700 "$XDG_RUNTIME_DIR"
printf 'sample file\n' >"$sample/Read me.txt"
printf 'one more file\n' >"$sample/Notes.txt"
printf '[Sample]\ntype = alias\nremote = %s\n' "$sample" >"$XDG_CONFIG_HOME/rclone/rclone.conf"

# A bundled binary and an installed binary exercise version selection.
cp /work/bundle/rclone "$support/engine/rclone"
python3 - "$support/shared_preferences.json" "$sample" <<'PY'
import json
import os
import sys
from pathlib import Path

window = {"current": 0, "tabs": [{"a": {
    "name": "Local", "type": "local", "fs": sys.argv[2], "isLocal": True, "path": ""
}}]}
prefs = {
    "layout_desktop": os.environ.get("LAB_STARTUP_LAYOUT", "explorer"),
    "show_experimental_layouts": True,
    "restore_tabs": True,
    "close_to_tray": False,
    "look_intro_seen": 1_000_000,
    "window_tabs_v1": json.dumps(window),
}
if prefs["layout_desktop"] == "mac":
    prefs["mac_enter_hint_seen"] = True
Path(sys.argv[1]).write_text(json.dumps({f"flutter.{k}": v for k, v in prefs.items()}))
PY

size="${LAB_STARTUP_SIZE:-1280x800}"
times="${LAB_STARTUP_TIMES:-250 500 900}"
framebuffer=()
if [ -n "${LAB_STARTUP_CAPTURE:-}" ]; then
  mkdir -p /tmp/startup-frames
  framebuffer=(-fbdir /tmp/startup-frames)
fi
Xvfb "$DISPLAY" -screen 0 1400x900x24 -nolisten tcp "${framebuffer[@]}" >/tmp/xvfb.log 2>&1 &
timeout 10 bash -c 'until xdpyinfo >/dev/null 2>&1; do sleep 0.05; done'
# The lab normally leaves Alt+F4 unbound. These runs need a graceful exit
# to preserve state and retire rcd before the second launch.
sed -e "s/LAB_WIDTH/${size%x*}/g; s/LAB_HEIGHT/${size#*x}/g" \
    -e 's|<keyboard></keyboard>|<keyboard><keybind key="A-F4"><action name="Close"/></keybind></keyboard>|' \
    /opt/lab/openbox.xml >/tmp/openbox.xml
openbox --config-file /tmp/openbox.xml >/tmp/openbox.log 2>&1 &
timeout 10 bash -c 'until xprop -root _NET_SUPPORTING_WM_CHECK | grep -q window; do sleep 0.05; done'

launches=(cold warm)
# The software renderer keeps the shaders of a run for later ones. Without a run
# in between the pictures would show how long it takes to make them.
[ -z "${LAB_STARTUP_CAPTURE:-}" ] || launches=(cold prime warm)
for temperature in "${launches[@]}"; do
  log="/tmp/$temperature.log"
  /work/bundle/airclone >"$log" 2>&1 &
  app=$!
  frames=""
  if [ "$temperature" = warm ] && [ -n "${LAB_STARTUP_CAPTURE:-}" ]; then
    python3 - "$1" "$log" "$times" <<'PYTHON' &
from pathlib import Path
import re
import shutil
import sys
import time

log = Path(sys.argv[2])
limit = time.monotonic() + 10
while not re.search(rb"^airclone-startup \d+ main$", log.read_bytes(), re.M):
    if time.monotonic() >= limit:
        raise SystemExit("no Dart main timestamp")
    time.sleep(0.005)
start = time.monotonic()
for milliseconds in map(int, sys.argv[3].split()):
    deadline = start + milliseconds / 1000
    time.sleep(max(0, deadline - time.monotonic()))
    shutil.copyfile(
        "/tmp/startup-frames/Xvfb_screen0",
        f"/tmp/startup-frames/{sys.argv[1]}-{milliseconds}.xwd",
    )
PYTHON
    frames=$!
  fi
  if ! timeout 20 bash -c '
    until grep -q "airclone-startup .* content shown" "$1" &&
          grep -q "airclone-startup .* first frame rasterized" "$1" &&
          grep -q "airclone-startup .* engine ready" "$1"; do
      kill -0 "$2" || exit 1
      sleep 0.05
    done
  ' _ "$log" "$app"; then
    cat "$log" >&2
    exit 1
  fi
  awk -v prefix="$1 $temperature" '/^airclone-startup / { print prefix, $0 }' "$log"
  if [ -n "$frames" ]; then
    wait "$frames"
    for milliseconds in $times; do
      convert "xwd:/tmp/startup-frames/$1-$milliseconds.xwd" \
        -crop "${size}+0+0" +repage "/out/$1-$milliseconds.png"
    done
  fi
  if [ -n "${LAB_STARTUP_CAPTURE:-}" ]; then
    cp "$log" "/out/$1-$temperature.log"
  fi
  # Let the last folder settle and the preference writer flush before closing.
  sleep 1
  window="$(xdotool search --onlyvisible --pid "$app" | tail -1)"
  timeout 5 xdotool windowactivate --sync "$window" key alt+F4
  timeout 10 bash -c 'while kill -0 "$1" 2>/dev/null; do sleep 0.05; done' _ "$app"
  if wait "$app"; then
    continue
  else
    code=$?
    cat "$log" >&2
    exit "$code"
  fi
done
