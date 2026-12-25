#!/usr/bin/env bash
# Functional check of Airclone on an Android emulator against three local test
# servers: SFTP, FTP and WebDAV.
#
#   dev/android/emulator-check.sh [avd] [gpu mode]   (gpu mode default host)
#   e.g. dev/android/emulator-check.sh airclone_phone host
#
# Starts the AVD headless, installs the published v1.3.0 x86_64 APK after
# checking it against the release SHA256SUMS, starts the pinned rclone from
# its GitHub release (SHA-256 checked against the release SHA256SUMS) as three
# `rclone serve` servers bound to
# 127.0.0.1 on this VM with invented names/passwords generated at run time,
# and reaches them from the emulator through adb reverse. Then, through the
# app's own UI only (adb input + uiautomator text):
#   - allow file access,
#   - add all three remotes (SFTP, WebDAV, FTP),
#   - browse the seeded file on each,
#   - upload a local file from Download to each remote and download it back to
#     Documents, comparing SHA-256 against the source,
#   - force-stop and restart the app, then check the three saved connections
#     are still listed and one still opens its seeded file.
#
# rclone is used only to run the test servers and to read the server folders'
# bytes; it is never called past the app to create remotes or transfer files.
# Every app step depends on Flutter semantics being visible to uiautomator; if
# the dump has no text the script fails at that step and writes the UI dump
# and a screenshot, rather than falling back to rclone's RC API.
#
# Output (summary.txt, steps.tsv, logs, screenshots) goes to $CHECK_OUT
# (default $HOME/check/<utc>-<avd>). Exit 0 only if every check passed.
#
# EMULATOR_CHECK_JOB can name a trusted local shell file that defines
# emulator_check_job. The harness runs it after APK installation, with the UI
# helpers available. It uses a read-only AVD and skips the smoke-test fixtures.
set -Eeuo pipefail
trap 'echo "FAIL: line $LINENO: $BASH_COMMAND" >&2' ERR

usage() { echo "usage: $0 [avd] [gpu mode] [--apk FILE --apk-sha256 HEX]" >&2; exit 2; }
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
[ "$#" -le 2 ] || usage

ANDROID_HOME="${ANDROID_HOME:-$HOME/android-sdk}"
RCLONE_VERSION="v1.76.1"
RCLONE_BASE="${RCLONE_BASE_URL:-https://github.com/rclone/rclone/releases/download/${RCLONE_VERSION}}"
RCLONE_ZIP="rclone-${RCLONE_VERSION}-linux-amd64.zip"
RCLONE_SHA256="76e009a1d5d9325eeec3f9e0f6140c48f7b06a8cc66cec4d8ce8f1024ffa6c31"
RELEASE_TAG="v1.3.0"
RELEASE_BASE="${AIRCLONE_RELEASE_BASE:-https://github.com/GigaionLLC/Airclone/releases/download/${RELEASE_TAG}}"
APK_NAME="airclone-android-x86_64.apk"
PKG="com.gigaionllc.airclone"
SERIAL="${EMULATOR_SERIAL:-emulator-5554}"
ADB="$ANDROID_HOME/platform-tools/adb"
EMULATOR="$ANDROID_HOME/emulator/emulator"
AVD="${1:-${ANDROID_AVD:-airclone_phone}}"
GPU_MODE="${2:-${GPU_MODE:-host}}"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUT="${CHECK_OUT:-$HOME/check/${STAMP}-${AVD}}"
SHOT_DIR="$OUT/screenshots"
UI_PY="$OUT/ui.py"
UI_XML="$OUT/ui.xml"
BOOT_TIMEOUT="${BOOT_TIMEOUT:-180}"
APK=""
APK_SHA256=""
APK_SOURCE=""
APK_RELEASE_LABEL="$RELEASE_TAG"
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

INSTALL_JOB="${EMULATOR_CHECK_JOB:-}"
if [ -n "$INSTALL_JOB" ]; then
  if [ ! -f "$INSTALL_JOB" ] || [ ! -r "$INSTALL_JOB" ]; then
    echo "error: unreadable installed job" >&2
    exit 2
  fi
  [ "$GPU_MODE" = host ] || { echo "error: an installed job requires -gpu host" >&2; exit 2; }
fi

say() { printf '[check %s] %s\n' "$(date -u +%H:%M:%S)" "$*" | tee -a "$OUT/check.log"; }
record() { printf '%s\t%s\n' "$1" "$2" >> "$OUT/steps.tsv"; }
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
printf 'step\tdetail\n' > "$OUT/steps.tsv"
START_UTC="$(date -u +%FT%TZ)"
EXPECTED_STEPS="servers boot apk launch file_access add_remotes connect_sftp connect_webdav connect_ftp browse_sftp browse_webdav browse_ftp upload_sftp upload_webdav upload_ftp download_sftp download_webdav download_ftp restart_saved_sftp restart_saved_webdav restart_saved_ftp restart_browse"
FULL_RUN=0
if [ -n "$INSTALL_JOB" ]; then
  EXPECTED_STEPS="boot apk installed_job"
fi

EMU_PID=""
XVFB_PID=""
RCLONE_BIN=""
SERVER_PIDS=()
CLEANED=0

emu_alive() {
  local pid="${1:-$EMU_PID}"
  [ -n "$pid" ] && [ -r "/proc/$pid/stat" ] || return 1
  local st
  st=$(awk '{print $3}' "/proc/$pid/stat" 2>/dev/null || true)
  [ -n "$st" ] && [ "$st" != "Z" ]
}

