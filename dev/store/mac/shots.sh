#!/usr/bin/env bash
# Takes the pictures of the sandboxed Mac app. After prepare.sh, on a CI Mac:
#
#   bash shots.sh APP KIT RCLONE OUT SCENES
#
# KIT is a checkout of the branch store-demo-kit. SCENES is a file of steps, plain
# bash, with the commands of this file (scenes.sh is the set of the store). One
# scene that fails does not stop the others.
#
# The settings are put in the app's own place (its container) while it is closed,
# so that a scene starts with the right look, folders and view, and needs few clicks.
set -uo pipefail
[ -n "${CI:-}" ] || { echo "only on a CI Mac" >&2; exit 2; }
APP="$1"; KIT="$(cd "$2" && pwd)"; RCLONE="$3"; OUT="$(cd "$4" && pwd)"; SCENES="$5"
source "$OUT/env.sh"
PROC="$APP/Contents/MacOS/Airclone"
DATA="$HOME/Library/Containers/com.gigaionllc.airclone/Data"
PLIST="$DATA/Library/Preferences/com.gigaionllc.airclone"
export TZ=America/New_York

# The window, in points. frame.py puts a picture of up to 2304x1304 pixels in 1:1.
# Without a Retina display it is as large as the display takes, with a larger
# Interface size, so that the same things are on it.
if [ -n "$VDISPLAY" ]; then WIN_W=1152 WIN_H=652 SCALE=1.07 LAB=2056; else WIN_W=1840 WIN_H=1024 SCALE=1.71 LAB=1286; fi
WIN_X=$(((SCREEN_W - WIN_W) / 2)) WIN_Y=$(((SCREEN_H - WIN_H) / 2 + 10))

say() { echo "[$(date +%H:%M:%S)] $*"; }

# --- the clouds
SERVER=""
serve() { # [speed]    starts them again, at that speed (after the first 4 MB, rclone's burst)
  [ -z "$SERVER" ] || { kill "$SERVER" 2>/dev/null; wait "$SERVER" 2>/dev/null; }
  pkill -f "^$RCLONE serve" 2>/dev/null; sleep 0.3
  BWLIMIT="${1:-off}" bash "$KIT/serve.sh" "$RCLONE" "$KIT" >>"$OUT/serve.log" 2>&1 &
  SERVER=$!
  for _ in $(seq 40); do nc -z 127.0.0.1 8022 2>/dev/null && nc -z 127.0.0.1 8023 2>/dev/null && return; sleep 0.25; done
  say "the clouds do not answer"; tail -5 "$OUT/serve.log"
}
fresh_kit() { git -C "$KIT" checkout -q . && git -C "$KIT" clean -fdq && bash "$KIT/set-times.sh"; }

# --- the app
running() { pgrep -f "$PROC" >/dev/null; }
quit() {
  running || return 0
  pkill -f "$PROC"
  for _ in $(seq 40); do running || return 0; sleep 0.25; done
  pkill -9 -f "$PROC"; sleep 1
}
open_app() { # [arguments]
  open -n "$APP" --args "$@"
  for _ in $(seq 60); do window >/dev/null && break; sleep 0.5; done
  window >/dev/null || { say "no window"; "$TOOLS/screen" windows; return 1; }
  "$TOOLS/screen" place Airclone "$WIN_X" "$WIN_Y" "$WIN_W" "$WIN_H" || say "the window was not placed"
  sleep 5 # "Starting Airclone", then the folders
  say "window: $("$TOOLS/screen" windows Airclone | head -3 | tr '\n' ';')"
}
window() { "$TOOLS/screen" windows Airclone | awk '$2 == 0 && $5 > 300 { print $1; f = 1; exit } END { exit !f }'; }

pref() { # KEY TYPE VALUE
  defaults write "$PLIST" "flutter.$1" "-$2" "$3" || say "setting $1 not written"
}
text() { local s="${1//\\/\\\\}"; printf '"%s"' "${s//\"/\\\"}"; }
place() { # CLOUD PATH, as a tab remembers it
  local type=sftp; [ "$1" != "Photo archive" ] || type=webdav
  echo "{\"name\":\"$1\",\"type\":\"$type\",\"fs\":\"$1:\",\"isLocal\":false,\"path\":\"$2\"}"
}
one() { echo "{\"current\":0,\"tabs\":[{\"a\":$1}]}"; }
two() { echo "{\"current\":0,\"tabs\":[{\"a\":$1,\"b\":$2,\"side\":0}]}"; }
views() { # large|details for both clouds; a second one for the archive
  local grid pane="" explorer="" remote v
  for remote in "Home server" "Photo archive"; do
    v="$1"; [ "$remote" = "Home server" ] || v="${2:-$1}"
    if [ "$v" = details ]; then grid=list; else grid=grid; fi
    [ -z "${COLUMNS_VIEW:-}" ] || grid=columns
    for scope in "" mac: linux:; do
      pane+=",\"$scope$remote\":{\"viewMode\":\"$grid\",\"sortKey\":\"name\",\"ascending\":true,\"gridSize\":${GRID:-128}}"
    done
    explorer+=",\"$remote\":{\"view\":\"$v\",\"sortKey\":\"name\",\"ascending\":true}"
  done
  pref view_memory_v1 string "{${pane#,}}"
  pref explorer_view_v1 string "{${explorer#,}}"
}
seed() { # explorer|mac|linux light|dark TABS
  quit
  defaults delete "$PLIST" >/dev/null 2>&1
  mkdir -p "$DATA/Library/Application Support/com.gigaionllc.airclone"
  sed 's|@HOST@|127.0.0.1|' "$KIT/rclone.server.conf" >"$DATA/Library/Application Support/com.gigaionllc.airclone/rclone.conf"
  pref look_intro_seen int 1000000
  pref layout_desktop string "$1"
  pref themeMode string "$2"
  pref interface_scale float "$SCALE"
  pref restore_tabs bool true
  pref window_tabs_v1 string "$3"
  if [ "$2" = dark ]; then "$TOOLS/screen" dark on; else "$TOOLS/screen" dark off; fi
  views "${VIEW:-large}" "${VIEW2:-}"
}

