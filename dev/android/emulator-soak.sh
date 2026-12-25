#!/usr/bin/env bash
# Run Airclone on an Android emulator for N minutes and say whether it stayed healthy.
#
#   dev/android/emulator-soak.sh <avd> [gpu mode] <minutes>   (gpu mode default host)
#   e.g. dev/android/emulator-soak.sh airclone_phone host 30
#
# Starts the AVD headless (-no-window -gpu <mode>), waits for
# sys.boot_completed, installs the published v1.3.0 x86_64 APK after checking
# it against the release SHA256SUMS, then drives the app in a loop until the
# time is up. Every 10 s a monitor row records the emulator pid/exit code, adb
# state, app pid, RSS, CPU, disk and tombstones. The run fails on an emulator
# exit, an app crash (logcat FATAL or a new tombstone), a frozen adb, or a
# black or identical screenshot.
#
# Works for a phone (compact touch shell), a tablet (wide/medium touch shell),
# a TV (D-pad keys only, no touch, no rotation) and an older phone image (API
# 26). The device kind is detected from the AVD name/ro.build.characteristics
# and the screen width in dp; the TV cycle sends only D-pad/BACK/HOME keys.
#
# For the "host" GPU mode the script starts Xvfb and forces Mesa software
# OpenGL (LIBGL_ALWAYS_SOFTWARE=1), so it runs on a machine with no GPU.
# Results, logs and screenshots go to $SOAK_OUT (default
# $HOME/soak/<utc>-<avd>-<gpu>); summary.txt there is the machine-readable
# result. Exit 0 only on a clean pass.
set -Eeuo pipefail
trap 'echo "FAIL: line $LINENO: $BASH_COMMAND" >&2' ERR

usage() { echo "usage: $0 <avd> [gpu mode] <minutes> [--apk FILE --apk-sha256 HEX]" >&2; exit 2; }
LOCAL_APK=""
LOCAL_APK_SHA256=""
POSITIONAL=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --apk)
      [ "$#" -ge 2 ] || { echo "error: --apk needs a file" >&2; exit 2; }
      LOCAL_APK="$2"; shift 2 ;;
    --apk=*) LOCAL_APK="${1#*=}"; shift ;;
    --apk-sha256)
      [ "$#" -ge 2 ] || { echo "error: --apk-sha256 needs a hex value" >&2; exit 2; }
      LOCAL_APK_SHA256="$2"; shift 2 ;;
    --apk-sha256=*) LOCAL_APK_SHA256="${1#*=}"; shift ;;
    *) POSITIONAL+=("$1"); shift ;;
  esac
done
set -- "${POSITIONAL[@]}"
if [ "$#" -eq 2 ]; then
  AVD="$1"; GPU_MODE="host"; MINUTES="$2"
elif [ "$#" -eq 3 ]; then
  AVD="$1"; GPU_MODE="$2"; MINUTES="$3"
else
  usage
fi
case "$MINUTES" in ''|*[!0-9]*) echo "minutes must be a whole number" >&2; exit 2 ;; esac
[ "$MINUTES" -gt 0 ] || { echo "minutes must be > 0" >&2; exit 2; }

# --- pinned release + paths -------------------------------------------------
ANDROID_HOME="${ANDROID_HOME:-$HOME/android-sdk}"
RELEASE_TAG="v1.3.0"
RELEASE_BASE="${AIRCLONE_RELEASE_BASE:-https://github.com/GigaionLLC/Airclone/releases/download/${RELEASE_TAG}}"
APK_NAME="airclone-android-x86_64.apk"
PKG="com.gigaionllc.airclone"
SERIAL="${EMULATOR_SERIAL:-emulator-5554}"
ADB="$ANDROID_HOME/platform-tools/adb"
EMULATOR="$ANDROID_HOME/emulator/emulator"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUT="${SOAK_OUT:-$HOME/soak/${STAMP}-${AVD}-${GPU_MODE}}"
SHOT_DIR="$OUT/screenshots"
UI_PY="$OUT/ui.py"
UI_XML="$OUT/ui.xml"
BOOT_TIMEOUT="${BOOT_TIMEOUT:-180}"
APK=""
APK_SHA256=""
APK_SOURCE=""
APK_RELEASE_LABEL=""
APK_VERSION_NAME=""
APK_VERSION_CODE=""
UNINSTALLED_FIRST="no"

if [ -n "$LOCAL_APK" ] || [ -n "$LOCAL_APK_SHA256" ]; then
  if [ -z "$LOCAL_APK" ] || [ -z "$LOCAL_APK_SHA256" ]; then
    echo "error: --apk and --apk-sha256 must be given together" >&2
    exit 2
  fi
  [ -f "$LOCAL_APK" ] || { echo "error: APK not found: $LOCAL_APK" >&2; exit 2; }
  case "$LOCAL_APK_SHA256" in
    ''|*[!0-9a-fA-F]*) echo "error: --apk-sha256 must be 64 hex digits" >&2; exit 2 ;;
  esac
  [ "${#LOCAL_APK_SHA256}" -eq 64 ] ||
    { echo "error: --apk-sha256 must be 64 hex digits" >&2; exit 2; }
  want_sha=$(printf '%s' "$LOCAL_APK_SHA256" | tr 'A-F' 'a-f')
  got_sha=$(sha256sum "$LOCAL_APK" | awk '{print $1}')
  if [ "$got_sha" != "$want_sha" ]; then
    echo "error: APK SHA-256 mismatch for $LOCAL_APK: got $got_sha, expected $want_sha" >&2
    exit 2
  fi
  LOCAL_APK="$(cd "$(dirname "$LOCAL_APK")" && pwd)/$(basename "$LOCAL_APK")"
  LOCAL_APK_SHA256="$got_sha"
fi

[ -x "$ADB" ] || { echo "error: adb missing at $ADB (run emulator-vm-setup.sh)" >&2; exit 2; }
[ -x "$EMULATOR" ] || { echo "error: emulator missing at $EMULATOR (run emulator-vm-setup.sh)" >&2; exit 2; }
mkdir -p "$OUT" "$SHOT_DIR"
export LC_ALL=C

say() { printf '[soak %s] %s\n' "$(date -u +%H:%M:%S)" "$*" | tee -a "$OUT/soak.log"; }
fail() {
  if [ ! -f "$OUT/FAIL" ]; then
    printf '%s\n' "$1" > "$OUT/FAIL"
    say "FAIL: $1"
  fi
}

read_installed_version() {
  local dump
  dump=$(timeout 20 "$ADB" -s "$SERIAL" shell dumpsys package "$PKG" 2>/dev/null | tr -d '\r' || true)
  printf '%s\n' "$dump" > "$OUT/package-dump.txt"
  APK_VERSION_NAME=$(printf '%s\n' "$dump" | grep -m1 -o 'versionName=[^[:space:]]*' | cut -d= -f2- || true)
  APK_VERSION_CODE=$(printf '%s\n' "$dump" | grep -m1 -o 'versionCode=[0-9][0-9]*' | cut -d= -f2 || true)
  [ -n "$APK_VERSION_NAME" ] && [ -n "$APK_VERSION_CODE" ]
}