# shellcheck disable=SC2317  # called from the EXIT trap
write_summary() {
  local rc="$1" result reason file_access missing s
  file_access=$(awk -F'\t' '$1=="file_access"{print $2; exit}' "$OUT/steps.tsv" 2>/dev/null || true)
  [ -n "$file_access" ] || file_access=none
  missing=""
  for s in $EXPECTED_STEPS; do
    if ! awk -F'\t' -v s="$s" '$1==s{f=1} END{exit !f}' "$OUT/steps.tsv" 2>/dev/null; then
      missing="${missing:+$missing,}$s"
    fi
  done
  [ -n "$missing" ] || missing=none
  if [ -f "$OUT/FAIL" ]; then
    result="FAIL"; reason=$(head -1 "$OUT/FAIL")
  elif [ "$rc" -eq 0 ] && [ "$FULL_RUN" = 1 ] && [ "$missing" = none ]; then
    result="PASS"; reason=""
  else
    result="FAIL"
    if [ "$rc" -ne 0 ]; then
      reason="exited $rc without a reason"
    else
      reason="stopped before the full run"
    fi
  fi
  {
    printf 'result=%s\n' "$result"
    printf 'reason=%s\n' "$reason"
    printf 'full_run=%s\n' "$([ "$FULL_RUN" = 1 ] && echo yes || echo no)"
    printf 'file_access=%s\n' "$file_access"
    printf 'steps_not_run=%s\n' "$missing"
    printf 'avd=%s\n' "$AVD"
    printf 'gpu_mode=%s\n' "$GPU_MODE"
    printf 'rclone_version=%s\n' "$RCLONE_VERSION"
    printf 'rclone_sha256=%s\n' "$RCLONE_SHA256"
    printf 'apk_release=%s\n' "$APK_RELEASE_LABEL"
    printf 'apk_source=%s\n' "$APK_SOURCE"
    printf 'apk_path=%s\n' "$APK"
    printf 'apk_sha256=%s\n' "$APK_SHA256"
    printf 'apk_version_name=%s\n' "$APK_VERSION_NAME"
    printf 'apk_version_code=%s\n' "$APK_VERSION_CODE"
    printf 'install_uninstalled_first=%s\n' "$UNINSTALLED_FIRST"
    printf 'remote_names=%s,%s,%s\n' "${REMOTE_SFTP:-}" "${REMOTE_WEBDAV:-}" "${REMOTE_FTP:-}"
    printf 'started_utc=%s\n' "$START_UTC"
    printf 'ended_utc=%s\n' "$(date -u +%FT%TZ)"
  } > "$OUT/summary.txt"
  cat "$OUT/summary.txt" >> "$OUT/check.log"
}

# shellcheck disable=SC2317  # called from the EXIT trap
cleanup() {
  local rc=$?
  [ "$CLEANED" = 1 ] && return 0
  CLEANED=1
  trap - EXIT
  if [ -z "$INSTALL_JOB" ] && [ -n "${ADB:-}" ] && [ -x "$ADB" ]; then
    timeout 10 "$ADB" -s "$SERIAL" reverse --remove-all >/dev/null 2>&1 || true
  fi
  if [ "${#SERVER_PIDS[@]}" -gt 0 ]; then
    for pid in "${SERVER_PIDS[@]}"; do kill "$pid" 2>/dev/null || true; done
    for pid in "${SERVER_PIDS[@]}"; do wait "$pid" 2>/dev/null || true; done
  fi
  if [ -n "$EMU_PID" ] && emu_alive "$EMU_PID"; then
    timeout 10 "$ADB" -s "$SERIAL" emu kill >/dev/null 2>&1 || true
    for _ in $(seq 1 20); do emu_alive "$EMU_PID" || break; sleep 0.5; done
    if emu_alive "$EMU_PID"; then kill -TERM "$EMU_PID" 2>/dev/null || true; fi
    sleep 1
    if emu_alive "$EMU_PID"; then kill -KILL "$EMU_PID" 2>/dev/null || true; fi
  fi
  if [ -n "$XVFB_PID" ]; then kill "$XVFB_PID" 2>/dev/null || true; wait "$XVFB_PID" 2>/dev/null || true; fi
  write_summary "$rc"
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# --- pinned rclone from its GitHub release ----------------------------------
fetch_rclone() {
  local dir="$HOME/rclone/$RCLONE_VERSION"
  mkdir -p "$dir"
  local zip="$dir/$RCLONE_ZIP" sums="$dir/SHA256SUMS"
  if [ ! -s "$sums" ]; then
    curl -fL --retry 3 --retry-delay 2 --silent --show-error -o "$sums.part" "$RCLONE_BASE/SHA256SUMS"
    mv "$sums.part" "$sums"
  fi
  local want
  want=$(awk -v f="$RCLONE_ZIP" '{n=$NF; sub(/^\*/,"",n); if (n==f) {print $1; exit}}' "$sums")
  [ -n "$want" ] || { echo "error: no SHA256 for $RCLONE_ZIP in $RCLONE_BASE/SHA256SUMS" >&2; exit 2; }
  [ "$want" = "$RCLONE_SHA256" ] || {
    echo "error: SHA256SUMS changed for $RCLONE_ZIP (got $want, pinned $RCLONE_SHA256)" >&2
    exit 2
  }
  if [ ! -f "$zip" ] || ! printf '%s  %s\n' "$want" "$zip" | sha256sum -c --status -; then
    say "downloading $RCLONE_ZIP"
    curl -fL --retry 3 --retry-delay 2 --silent --show-error -o "$zip.part" "$RCLONE_BASE/$RCLONE_ZIP"
    if ! printf '%s  %s\n' "$want" "$zip.part" | sha256sum -c --status -; then
      rm -f "$zip.part"
      echo "error: SHA256 mismatch for $RCLONE_ZIP" >&2
      exit 2
    fi
    mv "$zip.part" "$zip"
  fi
  local exe="$dir/rclone-${RCLONE_VERSION}-linux-amd64/rclone"
  if [ ! -x "$exe" ]; then
    unzip -q -o "$zip" -d "$dir"
    chmod +x "$exe"
  fi
  [ -x "$exe" ] || { echo "error: rclone binary missing after unzip" >&2; exit 2; }
  env -u RCLONE_VERSION "$exe" version | head -1 | grep -q "rclone $RCLONE_VERSION" ||
    { echo "error: rclone version is not $RCLONE_VERSION" >&2; exit 2; }
  RCLONE_BIN="$exe"
  say "rclone verified: $(env -u RCLONE_VERSION "$RCLONE_BIN" version | head -1) (SHA256 $want)"
}
if [ -z "$INSTALL_JOB" ]; then fetch_rclone; fi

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

if [ -z "$INSTALL_JOB" ]; then
# --- runtime-invented names, passwords and ports ----------------------------
INVENTED="$(od -An -N6 -tx1 /dev/urandom | tr -d ' \n')"
USERNAME="user-${INVENTED}"
PASSWORD="pass-${INVENTED}${INVENTED}"
SUFFIX="$INVENTED"
REMOTE_SFTP="lab-sftp-${SUFFIX}"
REMOTE_WEBDAV="lab-webdav-${SUFFIX}"
REMOTE_FTP="lab-ftp-${SUFFIX}"

free_port() {
  python3 - <<'PY'
import socket
s = socket.socket()
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1])
s.close()
PY
}
free_port_range() { # count
  python3 - "$1" <<'PY'
import socket, sys
count = int(sys.argv[1])
for base in range(30000, 60000, count):
    socks = []
    try:
        for p in range(base, base + count):
            s = socket.socket()
            s.bind(("127.0.0.1", p))
            socks.append(s)
        print(base)
        break
    except OSError:
        pass
    finally:
        for s in socks:
            s.close()
PY
}
SFTP_PORT="$(free_port)"
WEBDAV_PORT="$(free_port)"
FTP_PORT="$(free_port)"
FTP_PASSIVE_BASE="$(free_port_range 10)"
if [ -z "$SFTP_PORT" ] || [ -z "$WEBDAV_PORT" ] || [ -z "$FTP_PORT" ] || [ -z "$FTP_PASSIVE_BASE" ]; then
  echo "error: could not pick free localhost ports" >&2
  exit 2
