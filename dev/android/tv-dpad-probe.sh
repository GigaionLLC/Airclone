#!/usr/bin/env bash
# Drive Airclone on an Android TV emulator with a REMOTE and nothing else.
#
# This exists because "it looks right on a TV" and "it can be operated on a TV"
# are different claims, and only the second one is what Google's TV review
# checks. A mouse click in the emulator window proves nothing: it is an input a
# real remote cannot produce. So this sends only D-pad key events, and captures
# the screen after each one, leaving a filmstrip that shows where focus actually
# went - including when it went nowhere.
#
#   dev/android/tv-dpad-probe.sh [outdir]
#   dev/android/tv-dpad-probe.sh --emulator <avd> [gpu mode, default host] [outdir]
#
# Without --emulator it reads nothing, changes nothing, installs nothing: build
# and install first. With --emulator it starts the AVD headless, installs the
# published v1.3.0 x86_64 APK after checking SHA256SUMS, runs the probe and
# stops the emulator again. Every step must change the screen; the script exits
# 1 if any step did not.
set -Eeuo pipefail
trap 'echo "FAIL: line $LINENO: $BASH_COMMAND" >&2' ERR

MODE="adb"
AVD=""
GPU_MODE="host"
OUT="/tmp/tv-dpad"
if [ "${1:-}" = "--emulator" ]; then
  MODE="emulator"
  if [ "$#" -lt 2 ] || [ "$#" -gt 4 ]; then
    echo "usage: $0 --emulator <avd> [gpu mode] [outdir]" >&2
    exit 2
  fi
  AVD="$2"
  if [ "$#" -ge 3 ]; then GPU_MODE="$3"; fi
  if [ "$#" -ge 4 ]; then OUT="$4"; fi
else
  if [ "$#" -gt 1 ]; then
    echo "usage: $0 [outdir]" >&2
    exit 2
  fi
  if [ "$#" -eq 1 ]; then OUT="$1"; fi
fi

PKG=com.gigaionllc.airclone
# .exe too: on Windows (Git Bash) the bare name is not an executable file, and
# testing for it silently fell through to a PATH lookup that was not there.
SDK="${ANDROID_HOME:-$HOME/android-sdk}"
ADB=""
for cand in "$SDK/platform-tools/adb" "$SDK/platform-tools/adb.exe"; do
  [ -x "$cand" ] && ADB="$cand" && break
done
[ -n "$ADB" ] || ADB="$(command -v adb || true)"
if [ -z "$ADB" ]; then
  echo "error: no adb found (looked in $SDK/platform-tools and on PATH)" >&2
  exit 1
fi