EMU_PID=""
EMU_EXIT_CODE=""
MON_PID=""
XVFB_PID=""
CLEANED=0
IS_TV=0
WIDE_TOUCH=0
INTRO_DONE=0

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
  if [ -n "$MON_PID" ]; then kill "$MON_PID" 2>/dev/null || true; wait "$MON_PID" 2>/dev/null || true; fi
  if [ -n "$EMU_PID" ] && emu_alive "$EMU_PID"; then
    timeout 10 "$ADB" -s "$SERIAL" emu kill >/dev/null 2>&1 || true
    for _ in $(seq 1 20); do emu_alive "$EMU_PID" || break; sleep 0.5; done
    if emu_alive "$EMU_PID"; then kill -TERM "$EMU_PID" 2>/dev/null || true; fi
    sleep 1
    if emu_alive "$EMU_PID"; then kill -KILL "$EMU_PID" 2>/dev/null || true; fi
  fi
  if [ -n "$XVFB_PID" ]; then kill "$XVFB_PID" 2>/dev/null || true; wait "$XVFB_PID" 2>/dev/null || true; fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# --- fetch and verify the published APK -------------------------------------
fetch_apk() {
  local dir="$HOME/airclone-apk/$RELEASE_TAG"
  mkdir -p "$dir"
  local sums="$dir/SHA256SUMS"
  if [ ! -s "$sums" ]; then
    curl -fL --retry 3 --retry-delay 2 --silent --show-error -o "$sums.part" "$RELEASE_BASE/SHA256SUMS"
    mv "$sums.part" "$sums"
  fi
  local want
  want=$(awk -v f="$APK_NAME" '{n=$2; sub(/^\*/,"",n); if (n==f) {print $1; exit}}' "$sums")
  [ -n "$want" ] || { echo "error: $APK_NAME not listed in $RELEASE_BASE/SHA256SUMS" >&2; exit 2; }
  local apk="$dir/$APK_NAME"
  if [ ! -f "$apk" ] || ! printf '%s  %s\n' "$want" "$apk" | sha256sum -c --status -; then
    say "downloading $APK_NAME"
    curl -fL --retry 3 --retry-delay 2 --silent --show-error -o "$apk.part" "$RELEASE_BASE/$APK_NAME"
    if ! printf '%s  %s\n' "$want" "$apk.part" | sha256sum -c --status -; then
      rm -f "$apk.part"
      echo "error: SHA256 mismatch for $APK_NAME" >&2
      exit 2
    fi
    mv "$apk.part" "$apk"
  fi
  APK="$apk"
  APK_SHA256="$want"
  APK_RELEASE_LABEL="$RELEASE_TAG"
  say "APK verified against SHA256SUMS: $want"
}
if [ -n "$LOCAL_APK" ]; then
  APK="$LOCAL_APK"
  APK_SHA256="$LOCAL_APK_SHA256"
  APK_SOURCE="local"
  APK_RELEASE_LABEL="local"
  APK_NAME="$(basename "$APK")"
  say "local APK verified: $APK (SHA256 $APK_SHA256)"
else
  fetch_apk
  APK_SOURCE="published"
fi

# --- one emulator at a time -------------------------------------------------
if pgrep -f 'qemu-system' >/dev/null 2>&1; then
  echo "error: another emulator (qemu-system) is already running" >&2
  exit 2
fi

# --- Xvfb for -gpu host -----------------------------------------------------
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
  say "Xvfb on $DISPLAY with Mesa software OpenGL (LIBGL_ALWAYS_SOFTWARE=1)"
fi

START_UTC="$(date -u +%FT%TZ)"
say "starting $AVD headless: -no-window -gpu $GPU_MODE -port 5554"
EMU_START_EPOCH="$(date +%s)"
"$EMULATOR" -avd "$AVD" -port 5554 -no-window -no-audio -no-boot-anim \
  -no-snapshot -no-metrics -gpu "$GPU_MODE" > "$OUT/emulator.log" 2>&1 &
EMU_PID=$!
printf '%s\n' "$EMU_PID" > "$OUT/emulator.pid"

# --- wait for boot ----------------------------------------------------------
boot_deadline=$((EMU_START_EPOCH + BOOT_TIMEOUT))
while :; do
  if ! emu_alive "$EMU_PID"; then
    if wait "$EMU_PID" 2>/dev/null; then EMU_EXIT_CODE=0; else EMU_EXIT_CODE=$?; fi
    fail "emulator exited during boot (pid $EMU_PID, exit $EMU_EXIT_CODE)"
    break
  fi
  state=$(timeout 10 "$ADB" -s "$SERIAL" get-state 2>/dev/null | tr -d '\r' || true)
  if [ "$state" = "device" ]; then
    bc=$(timeout 10 "$ADB" -s "$SERIAL" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)
    if [ "$bc" = "1" ]; then break; fi
  fi
  if [ "$(date +%s)" -ge "$boot_deadline" ]; then
    fail "sys.boot_completed not 1 within ${BOOT_TIMEOUT}s"
    break
  fi
  sleep 2
done
BOOT_SECONDS=$(( $(date +%s) - EMU_START_EPOCH ))