fi
FTP_PASSIVE_RANGE="${FTP_PASSIVE_BASE}-$((FTP_PASSIVE_BASE + 9))"
say "test servers: sftp=$SFTP_PORT webdav=$WEBDAV_PORT ftp=$FTP_PORT passive=$FTP_PASSIVE_RANGE user=$USERNAME"

# --- start the three test servers on 127.0.0.1 only -------------------------
start_server() { # kind port extra...
  local kind="$1" port="$2"
  shift 2
  local root="$OUT/servers/$kind"
  mkdir -p "$root"
  printf 'seed file for %s %s\n' "$kind" "$SUFFIX" > "$root/seed-${kind}-${SUFFIX}.txt"
  env -u RCLONE_VERSION "$RCLONE_BIN" serve "$kind" "$root" --addr "127.0.0.1:$port" \
    --user "$USERNAME" --pass "$PASSWORD" "$@" > "$OUT/rclone-$kind.log" 2>&1 &
  SERVER_PIDS+=("$!")
  say "rclone serve $kind on 127.0.0.1:$port (root $root)"
}
wait_port() { # port
  local port="$1"
  for _ in $(seq 1 50); do
    if timeout 1 bash -c "exec 3<>/dev/tcp/127.0.0.1/$port" 2>/dev/null; then return 0; fi
    sleep 0.2
  done
  return 1
}
start_server sftp "$SFTP_PORT"
start_server webdav "$WEBDAV_PORT"
start_server ftp "$FTP_PORT" --passive-port "$FTP_PASSIVE_RANGE"
for p in "$SFTP_PORT" "$WEBDAV_PORT" "$FTP_PORT"; do
  wait_port "$p" || { fail "rclone server did not start on 127.0.0.1:$p"; exit 1; }
done
record servers "sftp=$SFTP_PORT webdav=$WEBDAV_PORT ftp=$FTP_PORT passive=$FTP_PASSIVE_RANGE"

# --- source file and local folders ------------------------------------------
head -c 65536 /dev/urandom > "$OUT/source.bin"
SRC_SHA="$(sha256sum "$OUT/source.bin" | awk '{print $1}')"
say "source file sha256=$SRC_SHA"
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

# --- start emulator and wait for boot ---------------------------------------
say "starting $AVD headless: -no-window -gpu $GPU_MODE -port 5554"
EMU_START_EPOCH="$(date +%s)"
AVD_MODE=()
if [ -n "$INSTALL_JOB" ]; then AVD_MODE=(-read-only); fi
"$EMULATOR" -avd "$AVD" -port 5554 -no-window -no-audio -no-boot-anim \
  -no-snapshot -no-metrics -gpu "$GPU_MODE" "${AVD_MODE[@]}" > "$OUT/emulator.log" 2>&1 &
EMU_PID=$!
printf '%s\n' "$EMU_PID" > "$OUT/emulator.pid"

boot_deadline=$((EMU_START_EPOCH + BOOT_TIMEOUT))
while :; do
  if ! emu_alive "$EMU_PID"; then
    fail "emulator exited during boot"
    exit 1
  fi
  state=$(timeout 10 "$ADB" -s "$SERIAL" get-state 2>/dev/null | tr -d '\r' || true)
  if [ "$state" = "device" ]; then
    bc=$(timeout 10 "$ADB" -s "$SERIAL" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)
    if [ "$bc" = "1" ]; then break; fi
  fi
  if [ "$(date +%s)" -ge "$boot_deadline" ]; then
    fail "sys.boot_completed not 1 within ${BOOT_TIMEOUT}s"
    exit 1
  fi
  sleep 2