# --- mouse and keys. A point is one of the headless lab (tool/headless), where the
# clicks were worked out: run.sh 2304x1248 --ui-scale 2.2 is this window without its
# title bar, in pixels: about two to a point (LAB is that number, times 1000).
TITLE="${TITLE:-32}"
at() { echo "$((WIN_X + $1 * 1000 / LAB)),$((WIN_Y + TITLE + $2 * 1000 / LAB))"; }
click() { cliclick "c:$(at "$1" "$2")"; sleep 0.6; }
double() { cliclick "dc:$(at "$1" "$2")"; sleep 0.6; }
right() { cliclick "rc:$(at "$1" "$2")"; sleep 0.8; }
away() { cliclick "m:$((SCREEN_W - 3)),$((SCREEN_H - 3))"; } # nothing is lit up, no tooltip
drag() { cliclick -w 60 "dd:$(at "$1" "$2")" "dm:$(at "$(((2 * $1 + $3) / 3))" "$(((2 * $2 + $4) / 3))")" "dm:$(at "$(((2 * $3 + $1) / 3))" "$(((2 * $4 + $2) / 3))")" "du:$(at "$3" "$4")"; sleep 0.6; }
cmd() { cliclick kd:cmd "t:$1" ku:cmd; sleep 0.5; }          # cmd c
next_tab() { cliclick kd:ctrl kp:tab ku:ctrl; sleep 1; }
palette() { cmd k; sleep 0.6; cliclick "t:$1"; sleep 0.8; cliclick kp:return; sleep 1; } # something of the command palette
films() { # large enough to be seen half way
  mkdir -p "$KIT/cloud-a/Films"
  local f; for f in "Harbour tour:60" "Day at the lake:75" "Mountain hike:90"; do
    head -c $((${f#*:} * 1048576)) /dev/urandom >"$KIT/cloud-a/Films/${f%:*}.mp4"; touch -t 202608021930 "$KIT/cloud-a/Films/${f%:*}.mp4"
  done
  touch -t 202608021930 "$KIT/cloud-a/Films"
}
keys() { cliclick "$@"; sleep 0.5; }                         # as cliclick wants them: kp:return, "kd:cmd" t:a ku:cmd

# --- pictures
picture() { # NAME    now; the window alone, and the whole screen beside it
  local id; id="$(window)" || { say "no window for $1"; "$TOOLS/screen" windows; screencapture -x "$OUT/$1-screen.png"; return 1; }
  screencapture -x -o -l "$id" "$OUT/$1.png" || say "no picture of the window for $1"
  screencapture -x "$OUT/$1-screen.png"
  say "$1: $(sips -g pixelWidth -g pixelHeight "$OUT/$1.png" 2>/dev/null | awk '/pixel/ { printf "%s ", $2 }') on top: $("$TOOLS/screen" windows | awk '$2 >= 0 && $2 < 24' | cut -d' ' -f2,7- | head -6 | tr '\n' ';')"
}
still() { # NAME [SECONDS]    once nothing has changed for 6 s (a photo that did not come is asked for again after up to 3 s), at most SECONDS
  local id a b n=0 end=$(($(date +%s) + ${2:-40})); id="$(window)" || return 1
  a=""
  while [ "$(date +%s)" -lt "$end" ]; do
    screencapture -x -o -l "$id" /tmp/still.png; b="$(md5 -q /tmp/still.png)"
    if [ "$a" = "$b" ]; then n=$((n + 1)); [ "$n" -ge 12 ] && break; else n=0; a="$b"; fi
    sleep 0.5
  done
  picture "$1"
}
scene() { # NAME    a function called scene_NAME
  [ -z "${ONLY:-}" ] || [[ " $ONLY " == *" $1 "* ]] || return 0
  echo "::group::$1"; "scene_$1" || say "scene $1 ended with $?"
  running || say "THE APP IS NOT RUNNING after $1"
  echo "::endgroup::"
}

sudo killall -9 UserNotificationCenter 2>/dev/null
defaults write com.apple.dock autohide -bool true; killall Dock # a window ends above it
# Its container is made by the system at the first start, not by us.
[ -d "$DATA" ] || { say "first start"; open_app; sleep 5; picture 01-first-start; quit; }
ls -la "$DATA" "$DATA/Library/Application Support" "$DATA/Library/Preferences"
fresh_kit; serve
source "$SCENES"
quit
find "$DATA" -name "*.log" -exec cp {} "$OUT/" \; 2>/dev/null
kill "$SERVER" 2>/dev/null
defaults read "$PLIST" | cut -c1-200
exit 0