if [ ! -f "$OUT/FAIL" ]; then
  say "booted in ${BOOT_SECONDS}s; installing $APK_NAME"
  # adbd restarts when switching to root; wait until it answers as root (needed
  # to list /data/tombstones).
  if timeout 20 "$ADB" -s "$SERIAL" root >/dev/null 2>&1; then
    for _ in $(seq 1 30); do
      if [ "$(timeout 5 "$ADB" -s "$SERIAL" get-state 2>/dev/null | tr -d '\r' || true)" = "device" ] &&
         timeout 5 "$ADB" -s "$SERIAL" shell echo ok >/dev/null 2>&1; then
        break
      fi
      sleep 1
    done
    # uiautomator must still work after adb root for the onboarding/tablet UI
    # steps; if it does not, go back to the normal shell and skip tombstones.
    if timeout 15 "$ADB" -s "$SERIAL" shell uiautomator dump /sdcard/rootprobe.xml >/dev/null 2>&1 &&
       timeout 15 "$ADB" -s "$SERIAL" shell cat /sdcard/rootprobe.xml 2>/dev/null | grep -q '<hierarchy'; then
      say "adb root: uiautomator answers"
    else
      say "adb root: uiautomator does not answer as root; going back to adb unroot"
      timeout 20 "$ADB" -s "$SERIAL" unroot >/dev/null 2>&1 || true
      for _ in $(seq 1 30); do
        if [ "$(timeout 5 "$ADB" -s "$SERIAL" get-state 2>/dev/null | tr -d '\r' || true)" = "device" ] &&
           timeout 5 "$ADB" -s "$SERIAL" shell echo ok >/dev/null 2>&1; then
          break
        fi
        sleep 1
      done
    fi
  fi
  if [ "$APK_SOURCE" = local ]; then
    say "uninstalling existing $PKG before installing the local APK (a hand-started build may use a different signing key)"
    timeout 60 "$ADB" -s "$SERIAL" uninstall "$PKG" >/dev/null 2>&1 || true
    UNINSTALLED_FIRST=yes
  fi
  install_out=""
  for _ in 1 2 3; do
    if [ "$APK_SOURCE" = local ]; then
      install_out=$(timeout 180 "$ADB" -s "$SERIAL" install "$APK" 2>&1 || true)
    else
      install_out=$(timeout 180 "$ADB" -s "$SERIAL" install -r "$APK" 2>&1 || true)
    fi
    case "$install_out" in
      *Success*) break ;;
      *offline*) sleep 3 ;;
      *) break ;;
    esac
  done
  printf '%s\n' "$install_out" > "$OUT/install.log"
  case "$install_out" in
    *Success*) say "APK installed" ;;
    *) fail "APK install failed: $install_out" ;;
  esac
  if [ ! -f "$OUT/FAIL" ]; then
    if read_installed_version; then
      say "installed APK: versionName=$APK_VERSION_NAME versionCode=$APK_VERSION_CODE sha256=$APK_SHA256"
    else
      fail "could not read versionName/versionCode from dumpsys package after install"
    fi
  fi
fi

TOMBSTONES_READABLE=0
TOMBSTONES_BASELINE=0
if [ ! -f "$OUT/FAIL" ]; then
  # Turn animations off for steady frames and clear the crash buffer so only
  # crashes from this run are seen.
  for key in window_animation_scale transition_animation_scale animator_duration_scale; do
    timeout 10 "$ADB" -s "$SERIAL" shell settings put global "$key" 0 >/dev/null 2>&1 || true
  done
  timeout 15 "$ADB" -s "$SERIAL" logcat -b all -c >/dev/null 2>&1 || true
  if tomb_list=$(timeout 10 "$ADB" -s "$SERIAL" shell 'ls /data/tombstones 2>/dev/null' 2>/dev/null); then
    if timeout 10 "$ADB" -s "$SERIAL" shell 'ls /data/tombstones >/dev/null 2>&1' 2>/dev/null; then
      TOMBSTONES_READABLE=1
      TOMBSTONES_BASELINE=$(printf '%s\n' "$tomb_list" | grep -c . || true)
    fi
  fi
  say "tombstones readable=$TOMBSTONES_READABLE baseline=$TOMBSTONES_BASELINE"
fi

# Screen size for gestures (portrait on phones; whatever the AVD starts in).
wm_size=$(timeout 10 "$ADB" -s "$SERIAL" shell wm size 2>/dev/null | tr -d '\r' | awk '/Physical size:/ {print $3; exit}' || true)
SCREEN_W="${wm_size%x*}"
SCREEN_H="${wm_size#*x}"
case "$SCREEN_W" in ''|*[!0-9]*) SCREEN_W=1080; SCREEN_H=2400 ;; esac
case "$SCREEN_H" in ''|*[!0-9]*) SCREEN_W=1080; SCREEN_H=2400 ;; esac
wm_density=$(timeout 10 "$ADB" -s "$SERIAL" shell wm density 2>/dev/null | tr -d '\r' | awk '/Physical density:/ {print $3; exit}' || true)
case "${wm_density:-}" in ''|*[!0-9]*) wm_density=420 ;; esac
WIDTH_DP=$(( SCREEN_W * 160 / wm_density ))
device_chars=$(timeout 10 "$ADB" -s "$SERIAL" shell getprop ro.build.characteristics 2>/dev/null | tr -d '\r' || true)
case "$AVD $device_chars" in
  *tv*) IS_TV=1 ;;
esac
if [ "$IS_TV" = 0 ] && [ "$WIDTH_DP" -ge 700 ]; then WIDE_TOUCH=1; fi
say "screen ${SCREEN_W}x${SCREEN_H} density ${wm_density} width_dp ${WIDTH_DP} tv=${IS_TV} wide_touch=${WIDE_TOUCH}"

# --- small UI-text helper (uiautomator dump) --------------------------------
write_ui_helper() {
  cat > "$UI_PY" <<'PY'
import re, sys, xml.etree.ElementTree as ET

def parse(path):
    data = open(path, "r", encoding="utf-8", errors="replace").read()
    i = data.find("<?xml")
    if i > 0:
        data = data[i:]
    return ET.fromstring(data)

def bounds(n):
    m = re.match(r"\[(-?\d+),(-?\d+)\]\[(-?\d+),(-?\d+)\]", n.get("bounds") or "")
    return tuple(map(int, m.groups())) if m else None

def center(b):
    return (b[0] + b[2]) // 2, (b[1] + b[3]) // 2

def vals(n):
    return ((n.get("text") or "").strip(), (n.get("content-desc") or "").strip())

def is_edit(n):
    return "EditText" in (n.get("class") or "") or n.get("editable") == "true"

cmd, path = sys.argv[1], sys.argv[2]
try:
    root = parse(path)
except Exception:
    sys.exit(2)

if cmd == "has":
    target = sys.argv[3]
    ok = any(target in v for n in root.iter("node") for v in vals(n))
    sys.exit(0 if ok else 1)

if cmd == "tap":
    target = sys.argv[3]
    mode = sys.argv[4] if len(sys.argv) > 4 else "contains"
    exact, contains = [], []
    for n in root.iter("node"):
        if is_edit(n):
            continue
        b = bounds(n)
        if not b:
            continue
        t, d = vals(n)
        if t == target or d == target:
            exact.append(b)
        elif target in t or target in d:
            contains.append(b)
    pick = exact[0] if exact else (contains[0] if (contains and mode != "exact") else None)
    if pick is None:
        sys.exit(1)
    x, y = center(pick)
    print(x, y)
    sys.exit(0)

if cmd == "edit0":
    out = []
    for n in root.iter("node"):
        if is_edit(n):
            b = bounds(n)
            if b:
                out.append((b[1], b[0], b))
    out.sort(key=lambda x: (x[0], x[1]))
    if not out:
        sys.exit(1)
    x, y = center(out[0][2])
    print(x, y)
    sys.exit(0)

if cmd == "focused":
    focused = [n for n in root.iter("node") if n.get("focused") == "true"]
    pick = None
    for n in focused:
        if (n.get("text") or "").strip() or (n.get("content-desc") or "").strip() or (n.get("hint") or "").strip():
            pick = n
            break
    if pick is None:
        for n in focused:
            if "FrameLayout" not in (n.get("class") or ""):
                pick = n
                break
    if pick is not None:
        t = (pick.get("text") or "").strip()
        d = (pick.get("content-desc") or "").strip()
        h = (pick.get("hint") or "").strip().split("\n")[0]
        print((pick.get("class") or "") + "|" + t + "|" + d + "|" + h)
        sys.exit(0)
    sys.exit(1)

sys.exit(2)
PY
}

