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
import sys
from pathlib import Path

window = {"current": 0, "tabs": [{"a": {
    "name": "Local", "type": "local", "fs": sys.argv[2], "isLocal": True, "path": ""
}}]}
prefs = {
    "layout_desktop": "explorer",
    "show_experimental_layouts": True,
    "restore_tabs": True,
    "close_to_tray": False,
    "look_intro_seen": 1_000_000,
    "window_tabs_v1": json.dumps(window),
}
Path(sys.argv[1]).write_text(json.dumps({f"flutter.{k}": v for k, v in prefs.items()}))
PY

Xvfb "$DISPLAY" -screen 0 1400x900x24 -nolisten tcp >/tmp/xvfb.log 2>&1 &
timeout 10 bash -c 'until xdpyinfo >/dev/null 2>&1; do sleep 0.05; done'
# The lab normally leaves Alt+F4 unbound. These runs need a graceful exit
# to preserve state and retire rcd before the second launch.
sed -e 's/LAB_WIDTH/1280/g; s/LAB_HEIGHT/800/g' \
    -e 's|<keyboard></keyboard>|<keyboard><keybind key="A-F4"><action name="Close"/></keybind></keyboard>|' \
    /opt/lab/openbox.xml >/tmp/openbox.xml
openbox --config-file /tmp/openbox.xml >/tmp/openbox.log 2>&1 &
timeout 10 bash -c 'until xprop -root _NET_SUPPORTING_WM_CHECK | grep -q window; do sleep 0.05; done'

for temperature in cold warm; do
  log="/tmp/$temperature.log"
  /work/bundle/airclone >"$log" 2>&1 &
  app=$!
  if ! timeout 20 bash -c '
    until grep -q "airclone-startup .* content frame" "$1" &&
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
  # Let the last folder settle and the preference writer flush before closing.
  sleep 1
  window="$(xdotool search --onlyvisible --pid "$app" | tail -1)"
  timeout 5 xdotool windowactivate --sync "$window" key alt+F4
  timeout 10 bash -c 'while kill -0 "$1" 2>/dev/null; do sleep 0.05; done' _ "$app"
  wait "$app"
done