mkdir -p "$OUT"
rm -f "$OUT"/*.png

EMU_PID=""
XVFB_PID=""
CLEANED=0
SERIAL="${EMULATOR_SERIAL:-emulator-5554}"
emu_alive() {
  local pid="${1:-$EMU_PID}"
  [ -n "$pid" ] && [ -r "/proc/$pid/stat" ] || return 1
  local st
  st=$(awk '{print $3}' "/proc/$pid/stat" 2>/dev/null || true)
  [ -n "$st" ] && [ "$st" != "Z" ]
}
cleanup() {
  [ "$CLEANED" = 1 ] && return 0
  CLEANED=1
  if [ -n "$EMU_PID" ] && emu_alive "$EMU_PID"; then
    timeout 10 "$ADB" -s "$SERIAL" emu kill >/dev/null 2>&1 || true
    for _ in $(seq 1 20); do emu_alive "$EMU_PID" || break; sleep 0.5; done
    if emu_alive "$EMU_PID"; then kill -TERM "$EMU_PID" 2>/dev/null || true; fi
    sleep 1
    if emu_alive "$EMU_PID"; then kill -KILL "$EMU_PID" 2>/dev/null || true; fi
  fi
  if [ -n "$XVFB_PID" ]; then kill "$XVFB_PID" 2>/dev/null || true; wait "$XVFB_PID" 2>/dev/null || true; fi
}

if [ "$MODE" = emulator ]; then
  trap cleanup EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  export ANDROID_SERIAL="$SERIAL"
  RELEASE_TAG="v1.3.0"
  RELEASE_BASE="${AIRCLONE_RELEASE_BASE:-https://github.com/GigaionLLC/Airclone/releases/download/${RELEASE_TAG}}"
  APK_NAME="airclone-android-x86_64.apk"
  EMULATOR="$SDK/emulator/emulator"
  [ -x "$EMULATOR" ] || { echo "error: emulator missing at $EMULATOR" >&2; exit 2; }
  if pgrep -f 'qemu-system' >/dev/null 2>&1; then
    echo "error: another emulator (qemu-system) is already running" >&2
    exit 2
  fi
  apk_dir="$HOME/airclone-apk/$RELEASE_TAG"
  mkdir -p "$apk_dir"
  sums="$apk_dir/SHA256SUMS"
  if [ ! -s "$sums" ]; then
    curl -fL --retry 3 --retry-delay 2 --silent --show-error -o "$sums.part" "$RELEASE_BASE/SHA256SUMS"
    mv "$sums.part" "$sums"
  fi
  want=$(awk -v f="$APK_NAME" '{n=$2; sub(/^\*/,"",n); if (n==f) {print $1; exit}}' "$sums")
  [ -n "$want" ] || { echo "error: $APK_NAME not listed in SHA256SUMS" >&2; exit 2; }
  APK="$apk_dir/$APK_NAME"
  if [ ! -f "$APK" ] || ! printf '%s  %s\n' "$want" "$APK" | sha256sum -c --status -; then
    curl -fL --retry 3 --retry-delay 2 --silent --show-error -o "$APK.part" "$RELEASE_BASE/$APK_NAME"
    if ! printf '%s  %s\n' "$want" "$APK.part" | sha256sum -c --status -; then
      rm -f "$APK.part"
      echo "error: SHA256 mismatch for $APK_NAME" >&2
      exit 2
    fi
    mv "$APK.part" "$APK"
  fi
  if [ "$GPU_MODE" = "host" ]; then
    command -v Xvfb >/dev/null 2>&1 || { echo "error: Xvfb not installed" >&2; exit 2; }
    Xvfb -displayfd 3 -screen 0 1920x2600x24 -nolisten tcp 3>"$OUT/xvfb.display" >"$OUT/xvfb.log" 2>&1 &
    XVFB_PID=$!
    for _ in $(seq 1 50); do [ -s "$OUT/xvfb.display" ] && break; sleep 0.2; done
    [ -s "$OUT/xvfb.display" ] || { echo "error: Xvfb did not report a display" >&2; exit 2; }
    DISPLAY_VALUE=":$(tr -d '[:space:]' < "$OUT/xvfb.display")"
    export DISPLAY="$DISPLAY_VALUE"
    export LIBGL_ALWAYS_SOFTWARE=1
    export GALLIUM_DRIVER="${GALLIUM_DRIVER:-llvmpipe}"
  fi
  echo "starting $AVD headless: -no-window -gpu $GPU_MODE -port 5554"
  "$EMULATOR" -avd "$AVD" -port 5554 -no-window -no-audio -no-boot-anim \
    -no-snapshot -no-metrics -gpu "$GPU_MODE" > "$OUT/emulator.log" 2>&1 &
  EMU_PID=$!
  start_epoch=$(date +%s)
  while :; do
    if ! emu_alive "$EMU_PID"; then
      echo "error: emulator exited during boot" >&2
      exit 1
    fi
    state=$(timeout 10 "$ADB" -s "$SERIAL" get-state 2>/dev/null | tr -d '\r' || true)
    if [ "$state" = "device" ]; then
      bc=$(timeout 10 "$ADB" -s "$SERIAL" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)
      if [ "$bc" = "1" ]; then break; fi
    fi
    if [ "$(( $(date +%s) - start_epoch ))" -ge 180 ]; then
      echo "error: sys.boot_completed not 1 within 180s" >&2
      exit 1
    fi
    sleep 2
  done
  echo "booted in $(( $(date +%s) - start_epoch ))s; installing $APK_NAME"
  install_out=""
  for _ in 1 2 3; do
    install_out=$(timeout 180 "$ADB" -s "$SERIAL" install -r "$APK" 2>&1 || true)
    case "$install_out" in
      *Success*) break ;;
      *offline*) sleep 3 ;;
      *) break ;;
    esac
  done
  case "$install_out" in
    *Success*) ;;
    *) echo "error: APK install failed: $install_out" >&2; exit 1 ;;
  esac
  for key in window_animation_scale transition_animation_scale animator_duration_scale; do
    timeout 10 "$ADB" -s "$SERIAL" shell settings put global "$key" 0 >/dev/null 2>&1 || true
  done
fi

# Capture, and say whether the screen actually CHANGED. A filmstrip of
# identical frames is the signature of focus having nowhere to move from, and
# it is invisible unless something compares it - the first run of this script
# produced seven identical frames and read as a success. A changed screen is
# not enough on its own: the launcher also looks different, so every shot also
# checks Airclone's pid is still the one started here and its window still has
# the focus.
fail_step() { echo "FAIL: $1: $2" >&2; exit 1; }

window_has_focus() {
  local out focus
  out=$(timeout 10 "$ADB" shell dumpsys window 2>/dev/null | tr -d '\r' || true)
  focus=$(printf '%s\n' "$out" | grep -E 'mCurrentFocus=|mFocusedApp=' | head -1 || true)
  case "$focus" in
    *"$PKG"*) return 0 ;;
  esac
  return 1
}

valid_screenshot() {
  python3 - "$1" <<'PY'
import sys
p = sys.argv[1]
try:
    data = open(p, "rb").read()
except OSError:
    sys.exit(1)
if len(data) < 100 or data[:8] != b"\x89PNG\r\n\x1a\n":
    sys.exit(1)
try:
    from PIL import Image
    Image.open(p).verify()
    im = Image.open(p).convert("L")
    w, h = im.size
    if w < 100 or h < 100:
        sys.exit(1)
except ImportError:
    pass
except Exception:
    sys.exit(1)
sys.exit(0)
PY
}