adb_shell() { timeout 20 "$ADB" -s "$SERIAL" shell "$@" 2>/dev/null | tr -d '\r' || true; }

ui_dump() {
  for _ in 1 2; do
    if timeout 15 "$ADB" -s "$SERIAL" shell uiautomator dump /sdcard/window.xml >/dev/null 2>&1 &&
       timeout 15 "$ADB" -s "$SERIAL" shell cat /sdcard/window.xml 2>/dev/null | tr -d '\r' > "$UI_XML" &&
       grep -q '<hierarchy' "$UI_XML"; then
      return 0
    fi
    sleep 1
  done
  return 1
}

ui_tap_text() { # text [exact|contains]
  local xy x y
  ui_dump || return 1
  xy=$(python3 "$UI_PY" tap "$UI_XML" "$1" "${2:-contains}" 2>/dev/null) || return 1
  read -r x y <<< "$xy"
  adb_shell input tap "$x" "$y" >/dev/null
}

ui_wait_text() { # text timeout_s
  local deadline=$(( $(date +%s) + ${2:-15} ))
  while [ "$(date +%s)" -le "$deadline" ]; do
    if ui_dump && python3 "$UI_PY" has "$UI_XML" "$1"; then return 0; fi
    sleep 1
  done
  return 1
}

ui_tap_edit0() {
  local xy x y
  ui_dump || return 1
  xy=$(python3 "$UI_PY" edit0 "$UI_XML" 2>/dev/null) || return 1
  read -r x y <<< "$xy"
  adb_shell input tap "$x" "$y" >/dev/null
}

ui_scroll_find() { # text [exact|contains]
  local text="$1" mode="${2:-contains}" direction
  ui_dump || return 1
  if python3 "$UI_PY" tap "$UI_XML" "$text" "$mode" >/dev/null 2>&1; then return 0; fi
  for direction in down up; do
    for _ in $(seq 1 8); do
      if [ "$direction" = down ]; then
        adb_shell input swipe "$((SCREEN_W / 2))" "$((SCREEN_H * 60 / 100))" "$((SCREEN_W / 2))" "$((SCREEN_H * 35 / 100))" 300 >/dev/null
      else
        adb_shell input swipe "$((SCREEN_W / 2))" "$((SCREEN_H * 35 / 100))" "$((SCREEN_W / 2))" "$((SCREEN_H * 60 / 100))" 300 >/dev/null
      fi
      sleep 0.8
      ui_dump || return 1
      if python3 "$UI_PY" tap "$UI_XML" "$text" "$mode" >/dev/null 2>&1; then return 0; fi
    done
  done
  return 1
}

ui_tap_scroll() { # text [exact|contains]
  local xy x y
  ui_scroll_find "$1" "${2:-contains}" || return 1
  xy=$(python3 "$UI_PY" tap "$UI_XML" "$1" "${2:-contains}" 2>/dev/null) || return 1
  read -r x y <<< "$xy"
  adb_shell input tap "$x" "$y" >/dev/null
}

ime_shown() {
  local out
  out=$(adb_shell dumpsys input_method)
  case "$out" in
    *mInputShown=true*|*mIsInputViewShown=true*|*isInputViewShown=true*) return 0 ;;
  esac
  return 1
}

hide_ime() {
  if ime_shown; then
    adb_shell input keyevent 4 >/dev/null
    sleep 0.9
  fi
}

at_home() {
  if python3 "$UI_PY" has "$UI_XML" "Starting engine" ||
     python3 "$UI_PY" has "$UI_XML" "Starting Airclone"; then
    return 1
  fi
  local m
  for m in "Add a cloud" "Connect over SSH" "Connect WebDAV" "Connect FTP" "Choose how Airclone looks" "APPEARANCE" "Appearance"; do
    if python3 "$UI_PY" has "$UI_XML" "$m"; then return 1; fi
  done
  # 1.3.1 closes "From Explorer" and "This PC"/the device section at first.
  # Their headers and the home content headings stay visible, so home is
  # detected by those rather than by rows inside a closed section.
  for m in "This phone" "This tablet" "This PC" "This computer" "This TV" "Folders" "Devices and drives"; do
    if python3 "$UI_PY" has "$UI_XML" "$m"; then return 0; fi
  done
  return 1
}

close_to_home_touch() {
  local tries=0
  while [ "$tries" -lt 9 ]; do
    if ui_dump; then
      if python3 "$UI_PY" has "$UI_XML" "Add a cloud" ||
         python3 "$UI_PY" has "$UI_XML" "Connect over SSH" ||
         python3 "$UI_PY" has "$UI_XML" "Connect WebDAV" ||
         python3 "$UI_PY" has "$UI_XML" "Connect FTP" ||
         python3 "$UI_PY" has "$UI_XML" "Choose how Airclone looks" ||
         python3 "$UI_PY" has "$UI_XML" "APPEARANCE" ||
         python3 "$UI_PY" has "$UI_XML" "Appearance"; then
        adb_shell input keyevent 4 >/dev/null
        sleep 1
        tries=$((tries + 1))
        continue
      fi
      if at_home; then return 0; fi
    fi
    adb_shell input keyevent 4 >/dev/null
    sleep 1
    tries=$((tries + 1))
  done
  return 1
}

soak_add_remote_touch() {
  ui_tap_text "New" exact || ui_tap_text "New" contains || return 1
  sleep 1.2
  ui_wait_text "Add a remote" 10 || return 1
  ui_tap_text "Add a remote…" exact || ui_tap_text "Add a remote" contains || return 1
  sleep 2
  ui_wait_text "Add a cloud" 15 || return 1
  shot "add-remote"
  ui_tap_edit0 || return 1
  sleep 1
  adb_shell input text "sftp" >/dev/null
  sleep 1
  hide_ime
  sleep 0.5
  shot "add-remote-search"
  ui_tap_scroll "SFTP" contains || return 1
  ui_wait_text "Connect over SSH" 15 || return 1
  sleep 1
  shot "add-remote-form"
  ui_tap_edit0 || return 1
  sleep 1.2
  adb_shell input text "x" >/dev/null
  sleep 1
  shot "add-remote-form-keyboard"
  close_to_home_touch
}