done
BOOT_SECONDS=$(( $(date +%s) - EMU_START_EPOCH ))
say "booted in ${BOOT_SECONDS}s; installing $APK_NAME"
record boot "seconds=$BOOT_SECONDS"

# Fresh app state for every check run: remove any previous install first.
if [ "$APK_SOURCE" = local ]; then
  say "uninstalling existing $PKG before installing the local APK (a hand-started build may use a different signing key)"
fi
timeout 60 "$ADB" -s "$SERIAL" uninstall "$PKG" >/dev/null 2>&1 || true
UNINSTALLED_FIRST=yes
install_out=""
for _ in 1 2 3; do
  install_out=$(timeout 180 "$ADB" -s "$SERIAL" install "$APK" 2>&1 || true)
  case "$install_out" in
    *Success*) break ;;
    *offline*) sleep 3 ;;
    *) break ;;
  esac
done
printf '%s\n' "$install_out" > "$OUT/install.log"
case "$install_out" in
  *Success*) say "APK installed"; record apk "ok" ;;
  *) fail "APK install failed: $install_out"; exit 1 ;;
esac
if ! read_installed_version; then
  fail "could not read versionName/versionCode from dumpsys package after install"
  exit 1
fi
say "installed APK: versionName=$APK_VERSION_NAME versionCode=$APK_VERSION_CODE sha256=$APK_SHA256"

for key in window_animation_scale transition_animation_scale animator_duration_scale; do
  timeout 10 "$ADB" -s "$SERIAL" shell settings put global "$key" 0 >/dev/null 2>&1 || true
done
timeout 10 "$ADB" -s "$SERIAL" shell settings put secure show_ime_with_hard_keyboard 0 >/dev/null 2>&1 || true
timeout 15 "$ADB" -s "$SERIAL" logcat -b all -c >/dev/null 2>&1 || true

# adb reverse: the app reaches the VM's 127.0.0.1 servers as 127.0.0.1 inside
# the emulator; nothing listens on a LAN address.
adb_reverse_all() {
  local p
  for p in "$SFTP_PORT" "$WEBDAV_PORT" "$FTP_PORT"; do
    timeout 10 "$ADB" -s "$SERIAL" reverse "tcp:$p" "tcp:$p" >/dev/null || return 1
  done
  for p in $(seq "$FTP_PASSIVE_BASE" $((FTP_PASSIVE_BASE + 9))); do
    timeout 10 "$ADB" -s "$SERIAL" reverse "tcp:$p" "tcp:$p" >/dev/null || return 1
  done
}
if [ -z "$INSTALL_JOB" ]; then
  adb_reverse_all || { fail "adb reverse failed"; exit 1; }
  say "adb reverse set for sftp/webdav/ftp and FTP passive ports"
fi

adb_shell() { timeout 20 "$ADB" -s "$SERIAL" shell "$@" 2>/dev/null | tr -d '\r' || true; }

wm_size=$(adb_shell wm size | awk '/Physical size:/ {print $3; exit}')
SCREEN_W="${wm_size%x*}"
SCREEN_H="${wm_size#*x}"
case "$SCREEN_W" in ''|*[!0-9]*) SCREEN_W=1080; SCREEN_H=2400 ;; esac
case "$SCREEN_H" in ''|*[!0-9]*) SCREEN_W=1080; SCREEN_H=2400 ;; esac
say "screen ${SCREEN_W}x${SCREEN_H}"

if [ -z "$INSTALL_JOB" ]; then
  adb_shell mkdir -p /sdcard/Download /sdcard/Documents
  adb_shell rm -f "/sdcard/Download/upload-*.bin" "/sdcard/Documents/upload-*.bin" >/dev/null
  for kind in sftp webdav ftp; do
    "$ADB" -s "$SERIAL" push "$OUT/source.bin" "/sdcard/Download/upload-${kind}-${SUFFIX}.bin" >/dev/null
  done
fi

# --- UI helper (uiautomator text + fields) ----------------------------------
cat > "$UI_PY" <<'PY'
#!/usr/bin/env python3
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

def edit_nodes(root):
    out = []
    for n in root.iter("node"):
        if is_edit(n):
            b = bounds(n)
            if b:
                out.append((b[1], b[0], b, n))
    out.sort(key=lambda x: (x[0], x[1]))
    return out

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
    ed = edit_nodes(root)
    if not ed:
        sys.exit(1)
    x, y = center(ed[0][2])
    print(x, y)
    sys.exit(0)

if cmd == "field":
    label = sys.argv[3]
    ordinal = int(sys.argv[4]) if len(sys.argv) > 4 else -1
    ed = edit_nodes(root)
    # Flutter exposes the field's label in the hint attribute, first line:
    # "Host *\nSSH host to connect to." Match that first.
    for _, _, b, n in ed:
        first = (n.get("hint") or "").strip().split("\n")[0].strip()
        if first == label or first == label + " *" or first.rstrip(" *") == label:
            x, y = center(b)
            print(x, y)
            sys.exit(0)
    labels = []
    for n in root.iter("node"):
        if is_edit(n):
            continue
        b = bounds(n)
        if not b:
            continue
        t, d = vals(n)
        for s in (t, d):
            if s and (s == label or s == label + " *" or s.startswith(label + " ")):
                labels.append(b)
                break
    if labels:
        lb = labels[0]
        cands = []
        for _, _, b, _ in ed:
            if b[1] >= lb[1] - 20 and b[0] < lb[2] and b[2] > lb[0]:
                cands.append((abs(b[1] - lb[3]), b))
        if cands:
            cands.sort()
            x, y = center(cands[0][1])
            print(x, y)
            sys.exit(0)
        below = [(b[1] - lb[1], b) for _, _, b, _ in ed if b[1] >= lb[1] - 20]
        if below:
            below.sort()
            x, y = center(below[0][1])
            print(x, y)
            sys.exit(0)
    if 0 <= ordinal < len(ed):
        x, y = center(ed[ordinal][2])
        print(x, y)
        sys.exit(0)
    sys.exit(1)

