#!/usr/bin/env bash
# Acts on the running app like a person: mouse, keys, pictures. Called by act.sh
# (one command) and run.sh --script (a file of them). `act.sh RUN help` lists the
# commands. Points are pixels of the app window, the same as in its pictures.
set -euo pipefail

STATE=/tmp/act
mkdir -p "$STATE"

window() {
  [ -f "$STATE/window" ] || xdotool search --onlyvisible --class '^com.gigaionllc.airclone$' | head -1 >"$STATE/window"
  cat "$STATE/window"
}
size() { xdotool getwindowgeometry --shell "$(window)" | sed -n 's/^WIDTH=//p; s/^HEIGHT=//p' | xargs; }
fail() { echo "FAILED: $*" >&2; exit 1; }
alive() { [ ! -f /tmp/app-ended ] || fail "$(cat /tmp/app-ended), see app.log"; }

# Takes --ctrl, --shift and --alt off the front and holds those keys down for the
# rest of the command.
mods=()
hold() {
  mods=()
  while [[ "${1:-}" == --@(ctrl|shift|alt) ]]; do mods+=("${1#--}"); shift; done
  rest=("$@")
  for m in "${mods[@]}"; do xdotool keydown "$m"; done
}
release() { for m in "${mods[@]}"; do xdotool keyup "$m"; done; }

# Two clicks close together are a double click to Flutter (300 ms). A script is
# faster than a hand, so separate clicks are kept apart.
apart() {
  local now last
  now="$(date +%s%3N)"; last="$(cat "$STATE/click" 2>/dev/null || echo 0)"
  (( now - last >= 400 )) || sleep "$(printf '0.%03d' $((400 - now + last)))"
}
press() { # button times x y
  apart
  xdotool mousemove "$3" "$4"; sleep 0.05
  local i
  for ((i = 0; i < $2; i++)); do
    xdotool mousedown "$1"; sleep 0.03; xdotool mouseup "$1"; sleep 0.05
  done
  date +%s%3N >"$STATE/click"
}