soak_settings_look_touch() {
  if ! { ui_tap_text "Settings" exact || ui_tap_text "Settings" contains; }; then
    if ! { ui_tap_text "See more" contains || ui_tap_text "More" exact; }; then
      return 1
    fi
    sleep 1.2
    # The wide touch shell keeps Settings at the bottom of the See more menu.
    if ! { ui_dump && python3 "$UI_PY" has "$UI_XML" "Settings" &&
           { ui_tap_text "Settings" exact || ui_tap_text "Settings" contains; }; }; then
      local found=0
      for _ in $(seq 1 8); do
        adb_shell input swipe "$((SCREEN_W * 70 / 100))" "$((SCREEN_H * 85 / 100))" \
          "$((SCREEN_W * 70 / 100))" "$((SCREEN_H * 45 / 100))" 300 >/dev/null
        sleep 0.8
        ui_dump || return 1
        if python3 "$UI_PY" has "$UI_XML" "Settings"; then
          ui_tap_text "Settings" exact || ui_tap_text "Settings" contains || return 1
          found=1
          break
        fi
      done
      [ "$found" = 1 ] || return 1
    fi
  fi
  sleep 2
  ui_wait_text "Appearance" 10 || ui_wait_text "APPEARANCE" 5 || true
  shot "settings"
  ui_tap_scroll "Choose with pictures" contains || return 1
  sleep 2
  ui_wait_text "Choose how Airclone looks" 15 || return 1
  shot "look-chooser"
  close_to_home_touch
}

soak_extra_screens_touch() {
  if ui_tap_text "Transfers" exact || ui_tap_text "Transfers" contains; then
    sleep 2
    shot "transfers"
    adb_shell input keyevent 4 >/dev/null
    sleep 1.2
    close_to_home_touch || true
  elif ui_tap_text "New" exact || ui_tap_text "New" contains; then
    sleep 1.5
    shot "new-menu"
    adb_shell input keyevent 4 >/dev/null
    sleep 1
  fi
  return 0
}

wait_home_ready() {
  local deadline=$(( $(date +%s) + 30 )) marker
  while [ "$(date +%s)" -lt "$deadline" ]; do
    if ui_dump; then
      if python3 "$UI_PY" has "$UI_XML" "Use this look"; then
        if ui_tap_text "Use this look" exact || ui_tap_text "Use this look" contains; then
          sleep 2
          continue
        fi
      fi
      # "Internal storage" is hidden when the device section is closed in
      # 1.3.1; the section headers and the other home rows are visible in both
      # versions.
      for marker in "This phone" "This tablet" "This PC" "This computer" "This TV" "Folders" "Devices and drives" "Download" "Add a remote" "Cloud"; do
        if python3 "$UI_PY" has "$UI_XML" "$marker"; then
          return 0
        fi
      done
    fi
    sleep 2
  done
  return 1
}

# --- monitor ----------------------------------------------------------------
printf 'timestamp\telapsed_s\temu_pid\temu_alive\temu_state\trss_mb\tcpu_pct\tadb_state\tshell_ok\tapp_pid\tdisk_used_mb\ttombstones\tnote\n' > "$OUT/monitor.tsv"
SOAK_START_EPOCH="$(date +%s)"
export SOAK_START_EPOCH OUT SERIAL PKG ADB EMU_PID TOMBSTONES_READABLE TOMBSTONES_BASELINE

monitor_loop() {
  local prev_ticks="" prev_epoch="" adb_streak=0 clk
  clk=$(getconf CLK_TCK 2>/dev/null || echo 100)
  while [ ! -f "$OUT/STOP_MONITOR" ]; do
    local now ts elapsed alive state rss_kb rss_mb ticks cpu_pct adb_state shell_ok app_pid disk_mb tomb note
    now=$(date +%s); ts=$(date -u +%FT%TZ); elapsed=$((now - SOAK_START_EPOCH))
    alive=0; state="gone"; rss_kb=0; ticks=""; cpu_pct="0.0"
    if emu_alive "$EMU_PID"; then
      alive=1
      state=$(awk '{print $3}' "/proc/$EMU_PID/stat" 2>/dev/null || echo "?")
      ticks=$(awk '{print $14+$15}' "/proc/$EMU_PID/stat" 2>/dev/null || echo "")
      rss_kb=$(awk '/^VmRSS:/ {print $2}' "/proc/$EMU_PID/status" 2>/dev/null || echo 0)
    fi
    rss_mb=$(awk -v k="$rss_kb" 'BEGIN{printf "%.0f", k/1024}')
    if [ -n "$ticks" ] && [ -n "$prev_ticks" ] && [ "$now" -gt "$prev_epoch" ]; then
      cpu_pct=$(awk -v d="$((ticks - prev_ticks))" -v c="$clk" -v t="$((now - prev_epoch))" 'BEGIN{printf "%.1f", d/c/t*100}')
    fi
    prev_ticks="$ticks"; prev_epoch="$now"

    adb_state=$(timeout 10 "$ADB" -s "$SERIAL" get-state 2>/dev/null | tr -d '\r' || true)
    [ -n "$adb_state" ] || adb_state="error"
    shell_ok=0
    if [ "$adb_state" = "device" ]; then
      if timeout 10 "$ADB" -s "$SERIAL" shell echo ok >/dev/null 2>&1; then shell_ok=1; fi
    fi
    app_pid=$(timeout 10 "$ADB" -s "$SERIAL" shell pidof "$PKG" 2>/dev/null | tr -d '\r' | awk '{print $1}' || true)
    disk_mb=$(df -m --output=used / 2>/dev/null | tail -1 | tr -d ' ' || echo 0)
    tomb=""
    note=""
    if [ "$TOMBSTONES_READABLE" = 1 ] && [ "$shell_ok" = 1 ]; then
      tomb=$(timeout 10 "$ADB" -s "$SERIAL" shell 'ls /data/tombstones 2>/dev/null' 2>/dev/null | tr -d '\r' | grep -c . || true)
    fi

    if [ "$alive" = 0 ] && [ ! -f "$OUT/FAIL" ]; then
      note="emulator-exited"
      printf 'emulator exited (pid %s, poll at %s)\n' "$EMU_PID" "$ts" > "$OUT/FAIL"
      printf '[soak %s] FAIL: emulator exited (pid %s)\n' "$(date -u +%H:%M:%S)" "$EMU_PID" >> "$OUT/soak.log"
    fi
    if [ "$adb_state" = "device" ] && [ "$shell_ok" = 1 ]; then
      adb_streak=0
      if [ ! -f "$OUT/FAIL" ]; then
        crash=$(timeout 15 "$ADB" -s "$SERIAL" logcat -d -b crash -v brief 2>/dev/null | grep -m1 -E 'FATAL EXCEPTION|Fatal signal' || true)
        if [ -n "$crash" ]; then
          note="crash"
          timeout 15 "$ADB" -s "$SERIAL" logcat -d -b crash -v brief > "$OUT/crash.logcat" 2>/dev/null || true
          printf 'app crash: %s\n' "$crash" > "$OUT/FAIL"
          printf '[soak %s] FAIL: app crash: %s\n' "$(date -u +%H:%M:%S)" "$crash" >> "$OUT/soak.log"
        elif [ "$TOMBSTONES_READABLE" = 1 ] && [ "${tomb:-0}" -gt "$TOMBSTONES_BASELINE" ]; then
          note="tombstone"
          printf 'new tombstone: %s (baseline %s)\n' "$tomb" "$TOMBSTONES_BASELINE" > "$OUT/FAIL"
          printf '[soak %s] FAIL: new tombstone count %s\n' "$(date -u +%H:%M:%S)" "$tomb" >> "$OUT/soak.log"
        fi
      fi
    else
      adb_streak=$((adb_streak + 1))
      if [ "$adb_streak" -ge 3 ] && [ ! -f "$OUT/FAIL" ]; then
        note="adb-frozen"
        printf 'adb frozen for %s polls (%s, shell_ok=%s)\n' "$adb_streak" "$adb_state" "$shell_ok" > "$OUT/FAIL"
        printf '[soak %s] FAIL: adb frozen for %s polls\n' "$(date -u +%H:%M:%S)" "$adb_streak" >> "$OUT/soak.log"
      fi
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
      "$ts" "$elapsed" "$EMU_PID" "$alive" "$state" "$rss_mb" "$cpu_pct" \
      "$adb_state" "$shell_ok" "${app_pid:-}" "${disk_mb:-0}" "${tomb:-}" "$note" >> "$OUT/monitor.tsv"
    sleep 10
  done
}