if cmd == "fieldstate":
    label = sys.argv[3]
    for _, _, _, n in edit_nodes(root):
        first = (n.get("hint") or "").strip().split("\n")[0].strip()
        if first == label or first == label + " *" or first.rstrip(" *") == label:
            print(("1" if n.get("focused") == "true" else "0") + "\t" + (n.get("text") or "").strip())
            sys.exit(0)
    sys.exit(1)

if cmd == "switch":
    for n in root.iter("node"):
        b = bounds(n)
        if not b:
            continue
        rid = n.get("resource-id") or ""
        cls = n.get("class") or ""
        if "switch_widget" in rid or "Switch" in cls or n.get("checkable") == "true":
            x, y = center(b)
            print(x, y)
            sys.exit(0)
    sys.exit(1)

if cmd == "dump":
    for n in root.iter("node"):
        t, d = vals(n)
        b = bounds(n)
        if (t or d) and b:
            print(f"{b[0]},{b[1]},{b[2]},{b[3]} {n.get('class')} text={t!r} desc={d!r}")
    sys.exit(0)

sys.exit(2)
PY

ui_dump() {
  for _ in 1 2 3; do
    if timeout 15 "$ADB" -s "$SERIAL" shell uiautomator dump /sdcard/window.xml >/dev/null 2>&1 &&
       timeout 15 "$ADB" -s "$SERIAL" shell cat /sdcard/window.xml 2>/dev/null | tr -d '\r' > "$UI_XML" &&
       grep -q '<hierarchy' "$UI_XML"; then
      return 0
    fi
    sleep 1
  done
  return 1
}
screenshot() { # name
  timeout 25 "$ADB" -s "$SERIAL" exec-out screencap -p > "$SHOT_DIR/$1.png" 2>/dev/null || true
}
ui_wait_text() { # text timeout_s
  local deadline=$(( $(date +%s) + ${2:-20} ))
  while [ "$(date +%s)" -le "$deadline" ]; do
    if ui_dump && python3 "$UI_PY" has "$UI_XML" "$1"; then return 0; fi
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
ui_scroll_find() { # text [exact|contains]
  local text="$1" mode="${2:-exact}" direction
  ui_dump || return 1
  if python3 "$UI_PY" tap "$UI_XML" "$text" "$mode" >/dev/null 2>&1; then return 0; fi
  for direction in down up; do
    for _ in $(seq 1 8); do
      if [ "$direction" = down ]; then
        adb_shell input swipe "$((SCREEN_W / 2))" "$((SCREEN_H * 60 / 100))" "$((SCREEN_W / 2))" "$((SCREEN_H * 35 / 100))" 300 >/dev/null
      else
        adb_shell input swipe "$((SCREEN_W / 2))" "$((SCREEN_H * 35 / 100))" "$((SCREEN_W / 2))" "$((SCREEN_H * 60 / 100))" 300 >/dev/null
      fi
      sleep 1
      ui_dump || return 1
      if python3 "$UI_PY" tap "$UI_XML" "$text" "$mode" >/dev/null 2>&1; then return 0; fi
    done
  done
  return 1
}
ui_tap_scroll() { # text [exact|contains]
  local xy x y
  ui_scroll_find "$1" "${2:-exact}" || return 1
  xy=$(python3 "$UI_PY" tap "$UI_XML" "$1" "${2:-exact}" 2>/dev/null) || return 1
  read -r x y <<< "$xy"
  adb_shell input tap "$x" "$y" >/dev/null
}
ui_xy_text() { # text [exact|contains]
  python3 "$UI_PY" tap "$UI_XML" "$1" "${2:-exact}" 2>/dev/null
}
ui_clear_type() { # value
  local value="$1" dels=()
  adb_shell input keyevent 123 >/dev/null
  for _ in $(seq 1 80); do dels+=(67); done
  adb_shell input keyevent "${dels[@]}" >/dev/null
  adb_shell input text "$value" >/dev/null
  sleep 0.5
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
ui_fill_field() { # label ordinal value
  local label="$1" ordinal="$2" value="$3" xy="" x y tries=0 state focused text
  local max_y=$((SCREEN_H * 68 / 100))
  while [ "$tries" -lt 8 ]; do
    if ui_dump; then
      if xy=$(python3 "$UI_PY" field "$UI_XML" "$label" "$ordinal" 2>/dev/null); then
        read -r x y <<< "$xy"
        # A field clipped at the bottom of the dialog can report bounds whose
        # centre is not tappable; scroll it up until it is well in view.
        if [ "$y" -le "$max_y" ]; then break; fi
        xy=""
      fi
    fi
    # Keyboard is closed here, so the swipe stays inside the dialog's list.
    adb_shell input swipe "$((SCREEN_W / 2))" "$((SCREEN_H * 60 / 100))" "$((SCREEN_W / 2))" "$((SCREEN_H * 45 / 100))" 250 >/dev/null
    sleep 0.8
    tries=$((tries + 1))
  done
  [ -n "$xy" ] || return 1
  read -r x y <<< "$xy"
  adb_shell input tap "$x" "$y" >/dev/null
  sleep 0.5
  focused=0
  for _ in 1 2 3; do
    if ui_dump && state=$(python3 "$UI_PY" fieldstate "$UI_XML" "$label" 2>/dev/null); then
      focused="${state%%$'\t'*}"
      [ "$focused" = 1 ] && break
    fi
    sleep 0.4
  done
  [ "$focused" = 1 ] || return 1
  ui_clear_type "$value"
  hide_ime
  if ui_dump && state=$(python3 "$UI_PY" fieldstate "$UI_XML" "$label" 2>/dev/null); then
    text="${state#*$'\t'}"
    if [ "$label" != "Password" ] && [ "$text" != "$value" ]; then
      return 1
    fi
    if [ "$label" = "Password" ] && [ -z "$text" ]; then
      return 1
    fi
  else
    return 1
  fi
}

# --- app launch, onboarding, file access ------------------------------------
launch_app() {
  timeout 15 "$ADB" -s "$SERIAL" shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 || true
  for _ in $(seq 1 15); do
    [ -n "$(adb_shell pidof "$PKG" | awk '{print $1}')" ] && break
    sleep 1
  done
  sleep 3
}

is_home_markers() {
  local m
  if python3 "$UI_PY" has "$UI_XML" "Starting engine" ||
     python3 "$UI_PY" has "$UI_XML" "Starting Airclone"; then
    return 1
  fi
  # 1.3.1 closes "From Explorer" and "This PC"/the device section at first;
  # the headers and home headings stay visible while rows such as Internal
  # storage can be hidden, so do not depend on a row inside a closed section.
  for m in "This phone" "This tablet" "This PC" "This computer" "This TV" "Folders" "Devices and drives" "Add a remote" "Cloud" "Quick Connect"; do
    if python3 "$UI_PY" has "$UI_XML" "$m"; then return 0; fi
  done
  return 1
}

ensure_home() {
  local deadline=$(( $(date +%s) + 45 )) backs=0
  while [ "$(date +%s)" -lt "$deadline" ]; do
    if ui_dump; then
      if python3 "$UI_PY" has "$UI_XML" "Use this look"; then
        ui_tap_text "Use this look" exact || ui_tap_text "Use this look" contains || true
        sleep 2
        continue
      fi
      if is_home_markers; then return 0; fi
      if [ "$backs" -lt 3 ]; then
        adb_shell input keyevent 4 >/dev/null
        backs=$((backs + 1))
        sleep 1.2
        continue
      fi
    fi
    sleep 2
  done
  return 1
}

is_file_access_granted() {
  local sdk appops perm
  sdk=$(adb_shell getprop ro.build.version.sdk)
  if [ "${sdk:-0}" -ge 30 ]; then
    appops=$(adb_shell appops get "$PKG" MANAGE_EXTERNAL_STORAGE)
    case "$appops" in *allow*) return 0 ;; esac
    return 1
  fi
  perm=$(adb_shell dumpsys package "$PKG")
  case "$perm" in *"android.permission.READ_EXTERNAL_STORAGE: granted=true"*) return 0 ;; esac
  return 1
}