#: click [--ctrl|--shift|--alt] X Y      left button; also: double, right, middle
click()  { alive; hold "$@"; press 1 1 "${rest[@]}"; release; }
double() { alive; hold "$@"; press 1 2 "${rest[@]}"; release; }
right()  { alive; hold "$@"; press 3 1 "${rest[@]}"; release; }
middle() { alive; hold "$@"; press 2 1 "${rest[@]}"; release; }
#: move X Y                              move the pointer there and leave it
move()   { alive; xdotool mousemove "$1" "$2"; }
#: drag [--ctrl|--shift] X Y X2 Y2 [NAME]  NAME: a picture just before letting go
drag() {
  alive; hold "$@"; apart
  local x=${rest[0]} y=${rest[1]} tx=${rest[2]} ty=${rest[3]} i
  xdotool mousemove "$x" "$y"; sleep 0.1; xdotool mousedown 1; sleep 0.1
  for i in $(seq 20); do
    xdotool mousemove $((x + (tx - x) * i / 20)) $((y + (ty - y) * i / 20)); sleep 0.02
  done
  sleep 0.4
  if [ -n "${rest[4]:-}" ]; then shot "${rest[4]}"; fi
  xdotool mouseup 1; release
  date +%s%3N >"$STATE/click"
}
#: wheel [--ctrl|--shift] X Y N          N notches down, or up when negative
wheel() {
  alive; hold "$@"
  local n=${rest[2]} button=5
  if (( n < 0 )); then n=$((-n)); button=4; fi
  xdotool mousemove "${rest[0]}" "${rest[1]}" click --repeat "$n" --delay 30 "$button"
  release
}
# Flutter hands typed letters on a moment later than keys, so on a busy machine an
# Enter right behind them can come first. A hand is never that fast.
settle() { wait 0.15 5 2>/dev/null || true; }
#: type TEXT                             into whatever has the focus
type()   { alive; xdotool type --delay 15 -- "$*"; settle; }
#: key KEYS...                           ctrl+c, Return, F2, Escape, shift+Down ...
key()    { alive; xdotool key --delay 40 "$@"; settle; }
#: resize W H                            the app window, up to the size of the screen
resize() {
  alive
  xdotool windowsize --sync "$(window)" "$1" "$2"
  [ "$(size)" = "$1 $2" ] || fail "the window is $(size), not $1 $2 (larger than the screen? see run.sh --screen)"
}
#: wait [QUIET [TIMEOUT [PIXELS]]]       until the app has been still for QUIET s (0.4, 15 s, 60 px)
wait()   { alive; python3 /opt/lab/pictures.py still $(size) "${1:-0.4}" "${2:-15}" "${3:-60}"; }
#: pause SECONDS
pause()  { sleep "$1"; }
#: shot NAME [now]                       wait, then save NN-NAME.png; "now": do not wait
shot() {
  local n file
  if [ "${2:-}" != now ]; then wait || echo "  (picture taken while it was still moving)" >&2; fi
  n=$(( $(cat "$STATE/shots" 2>/dev/null || echo 0) + 1 )); echo "$n" >"$STATE/shots"
  file="$(printf '%02d-%s.png' "$n" "$1")"
  python3 /opt/lab/pictures.py save $(size) "/out/$file"
  echo "$file"
}
#: sheet                                 all pictures so far on one: contact-sheet.png
sheet() {
  montage /out/[0-9][0-9]-*.png -set label '%t' -font DejaVu-Sans -pointsize 18 \
    -resize "800x>" -tile 3x -geometry +12+12 -background '#d8d8d8' /out/contact-sheet.png
  echo contact-sheet.png
}
#: expect-file PATH                      on disk within 10 s; paths start at the sample home
expect-file() { cd ~; within -e "$1" || fail "not on disk: $1"; echo "  on disk: $1"; }
#: expect-gone PATH
expect-gone() { cd ~; within ! -e "$1" || fail "still on disk: $1"; echo "  gone: $1"; }
#: expect-same PATH PATH2                both on disk with the same content
expect-same() {
  cd ~; local i
  for i in $(seq 100); do cmp -s -- "$1" "$2" && { echo "  same content: $1 = $2"; return; }; sleep 0.1; done
  fail "not the same: $1, $2"
}
within() { local i; for i in $(seq 100); do test "$@" && return; sleep 0.1; done; return 1; }
#: sh COMMAND                            any shell command in the container
sh()     { (cd ~ && bash -c "$*"); }

# The window is up, the engine answers on its port, and the picture has settled.
ready() {
  local i port=""
  for i in $(seq 300); do
    alive
    [ -n "$(window)" ] && break
    rm "$STATE/window"; sleep 0.1
  done
  [ -n "$(window)" ] || fail "the app showed no window within 30 s, see app.log"
  [ "$(size)" = "$1 $2" ] || resize "$1" "$2"
  xdotool windowfocus "$(window)" mousemove $(($1 - 3)) $(($2 - 3)) # out of the way
  for i in $(seq 300); do
    alive
    port="$(pgrep -af 'rclone rcd' | sed -n 's/.*--rc-addr 127.0.0.1:\([0-9]*\).*/\1/p' | head -1 || true)"
    [ -n "$port" ] && (: <"/dev/tcp/127.0.0.1/$port") 2>/dev/null && break
    sleep 0.1
  done
  [ -n "$port" ] || echo "  (the engine did not start within 30 s)" >&2
  wait 1 30 || true
}

case "${1:-help}" in
  help) sed -n 's/^#: //p' "$0" ;;
  --script)
    # The commands are functions, so a script is plain bash and stops at the first
    # one that fails.
    began="$(date +%s)"
    trap 'code=$?; [ "$code" = 0 ] || shot failed now || true; sheet || true
          echo "script: exit $code after $(($(date +%s) - began)) s"' EXIT
    source <(tr -d "\r" <"$2")
    ;;
  ready) "$@" ;;
  *)
    "$@"
    { printf "%q " "$@"; echo; } >>/out/recorded.sh
    ;;
esac