# --- interaction ------------------------------------------------------------
CYCLE=0
PREV_HASH=""
TOTAL_SHOTS=0
UNIQUE_HASHES="$OUT/shot-hashes.txt"
: > "$UNIQUE_HASHES"

shot() { # name [allow_same]
  local name="$1" allow_same="${2:-0}"
  [ -f "$OUT/FAIL" ] && return 0
  local file
  file="$SHOT_DIR/$(printf '%03d' "$CYCLE")-${name}.png"
  if ! emu_alive "$EMU_PID"; then
    fail "emulator exited (pid $EMU_PID)"
    return 0
  fi
  if ! timeout 25 "$ADB" -s "$SERIAL" exec-out screencap -p > "$file.tmp" 2>/dev/null; then
    rm -f "$file.tmp"
    if ! emu_alive "$EMU_PID"; then fail "emulator exited (pid $EMU_PID)"; else fail "screencap failed ($name)"; fi
    return 0
  fi
  mv "$file.tmp" "$file"
  local analysis
  analysis=$(python3 - "$file" <<'PY'
import sys
try:
    from PIL import Image
    im = Image.open(sys.argv[1]).convert("L")
    w, h = im.size
    hist = im.histogram()
    total = w * h
    bright = sum(hist[9:]) / total
    mean = sum(i * c for i, c in enumerate(hist)) / total
    print(f"ok {w} {h} {mean:.2f} {bright:.6f}")
except Exception:
    print("bad 0 0 0 0")
PY
)
  local status w h mean bright
  read -r status w h mean bright <<< "$analysis"
  if [ "$status" != "ok" ] || [ "${w:-0}" -lt 100 ] || [ "${h:-0}" -lt 100 ]; then
    fail "bad screenshot $name ($analysis)"
    return 0
  fi
  local hash
  hash=$(sha256sum "$file" | cut -d' ' -f1)
  printf '%s\t%s\t%sx%s\t%s\t%s\t%s\t%s\n' \
    "$CYCLE" "$name" "$w" "$h" "$mean" "$bright" "$hash" "${file#"$OUT"/}" >> "$OUT/screenshots.tsv"
  TOTAL_SHOTS=$((TOTAL_SHOTS + 1))
  grep -qx "$hash" "$UNIQUE_HASHES" || printf '%s\n' "$hash" >> "$UNIQUE_HASHES"
  if awk -v m="$mean" -v b="$bright" 'BEGIN{exit !(m < 0.5 || b < 0.0005)}'; then
    fail "black screenshot $name (mean=$mean bright=$bright ${w}x${h})"
    return 0
  fi
  if [ -n "$PREV_HASH" ] && [ "$hash" = "$PREV_HASH" ] && [ "$allow_same" != 1 ]; then
    fail "identical screenshot $name (same as previous)"
    return 0
  fi
  PREV_HASH="$hash"
}

open_app() {
  timeout 15 "$ADB" -s "$SERIAL" shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 || true
  for _ in $(seq 1 10); do
    [ -n "$(adb_shell pidof "$PKG" | awk '{print $1}')" ] && break
    sleep 1
  done
  sleep 3
  if [ "$INTRO_DONE" = 0 ]; then
    if wait_home_ready; then INTRO_DONE=1; fi
  fi
  sleep 2
  if [ -z "$(adb_shell pidof "$PKG" | awk '{print $1}')" ]; then
    fail "app not running after launch"
  fi
}

scroll_app() {
  local x=$((SCREEN_W / 2)) y1=$((SCREEN_H * 72 / 100)) y2=$((SCREEN_H * 28 / 100))
  adb_shell input swipe "$x" "$y1" "$x" "$y2" 300 >/dev/null
  sleep 1
  adb_shell input swipe "$x" "$y2" "$x" "$y1" 300 >/dev/null
  sleep 1
}

change_screens() {
  local y=$((SCREEN_H * 95 / 100))
  local x_settings=$((SCREEN_W * 50 / 100)) x_transfers=$((SCREEN_W * 92 / 100))
  # Settings is a full page with a back arrow; back out before Transfers.
  adb_shell input tap "$x_settings" "$y" >/dev/null; sleep 2
  shot "settings"
  adb_shell input keyevent 4 >/dev/null; sleep 1
  adb_shell input tap "$x_transfers" "$y" >/dev/null; sleep 2
  shot "transfers"
  adb_shell input keyevent 4 >/dev/null; sleep 1
}

change_screens_wide() {
  # Tablet/wide touch shell: open the New menu (a screen change), screenshot
  # it, and close it again.
  if ui_tap_text "New" exact || ui_tap_text "New" contains; then
    sleep 2
    shot "new-menu"
    adb_shell input keyevent 4 >/dev/null
    sleep 1
  else
    fail "New button not found in the wide touch shell"
  fi
}

go_home() {
  adb_shell input keyevent 3 >/dev/null
  sleep 2
}

reopen_app() {
  timeout 15 "$ADB" -s "$SERIAL" shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 || true
  sleep 4
  if [ -z "$(adb_shell pidof "$PKG" | awk '{print $1}')" ]; then
    fail "app not running after reopen"
  fi
}