ensure_file_access() {
  local sdk xy x y
  if is_file_access_granted; then
    say "file access: already granted"
    record file_access already-granted
    return 0
  fi
  if ui_tap_text "Allow file access to browse this device's storage" contains; then
    sleep 2
    sdk=$(adb_shell getprop ro.build.version.sdk)
    if [ "${sdk:-0}" -ge 30 ]; then
      if ui_dump && xy=$(python3 "$UI_PY" switch "$UI_XML" 2>/dev/null); then
        read -r x y <<< "$xy"
        adb_shell input tap "$x" "$y" >/dev/null
        sleep 1
      fi
      adb_shell input keyevent 4 >/dev/null
      sleep 2
    else
      ui_tap_text "ALLOW" contains || ui_tap_text "Allow" contains || true
      sleep 1
    fi
  fi
  if is_file_access_granted; then
    say "file access: granted through the app prompt"
    record file_access app-prompt
    return 0
  fi
  say "file access: app prompt did not grant it; granting with adb (appops/pm)"
  sdk=$(adb_shell getprop ro.build.version.sdk)
  if [ "${sdk:-0}" -ge 30 ]; then
    adb_shell appops set "$PKG" MANAGE_EXTERNAL_STORAGE allow >/dev/null
  else
    adb_shell pm grant "$PKG" android.permission.READ_EXTERNAL_STORAGE >/dev/null
    adb_shell pm grant "$PKG" android.permission.WRITE_EXTERNAL_STORAGE >/dev/null
  fi
  sleep 1
  if is_file_access_granted; then
    record file_access adb
    return 0
  fi
  fail "file access: could not grant All Files Access"
  return 1
}

if [ -n "$INSTALL_JOB" ]; then
  # shellcheck source=/dev/null
  source "$INSTALL_JOB"
  emulator_check_job
  record installed_job ok
  FULL_RUN=1
  exit 0
fi

launch_app
if ! ensure_home; then
  python3 "$UI_PY" dump "$UI_XML" > "$OUT/home-fail.txt" 2>/dev/null || true
  screenshot "home-fail"
  fail "app home did not appear after launch (or Flutter semantics are not in uiautomator)"
  exit 1
fi
record launch "ok"

ensure_file_access || exit 1
if ! ensure_home; then fail "home not shown after file access grant"; exit 1; fi

# --- add the three remotes through the dialog -------------------------------
open_add_remote() {
  ui_tap_text "New" exact || ui_tap_text "New" contains || return 1
  sleep 1.5
  ui_wait_text "Add a remote" 10 || return 1
  ui_tap_text "Add a remote…" exact || ui_tap_text "Add a remote" contains || return 1
  sleep 2
  ui_wait_text "Add a cloud" 15
}

pick_provider() { # query tile
  local query="$1" tile="$2" xy x y
  ui_dump || return 1
  xy=$(python3 "$UI_PY" edit0 "$UI_XML" 2>/dev/null) || return 1
  read -r x y <<< "$xy"
  adb_shell input tap "$x" "$y" >/dev/null
  sleep 0.4
  ui_clear_type "$query"
  sleep 1.5
  ui_tap_text "$tile" exact || ui_tap_text "$tile" contains
}