_prev=""
shot() {
  local step="$1" cur_pid h
  cur_pid=$("$ADB" shell pidof "$PKG" 2>/dev/null | tr -d '\r' | awk '{print $1}' || true)
  if [ -z "$cur_pid" ] || [ "$cur_pid" != "$APP_PID" ]; then
    fail_step "$step" "Airclone pid changed or gone (start $APP_PID, now ${cur_pid:-none})"
  fi
  if ! window_has_focus; then
    fail_step "$step" "Airclone window is not focused"
  fi
  if ! timeout 25 "$ADB" exec-out screencap -p > "$OUT/$step.png" 2>/dev/null; then
    rm -f "$OUT/$step.png"
    fail_step "$step" "empty or unreadable screenshot"
  fi
  if ! valid_screenshot "$OUT/$step.png"; then
    rm -f "$OUT/$step.png"
    fail_step "$step" "empty or unreadable screenshot"
  fi
  h=$(md5sum "$OUT/$step.png" | cut -c1-8)
  if [ "$h" = "$_prev" ]; then
    fail_step "$step" "screen did not change"
  fi
  echo "  $step: changed"
  _prev="$h"
}

# Key codes, spelled out - the numbers are unreadable six months from now.
DPAD_DOWN=20 DPAD_LEFT=21 DPAD_RIGHT=22 DPAD_CENTER=23 BACK=4
press() { "$ADB" shell input keyevent "$1" >/dev/null; sleep "${2:-2}"; }

# Force-stop FIRST. `monkey` only brings an already-running task to the front,
# tab state and all, so without this the filmstrip opens on whatever screen the
# last run happened to leave behind - which is indistinguishable from the app
# launching there, and cost one full run to spot.
"$ADB" logcat -b all -c >/dev/null 2>&1 || true
timeout 20 "$ADB" wait-for-device >/dev/null 2>&1 || true
"$ADB" shell am force-stop "$PKG" >/dev/null 2>&1 || true
sleep 2
launched=0
for _ in 1 2 3; do
  if timeout 20 "$ADB" shell monkey -p "$PKG" -c android.intent.category.LEANBACK_LAUNCHER 1 >/dev/null 2>&1; then
    launched=1
    break
  fi
  sleep 2
done
if [ "$launched" != 1 ]; then
  echo "FAIL: launch: monkey could not start $PKG" >&2
  exit 1
fi
APP_PID=""
for _ in $(seq 1 15); do
  APP_PID=$("$ADB" shell pidof "$PKG" 2>/dev/null | tr -d '\r' | awk '{print $1}' || true)
  [ -n "$APP_PID" ] && break
  sleep 2
done
if [ -z "$APP_PID" ]; then
  echo "FAIL: launch: app did not start" >&2
  exit 1
fi
sleep 12
# A first install opens on "Choose how Airclone looks"; move focus down and
# press OK until it is gone (D-pad only).
for _ in $(seq 1 15); do
  "$ADB" shell uiautomator dump /sdcard/tvprobe.xml >/dev/null 2>&1 || break
  if ! "$ADB" shell cat /sdcard/tvprobe.xml 2>/dev/null | grep -q "Use this look"; then break; fi
  "$ADB" shell input keyevent 20 >/dev/null
  sleep 0.4
  "$ADB" shell input keyevent 23 >/dev/null
  sleep 1
done
sleep 8  # engine start + first listing
# Host mode can take a moment longer to give the app window the focus.
for _ in $(seq 1 20); do
  if window_has_focus; then break; fi
  sleep 1
done

shot 00-launch
# The step names say what each frame shows: out of the rail and across the
# folder grid, into Internal storage, back to the grid, then along the rail to
# Download and into that folder.
press $DPAD_RIGHT;  shot 01-focus-documents
press $DPAD_DOWN;   shot 02-focus-movies
press $DPAD_DOWN;   shot 03-focus-internal-storage
press $DPAD_CENTER 4; shot 04-open-internal-storage
press $BACK 3;      shot 05-back-home
press $DPAD_LEFT;   shot 06-rail-this-tv
press $DPAD_DOWN;   shot 07-rail-download
press $DPAD_CENTER 3; shot 08-open-download

if ! crash_all=$(timeout 15 "$ADB" logcat -d -b crash -v brief 2>/dev/null); then
  echo "FAIL: crash-buffer: could not read logcat crash buffer" >&2
  exit 1
fi
crash=$(printf '%s\n' "$crash_all" | tr -d '\r' |
  grep -E 'FATAL EXCEPTION|Fatal signal|tombstone' || true)
if [ -n "$crash" ]; then
  printf '%s\n' "$crash" > "$OUT/crash.logcat"
  echo "FAIL: crash-buffer: $(printf '%s\n' "$crash" | head -1)" >&2
  exit 1
fi
echo "wrote $(find "$OUT" -maxdepth 1 -name '*.png' | wc -l) frames to $OUT"
