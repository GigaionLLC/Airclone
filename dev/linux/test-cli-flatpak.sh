#!/usr/bin/env bash
# Tests the installed direct Flatpak's console program end to end, under
# Xvfb and a session D-Bus (so flatpak-spawn can start the hidden app's own
# sandbox). Run after `flatpak install --user ...`:
#
#   xvfb-run -a dbus-run-session -- bash dev/linux/test-cli-flatpak.sh
#
# The app and the client use $XDG_RUNTIME_DIR/app/$FLATPAK_ID/airclone, shared
# between two flatpak run sandboxes of the same app.
set -euo pipefail

APP="com.gigaionllc.airclone"
command -v flatpak >/dev/null || { echo "flatpak is not installed" >&2; exit 1; }
[ -n "${DISPLAY:-}" ] || { echo "test-cli-flatpak.sh needs DISPLAY (xvfb-run)" >&2; exit 1; }
[ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] || {
  echo "test-cli-flatpak.sh needs a session bus (dbus-run-session)" >&2; exit 1
}

support="$HOME/.var/app/$APP/data/com.gigaionllc.airclone"
config_dir="$HOME/.var/app/$APP/config/rclone"
mkdir -p "$support" "$config_dir"
cat > "$support/assistant.json" <<'JSON'
{"schema":1,"enabled":true,"cliEnabled":true,"set":"lookOnly","places":[]}
JSON
cat > "$config_dir/rclone.conf" <<'CONF'
[TestPlace]
type = local
CONF

cleanup() {
  flatpak kill "$APP" >/dev/null 2>&1 || true
  pkill -x airclone 2>/dev/null || true
  pkill -x rclone 2>/dev/null || true
}
trap cleanup EXIT

echo "1. flatpak run --command=airclone-cli ... places starts the hidden app in its own sandbox"
out="$(timeout 90 flatpak run --command=airclone-cli "$APP" places)"
echo "$out"
case "$out" in
  *TestPlace*) ;;
  *) echo "::error::first Flatpak places did not answer with TestPlace" >&2; exit 1 ;;
esac

echo "2. 20 seconds after that client ended, a second place call still answers"
sleep 20
out="$(timeout 90 flatpak run --command=airclone-cli "$APP" places)"
echo "$out"
case "$out" in
  *TestPlace*) ;;
  *) echo "::error::second Flatpak places did not answer with TestPlace" >&2; exit 1 ;;
esac

echo "3. flatpak run ... places handover through the app runner"
out="$(timeout 90 flatpak run "$APP" places)"
echo "$out"
case "$out" in
  *TestPlace*) ;;
  *) echo "::error::Flatpak airclone places handover did not answer" >&2; exit 1 ;;
esac

echo "the Flatpak console program answers across sandboxes"