connect_kind() { # kind name port
  local kind="$1" name="$2" port="$3" outcome="" bad
  case "$kind" in
    sftp)
      ui_fill_field "Name" 0 "$name" || return 1
      ui_fill_field "Host" 1 "127.0.0.1" || return 1
      ui_fill_field "Username" 2 "$USERNAME" || return 1
      ui_fill_field "Port" 3 "$port" || return 1
      ui_fill_field "Password" 4 "$PASSWORD" || return 1
      ;;
    webdav)
      ui_fill_field "Name" 0 "$name" || return 1
      ui_fill_field "Server URL" 1 "http://127.0.0.1:${port}/" || return 1
      ui_fill_field "Username" 2 "$USERNAME" || return 1
      ui_fill_field "Password" 3 "$PASSWORD" || return 1
      ;;
    ftp)
      ui_fill_field "Name" 0 "$name" || return 1
      ui_fill_field "Host" 1 "127.0.0.1" || return 1
      ui_fill_field "Username" 2 "$USERNAME" || return 1
      ui_fill_field "Port" 3 "$port" || return 1
      ui_fill_field "Password" 4 "$PASSWORD" || return 1
      ;;
  esac
  ui_tap_text "Connect" exact || ui_tap_text "Connect" contains || return 1
  for _ in $(seq 1 60); do
    if ui_dump; then
      if python3 "$UI_PY" has "$UI_XML" "$name is ready"; then outcome="ok"; break; fi
      for bad in "did not answer" "That didn't work" "already exists" "Enter a name"; do
        if python3 "$UI_PY" has "$UI_XML" "$bad"; then outcome="fail:$bad"; break 2; fi
      done
    fi
    sleep 1
  done
  if [ "$outcome" != ok ]; then
    python3 "$UI_PY" dump "$UI_XML" > "$OUT/connect-${kind}-fail.txt" 2>/dev/null || true
    screenshot "connect-${kind}-fail"
    fail "connect $kind ($name): ${outcome:-timeout}"
    return 1
  fi
  record "connect_${kind}" "ok name=${name}"
  return 0
}

open_add_remote || { fail "could not open Add a remote dialog"; exit 1; }
for spec in "sftp|sftp|SFTP|Connect over SSH|$REMOTE_SFTP|$SFTP_PORT" \
            "webdav|webdav|WebDAV|Connect WebDAV|$REMOTE_WEBDAV|$WEBDAV_PORT" \
            "ftp|ftp|ftp|Connect FTP|$REMOTE_FTP|$FTP_PORT"; do
  IFS='|' read -r kind query tile title name port <<< "$spec"
  pick_provider "$query" "$tile" || { fail "provider $kind not found in Add a cloud"; exit 1; }
  ui_wait_text "$title" 15 || { fail "setup screen '$title' did not appear"; exit 1; }
  if ! connect_kind "$kind" "$name" "$port"; then
    python3 "$UI_PY" dump "$UI_XML" > "$OUT/connect-${kind}-fail.txt" 2>/dev/null || true
    screenshot "connect-${kind}-fail"
    fail "connect $kind failed"
    exit 1
  fi
  if [ "$kind" = ftp ]; then
    ui_tap_text "Done" exact || ui_tap_text "Done" contains || { fail "Done button not found"; exit 1; }
    sleep 2
  else
    ui_tap_text "Add another" exact || ui_tap_text "Add another" contains ||
      { fail "Add another button not found"; exit 1; }
    sleep 1.5
    ui_wait_text "Add a cloud" 10 || { fail "did not return to Add a cloud after Add another"; exit 1; }
  fi
done
record add_remotes "ok"

# --- navigation helpers -----------------------------------------------------
go_home_screen() {
  if ui_dump && is_home_markers; then return 0; fi
  adb_shell input keyevent 4 >/dev/null
  sleep 1.5
  if ui_dump && is_home_markers; then return 0; fi
  adb_shell input keyevent 4 >/dev/null
  sleep 1.5
  ui_dump && is_home_markers
}

long_press_file() { # filename
  local name="$1" xy x y
  ui_scroll_find "$name" contains || return 1
  xy=$(ui_xy_text "$name" contains) || return 1
  read -r x y <<< "$xy"
  adb_shell input swipe "$x" "$y" "$x" "$y" 900 >/dev/null
  sleep 1.5
  ui_wait_text "Copy" 10
}

# --- browse each remote -----------------------------------------------------
for kind in sftp webdav ftp; do
  case "$kind" in
    sftp) remote="$REMOTE_SFTP" ;;
    webdav) remote="$REMOTE_WEBDAV" ;;
    ftp) remote="$REMOTE_FTP" ;;
  esac
  seed="seed-${kind}-${SUFFIX}.txt"
  go_home_screen || { fail "$kind: not at home before browse"; exit 1; }
  ui_tap_scroll "$remote" contains || { fail "$kind: remote tile $remote not found"; exit 1; }
  sleep 2
  if ! ui_wait_text "$seed" 20; then
    python3 "$UI_PY" dump "$UI_XML" > "$OUT/browse-${kind}-fail.txt" 2>/dev/null || true
    screenshot "browse-${kind}-fail"
    fail "$kind: seeded file $seed not listed when browsing $remote"
    exit 1
  fi
  screenshot "browse-$kind"
  record "browse_$kind" "ok seed=$seed"
  go_home_screen || { fail "$kind: could not return home after browse"; exit 1; }
done