rotate_test() {
  adb_shell settings put system accelerometer_rotation 0 >/dev/null
  adb_shell settings put system user_rotation 1 >/dev/null
  sleep 2
  shot "landscape"
  adb_shell settings put system user_rotation 0 >/dev/null
  sleep 2
  shot "portrait"
}

# TV: D-pad/BACK/HOME keys only. No touch input and no rotation (fixed screen).
tv_press() { adb_shell input keyevent "$1" >/dev/null; sleep "${2:-1}"; }

tv_dismiss_intro() {
  for _ in $(seq 1 15); do
    if ! ui_dump; then return 0; fi
    if ! python3 "$UI_PY" has "$UI_XML" "Use this look"; then return 0; fi
    adb_shell input keyevent 20 >/dev/null; sleep 0.4
    adb_shell input keyevent 23 >/dev/null; sleep 1
  done
  fail "look intro not dismissed with the D-pad"
  return 1
}

tv_open() {
  adb_shell am force-stop "$PKG" >/dev/null
  sleep 1
  timeout 15 "$ADB" -s "$SERIAL" shell monkey -p "$PKG" -c android.intent.category.LEANBACK_LAUNCHER 1 >/dev/null 2>&1 || true
  for _ in $(seq 1 15); do
    [ -n "$(adb_shell pidof "$PKG" | awk '{print $1}')" ] && break
    sleep 1
  done
  sleep 18
  if [ "$INTRO_DONE" = 0 ]; then
    if tv_dismiss_intro; then INTRO_DONE=1; fi
    sleep 2
  fi
  if [ -z "$(adb_shell pidof "$PKG" | awk '{print $1}')" ]; then
    fail "app not running after TV launch"
  fi
  for _ in $(seq 1 20); do
    if ui_dump && python3 "$UI_PY" has "$UI_XML" "This TV"; then break; fi
    sleep 1
  done
  sleep 1
}

ui_focus_info() { ui_dump || return 1; python3 "$UI_PY" focused "$UI_XML" 2>/dev/null; }

tv_focus_until() { # needle max_presses [keycode]
  local needle="$1" max="${2:-12}" key="${3:-20}" info
  for _ in $(seq 1 "$max"); do
    if info=$(ui_focus_info) && [[ "$info" == *"$needle"* ]]; then return 0; fi
    adb_shell input keyevent "$key" >/dev/null
    sleep 0.7
  done
  info=$(ui_focus_info) && [[ "$info" == *"$needle"* ]]
}

tv_cycle_add_remote() {
  tv_focus_until "Add a remote" 12 20 || return 1
  adb_shell input keyevent 23 >/dev/null; sleep 2
  ui_wait_text "Add a cloud" 15 || return 1
  shot "add-remote"
  # Focus the search field (above the first provider tile) and open the keyboard.
  adb_shell input keyevent 19 >/dev/null; sleep 0.8
  local info found
  info=$(ui_focus_info) || return 1
  [[ "$info" == *"Search"* ]] || { tv_focus_until "Search" 4 19 || return 1; }
  adb_shell input keyevent 23 >/dev/null; sleep 1.5
  shot "add-remote-search"
  adb_shell input keyevent 4 >/dev/null; sleep 1.2
  # Pick a provider with a plain form (qingstor when the search filtered, or SFTP).
  found=0
  for _ in $(seq 1 15); do
    info=$(ui_focus_info) || return 1
    case "$info" in
      *qingstor*|*SFTP*) found=1; break ;;
    esac
    adb_shell input keyevent 20 >/dev/null; sleep 0.6
  done
  [ "$found" = 1 ] || return 1
  adb_shell input keyevent 23 >/dev/null; sleep 2
  ui_wait_text "Connect" 15 || true
  shot "add-remote-form"
  found=0
  for _ in $(seq 1 6); do
    info=$(ui_focus_info) || return 1
    case "$info" in
      *EditText*|*Name*) found=1; break ;;
    esac
    adb_shell input keyevent 20 >/dev/null; sleep 0.6
  done
  [ "$found" = 1 ] || return 1
  adb_shell input keyevent 23 >/dev/null; sleep 1.5
  shot "add-remote-form-keyboard"
  adb_shell input keyevent 4 >/dev/null; sleep 1.2
  adb_shell input keyevent 4 >/dev/null; sleep 1.2
  adb_shell input keyevent 4 >/dev/null; sleep 1.5
  return 0
}

tv_cycle_settings_look() {
  adb_shell input keyevent 21 >/dev/null; sleep 0.8
  tv_focus_until "Settings" 12 20 || return 1
  adb_shell input keyevent 23 >/dev/null; sleep 2
  ui_wait_text "APPEARANCE" 10 || ui_wait_text "Appearance" 5 || return 1
  shot "settings"
  # 1.3.1 adds a Settings row below this one; leave room for layout growth.
  tv_focus_until "Choose with pictures" 8 20 || return 1
  adb_shell input keyevent 23 >/dev/null; sleep 2
  ui_wait_text "Choose how Airclone looks" 15 || return 1
  shot "look-chooser"
  adb_shell input keyevent 4 >/dev/null; sleep 1.2
  adb_shell input keyevent 4 >/dev/null; sleep 1.5
  return 0
}

tv_cycle_transfers() {
  adb_shell input keyevent 21 >/dev/null; sleep 0.8
  tv_focus_until "Transfers" 10 20 || return 1
  adb_shell input keyevent 23 >/dev/null; sleep 2
  shot "transfers"
  adb_shell input keyevent 4 >/dev/null; sleep 1.2
  return 0
}

tv_cycle() {
  PREV_HASH=""
  tv_open
  [ -f "$OUT/FAIL" ] && return 0
  shot "open"
  tv_press 22 1; shot "right"
  tv_press 20 1; shot "down"
  if ! tv_cycle_add_remote; then fail "TV: Add a remote / search / form / keyboard failed"; return 0; fi
  [ -f "$OUT/FAIL" ] && return 0
  if ! tv_cycle_settings_look; then fail "TV: Settings / look chooser failed"; return 0; fi
  [ -f "$OUT/FAIL" ] && return 0
  if ! tv_cycle_transfers; then fail "TV: Transfers failed"; return 0; fi
  [ -f "$OUT/FAIL" ] && return 0
  tv_press 3 2; shot "home"
  timeout 15 "$ADB" -s "$SERIAL" shell monkey -p "$PKG" -c android.intent.category.LEANBACK_LAUNCHER 1 >/dev/null 2>&1 || true
  sleep 4
  shot "reopen"
}

