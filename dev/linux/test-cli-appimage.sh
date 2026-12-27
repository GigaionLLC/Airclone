#!/usr/bin/env bash
# Ends the console program of a real Airclone AppImage through the app it
# starts, under Xvfb:
#   * `X.AppImage airclone-cli places` starts the hidden app from cold and
#     answers with a seeded place;
#   * 20 seconds after that client ended, a second call still answers;
#   * `X.AppImage places` reaches the same program through the app runner's
#     command handover;
#   * `X.AppImage --mcp` hands over from the first argument and starts a fresh
#     hidden app (stdin closes, the MCP server exits 0).
#
# Usage: dev/linux/test-cli-appimage.sh PATH_TO_APPIMAGE
set -euo pipefail
# release.yml keeps its pin in this name. rclone reads it as its own --version flag and does not start.
unset RCLONE_VERSION

IMAGE="${1:?usage: dev/linux/test-cli-appimage.sh PATH_TO_APPIMAGE}"
[ -x "$IMAGE" ] || { echo "not executable: $IMAGE" >&2; exit 1; }
IMAGE="$(cd "$(dirname "$IMAGE")" && pwd)/$(basename "$IMAGE")"

# Works in containers and CI without FUSE; the runtime still sets APPIMAGE and
# APPDIR for the programs inside, which is what HostLauncher uses.
export APPIMAGE_EXTRACT_AND_RUN=1

if [ -z "${DISPLAY:-}" ] && command -v xvfb-run >/dev/null; then
  exec xvfb-run -a "$0" "$IMAGE"
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/airclone-cli-appimage.XXXXXX")"
export HOME="$WORK/home"
export XDG_RUNTIME_DIR="$WORK/run"
export XDG_DATA_HOME="$WORK/data"
export XDG_CONFIG_HOME="$WORK/config"
export XDG_CACHE_HOME="$WORK/cache"
mkdir -p "$HOME" "$XDG_RUNTIME_DIR" "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" \
  "$XDG_CACHE_HOME"
chmod 700 "$XDG_RUNTIME_DIR"
support="$XDG_DATA_HOME/com.gigaionllc.airclone"
mkdir -p "$support"
cat > "$support/assistant.json" <<'JSON'
{"schema":1,"enabled":true,"cliEnabled":true,"set":"lookOnly","places":[]}
JSON
export RCLONE_CONFIG="$WORK/rclone.conf"
cat > "$RCLONE_CONFIG" <<'CONF'
[TestPlace]
type = local
CONF

# End only the processes this test started: the hidden app/clients carry this
# test's RCLONE_CONFIG (and APPIMAGE for the AppImage mount), and rclone is
# either one of them or their child. No name-wide kill.
stop_test_processes() {
  local d pid comm selected="" ppid changed=1 envtext
  for d in /proc/[0-9]*; do
    pid="${d#/proc/}"
    [ "$pid" = "$$" ] && continue
    comm="$(cat "$d/comm" 2>/dev/null || true)"
    case "$comm" in
      airclone|airclone-cli|rclone) ;;
      *) continue ;;
    esac
    envtext="$(tr '\0' '\n' < "$d/environ" 2>/dev/null || true)"
    case "$envtext" in
      *"RCLONE_CONFIG=$RCLONE_CONFIG"*|*"APPIMAGE=$IMAGE"*)
        selected="$selected $pid" ;;
    esac
  done
  while [ "$changed" = 1 ]; do
    changed=0
    while read -r pid ppid; do
      case "$pid" in ''|*[!0-9]*) continue ;; esac
      case "$selected " in
        *" $ppid "*) ;;
        *) continue ;;
      esac
      case "$selected " in
        *" $pid "*) continue ;;
      esac
      comm="$(cat "/proc/$pid/comm" 2>/dev/null || true)"
      case "$comm" in
        airclone|airclone-cli|rclone)
          selected="$selected $pid"
          changed=1 ;;
      esac
    done < <(ps -eo pid=,ppid= 2>/dev/null || true)
  done
  [ -n "$selected" ] || return 0
  for pid in $selected; do kill "$pid" 2>/dev/null || true; done
  sleep 0.2
  for pid in $selected; do kill -9 "$pid" 2>/dev/null || true; done
}

cleanup() {
  stop_test_processes
  rm -rf "$WORK"
}
trap cleanup EXIT

echo "1. AppImage airclone-cli places starts the hidden app from cold and answers"
out="$(timeout 90 "$IMAGE" airclone-cli places)"
echo "$out"
case "$out" in
  *TestPlace*) ;;
  *) echo "::error::first airclone-cli places did not answer with TestPlace" >&2; exit 1 ;;
esac

echo "2. 20 seconds after that client ended, a second place call still answers"
sleep 20
out="$(timeout 90 "$IMAGE" airclone-cli places)"
echo "$out"
case "$out" in
  *TestPlace*) ;;
  *) echo "::error::second airclone-cli places did not answer with TestPlace" >&2; exit 1 ;;
esac

echo "3. AppImage places reaches airclone-cli through the app runner handover"
out="$(timeout 90 "$IMAGE" places)"
echo "$out"
case "$out" in
  *TestPlace*) ;;
  *) echo "::error::Airclone places handover did not answer with TestPlace" >&2; exit 1 ;;
esac

echo "4. AppImage --mcp hands over from its first argument and starts a hidden app"
stop_test_processes
mkdir -p "$WORK/run-mcp"
chmod 700 "$WORK/run-mcp"
if ! XDG_RUNTIME_DIR="$WORK/run-mcp" timeout 60 "$IMAGE" --mcp \
  </dev/null >"$WORK/mcp.out" 2>"$WORK/mcp.err"; then
  echo "::error::X.AppImage --mcp did not exit 0" >&2
  sed -n '1,40p' "$WORK/mcp.err" >&2
  exit 1
fi
if grep -q 'Airclone command line' "$WORK/mcp.out"; then
  echo "::error::--mcp printed the console help instead of staying on stdio" >&2
  exit 1
fi

echo "AppImage console program starts the hidden app and answers"