# --- upload and download each kind through the app --------------------------
for kind in sftp webdav ftp; do
  case "$kind" in
    sftp) remote="$REMOTE_SFTP" ;;
    webdav) remote="$REMOTE_WEBDAV" ;;
    ftp) remote="$REMOTE_FTP" ;;
  esac
  up="upload-${kind}-${SUFFIX}.bin"
  target="$OUT/servers/$kind/$up"
  dl_local="$OUT/download-${kind}.bin"

  # Upload: Download folder -> long-press source -> Copy -> destination sheet -> remote
  go_home_screen || { fail "$kind: not at home before upload"; exit 1; }
  ui_tap_scroll "Download" exact || { fail "$kind: Download folder tile not found"; exit 1; }
  sleep 2
  if ! long_press_file "$up"; then
    python3 "$UI_PY" dump "$UI_XML" > "$OUT/upload-${kind}-select-fail.txt" 2>/dev/null || true
    screenshot "upload-${kind}-select-fail"
    fail "$kind: could not select $up in Download (or Copy bar not shown)"
    exit 1
  fi
  ui_tap_text "Copy" exact || ui_tap_text "Copy" contains || { fail "$kind: Copy button not found"; exit 1; }
  sleep 1
  if ! ui_wait_text "Choose a folder" 10; then
    screenshot "upload-${kind}-dest-fail"
    fail "$kind: Copy destination sheet did not appear"
    exit 1
  fi
  ui_tap_scroll "$remote" contains || { fail "$kind: destination $remote not offered"; exit 1; }
  for _ in $(seq 1 60); do
    [ -f "$target" ] && break
    sleep 1
  done
  if [ ! -f "$target" ]; then
    screenshot "upload-${kind}-fail"
    fail "$kind: uploaded file did not arrive at $target"
    exit 1
  fi
  got="$(sha256sum "$target" | awk '{print $1}')"
  if [ "$got" != "$SRC_SHA" ]; then
    fail "$kind: uploaded SHA-256 differs ($got != $SRC_SHA)"
    exit 1
  fi
  record "upload_$kind" "ok sha256=$got"

  # Download: reopen remote -> long-press uploaded file -> Copy -> destination sheet -> Documents
  go_home_screen || { fail "$kind: not at home before download"; exit 1; }
  ui_tap_scroll "$remote" contains || { fail "$kind: remote tile $remote not found for download"; exit 1; }
  sleep 2
  if ! long_press_file "$up"; then
    go_home_screen || true
    ui_tap_scroll "$remote" contains || { fail "$kind: could not reopen remote for download"; exit 1; }
    sleep 2
    if ! long_press_file "$up"; then
      python3 "$UI_PY" dump "$UI_XML" > "$OUT/download-${kind}-select-fail.txt" 2>/dev/null || true
      screenshot "download-${kind}-select-fail"
      fail "$kind: uploaded file not selectable in remote for download"
      exit 1
    fi
  fi
  ui_tap_text "Copy" exact || ui_tap_text "Copy" contains || { fail "$kind: Copy button not found for download"; exit 1; }
  sleep 1
  if ! ui_wait_text "Choose a folder" 10; then
    screenshot "download-${kind}-dest-fail"
    fail "$kind: Copy destination sheet did not appear for download"
    exit 1
  fi
  ui_tap_scroll "Documents" contains || { fail "$kind: destination Documents not offered"; exit 1; }
  for _ in $(seq 1 60); do
    if [ -n "$(adb_shell "test -f /sdcard/Documents/$up && echo yes")" ]; then break; fi
    sleep 1
  done
  if [ -z "$(adb_shell "test -f /sdcard/Documents/$up && echo yes")" ]; then
    screenshot "download-${kind}-fail"
    fail "$kind: downloaded file did not appear in /sdcard/Documents/$up"
    exit 1
  fi
  timeout 60 "$ADB" -s "$SERIAL" pull "/sdcard/Documents/$up" "$dl_local" >/dev/null 2>&1 ||
    { fail "$kind: adb pull of downloaded file failed"; exit 1; }
  got="$(sha256sum "$dl_local" | awk '{print $1}')"
  if [ "$got" != "$SRC_SHA" ]; then
    fail "$kind: downloaded SHA-256 differs ($got != $SRC_SHA)"
    exit 1
  fi
  record "download_$kind" "ok sha256=$got"
  go_home_screen || true
done

# --- restart the app and check saved connections ----------------------------
adb_shell am force-stop "$PKG" >/dev/null
sleep 2
launch_app
if ! ensure_home; then
  python3 "$UI_PY" dump "$UI_XML" > "$OUT/restart-home-fail.txt" 2>/dev/null || true
  screenshot "restart-home-fail"
  fail "restart: home did not appear"
  exit 1
fi
for kind in sftp webdav ftp; do
  case "$kind" in
    sftp) remote="$REMOTE_SFTP" ;;
    webdav) remote="$REMOTE_WEBDAV" ;;
    ftp) remote="$REMOTE_FTP" ;;
  esac
  if ui_scroll_find "$remote" contains; then
    record "restart_saved_$kind" "ok name=$remote"
  else
    python3 "$UI_PY" dump "$UI_XML" > "$OUT/restart-${kind}-fail.txt" 2>/dev/null || true
    screenshot "restart-${kind}-fail"
    fail "restart: saved remote $remote is not listed"
    exit 1
  fi
done
ui_tap_scroll "$REMOTE_SFTP" contains || { fail "restart: could not open $REMOTE_SFTP"; exit 1; }
sleep 2
if ! ui_wait_text "seed-sftp-${SUFFIX}.txt" 20; then
  screenshot "restart-sftp-browse-fail"
  fail "restart: $REMOTE_SFTP did not list its seeded file after reopening"
  exit 1
fi
screenshot "after-restart-sftp"
record restart_browse "ok remote=$REMOTE_SFTP"

for step in $EXPECTED_STEPS; do
  if ! awk -F'\t' -v s="$step" '$1==s{f=1} END{exit !f}' "$OUT/steps.tsv"; then
    fail "incomplete run: step $step did not run"
    exit 1
  fi
done
FULL_RUN=1
say "all checks passed"
exit 0