# --- soak loop --------------------------------------------------------------
END_EPOCH=$((SOAK_START_EPOCH + MINUTES * 60))
if [ ! -f "$OUT/FAIL" ]; then
  write_ui_helper
  monitor_loop &
  MON_PID=$!
  say "soaking for $MINUTES min (until $(date -u -d "@$END_EPOCH" +%FT%TZ))"
  while [ "$(date +%s)" -lt "$END_EPOCH" ]; do
    [ -f "$OUT/FAIL" ] && break
    if ! emu_alive "$EMU_PID"; then fail "emulator exited (pid $EMU_PID)"; break; fi
    CYCLE=$((CYCLE + 1))
    if [ "$IS_TV" = 1 ]; then
      tv_cycle
    else
      PREV_HASH=""
      open_app;    [ -f "$OUT/FAIL" ] && break
      shot "open"
      scroll_app;  [ -f "$OUT/FAIL" ] && break
      shot "scroll" 1
      if ! soak_add_remote_touch; then fail "could not open Add a remote / search / form"; fi
      [ -f "$OUT/FAIL" ] && break
      if ! soak_settings_look_touch; then fail "could not open Settings / look chooser"; fi
      [ -f "$OUT/FAIL" ] && break
      soak_extra_screens_touch
      [ -f "$OUT/FAIL" ] && break
      go_home;     [ -f "$OUT/FAIL" ] && break
      shot "home"
      reopen_app;  [ -f "$OUT/FAIL" ] && break
      shot "reopen"
      rotate_test
    fi
    sleep 1
  done
  say "loop ended after $CYCLE cycle(s)"
  touch "$OUT/STOP_MONITOR"
  kill "$MON_PID" 2>/dev/null || true
  wait "$MON_PID" 2>/dev/null || true
  MON_PID=""
fi

# --- result + summary -------------------------------------------------------
REASON=""
[ -f "$OUT/FAIL" ] && REASON=$(head -1 "$OUT/FAIL")
if [ -z "$REASON" ] && [ "$(wc -l < "$UNIQUE_HASHES")" -lt 2 ]; then
  REASON="all screenshots identical"
fi
if [ -z "$REASON" ] && ! emu_alive "$EMU_PID"; then
  REASON="emulator exited before the end of the run"
fi
if [ -n "$REASON" ]; then RESULT="FAIL"; printf '%s\n' "$REASON" > "$OUT/FAIL"; else RESULT="PASS"; fi

# Stop the emulator and keep its exit code.
if [ -n "$EMU_PID" ]; then
  if emu_alive "$EMU_PID"; then
    say "stopping emulator"
    timeout 15 "$ADB" -s "$SERIAL" emu kill >/dev/null 2>&1 || true
    for _ in $(seq 1 60); do emu_alive "$EMU_PID" || break; sleep 0.5; done
    if emu_alive "$EMU_PID"; then
      kill -TERM "$EMU_PID" 2>/dev/null || true
      for _ in $(seq 1 20); do emu_alive "$EMU_PID" || break; sleep 0.5; done
      if emu_alive "$EMU_PID"; then kill -KILL "$EMU_PID" 2>/dev/null || true; fi
    fi
  fi
  if wait "$EMU_PID" 2>/dev/null; then EMU_EXIT_CODE=0; else EMU_EXIT_CODE=$?; fi
  printf '%s\n' "$EMU_EXIT_CODE" > "$OUT/emulator.exit"
  EMU_PID=""
fi
CLEANED=1
if [ -n "$XVFB_PID" ]; then kill "$XVFB_PID" 2>/dev/null || true; wait "$XVFB_PID" 2>/dev/null || true; fi

rows=$(( $(wc -l < "$OUT/monitor.tsv" 2>/dev/null || echo 1) - 1 ))
[ "$rows" -lt 0 ] && rows=0
peak_rss=$(awk -F'\t' 'NR>1{if($6+0>m)m=$6+0}END{printf "%.0f", m+0}' "$OUT/monitor.tsv" 2>/dev/null || echo 0)
peak_cpu=$(awk -F'\t' 'NR>1{if($7+0>m)m=$7+0}END{printf "%.1f", m+0}' "$OUT/monitor.tsv" 2>/dev/null || echo 0)
adb_failures=$(awk -F'\t' 'NR>1 && ($8!="device" || $9!="1"){n++}END{print n+0}' "$OUT/monitor.tsv" 2>/dev/null || echo 0)
disk_mb=$(df -m --output=used / 2>/dev/null | tail -1 | tr -d ' ' || echo 0)
unique_shots=$(wc -l < "$UNIQUE_HASHES" 2>/dev/null || echo 0)
emu_version=$("$EMULATOR" -version 2>&1 | head -1 || true)

{
  printf 'result=%s\n' "$RESULT"
  printf 'reason=%s\n' "$REASON"
  printf 'avd=%s\n' "$AVD"
  printf 'gpu_mode=%s\n' "$GPU_MODE"
  printf 'apk_source=%s\n' "$APK_SOURCE"
  printf 'apk_release=%s\n' "$APK_RELEASE_LABEL"
  printf 'apk_path=%s\n' "$APK"
  printf 'apk_sha256=%s\n' "$APK_SHA256"
  printf 'apk_version_name=%s\n' "$APK_VERSION_NAME"
  printf 'apk_version_code=%s\n' "$APK_VERSION_CODE"
  printf 'install_uninstalled_first=%s\n' "$UNINSTALLED_FIRST"
  printf 'device_kind=%s\n' "$(if [ "$IS_TV" = 1 ]; then echo tv; elif [ "$WIDE_TOUCH" = 1 ]; then echo wide-touch; else echo compact-touch; fi)"
  printf 'minutes_requested=%s\n' "$MINUTES"
  printf 'soak_seconds=%s\n' "$(( $(date +%s) - SOAK_START_EPOCH ))"
  printf 'boot_seconds=%s\n' "${BOOT_SECONDS:-}"
  printf 'emulator_pid=%s\n' "$(cat "$OUT/emulator.pid" 2>/dev/null || true)"
  printf 'emulator_exit_code=%s\n' "${EMU_EXIT_CODE:-}"
  printf 'monitor_rows=%s\n' "$rows"
  printf 'peak_rss_mb=%s\n' "$peak_rss"
  printf 'peak_cpu_pct=%s\n' "$peak_cpu"
  printf 'adb_failures=%s\n' "$adb_failures"
  printf 'screenshots=%s\n' "$TOTAL_SHOTS"
  printf 'unique_screenshots=%s\n' "$unique_shots"
  printf 'disk_used_mb=%s\n' "$disk_mb"
  printf 'emulator_version=%s\n' "$emu_version"
  printf 'started_utc=%s\n' "$START_UTC"
  printf 'ended_utc=%s\n' "$(date -u +%FT%TZ)"
} > "$OUT/summary.txt"
cat "$OUT/summary.txt" >> "$OUT/soak.log"

say "$RESULT${REASON:+: $REASON} (boot ${BOOT_SECONDS:-?}s, exit ${EMU_EXIT_CODE:-?}, peak ${peak_rss} MB, ${peak_cpu}% CPU, ${TOTAL_SHOTS} shots)"
if [ "$RESULT" != "PASS" ]; then exit 1; fi
