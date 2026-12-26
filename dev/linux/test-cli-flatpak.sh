#!/usr/bin/env bash
# Tests the installed direct Flatpak's console program end to end, under
# Xvfb and a session D-Bus (so flatpak-spawn can start the hidden app's own
# sandbox). Run after `flatpak install --user ...`:
#
#   xvfb-run -a dbus-run-session -- bash dev/linux/test-cli-flatpak.sh
#
# The app and the client use $XDG_RUNTIME_DIR/app/$FLATPAK_ID/airclone, shared
# between two flatpak run sandboxes of the same app.
#
# It refuses to run when an Airclone instance is already running or when the
# assistant.json or rclone.conf it needs is already there; it never writes over
# them, and removes only the files and processes it started.
set -euo pipefail
# release.yml keeps its pin in this name. rclone reads it as its own --version flag and does not start.
unset RCLONE_VERSION

APP="com.gigaionllc.airclone"
command -v flatpak >/dev/null || { echo "flatpak is not installed" >&2; exit 1; }
[ -n "${DISPLAY:-}" ] || { echo "test-cli-flatpak.sh needs DISPLAY (xvfb-run)" >&2; exit 1; }
[ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] || {
  echo "test-cli-flatpak.sh needs a session bus (dbus-run-session)" >&2; exit 1
}

support="$HOME/.var/app/$APP/data/com.gigaionllc.airclone"
config_dir="$HOME/.var/app/$APP/config/rclone"
assistant="$support/assistant.json"
conf="$config_dir/rclone.conf"

if [ -e "$assistant" ] || [ -e "$conf" ]; then
  echo "test-cli-flatpak.sh: refusing to overwrite existing $assistant or $conf" >&2
  exit 1
fi
# One that has just ended is still in the list for a moment.
for _ in $(seq 20); do
  flatpak ps --columns=application 2>/dev/null | grep -Fxq "$APP" || break
  sleep 1
done
if flatpak ps --columns=application 2>/dev/null | grep -Fxq "$APP"; then
  flatpak ps >&2 || true
  echo "test-cli-flatpak.sh: $APP is already running; refusing to touch it" >&2
  exit 1
fi

work="$(mktemp -d "${TMPDIR:-/tmp}/airclone-cli-flatpak.XXXXXX")"
support_existed=1
[ -d "$support" ] || support_existed=0
config_existed=1
[ -d "$config_dir" ] || config_existed=0

# End only the processes this test started: the app sandbox command line has
# the packaged path under /app, and its descendants (rclone) are found by their
# parent. No name-wide kill, no flatpak kill of someone else's instance.
stop_test_processes() {
  local d pid selected="" ppid changed=1 cmdline
  for d in /proc/[0-9]*; do
    pid="${d#/proc/}"
    [ "$pid" = "$$" ] && continue
    cmdline="$(tr '\0' ' ' < "$d/cmdline" 2>/dev/null || true)"
    case "$cmdline" in
      *"/app/airclone/airclone --assistant-host"*|\
      *"/app/bin/airclone --assistant-host"*|\
      *"/app/airclone/airclone-cli"*)
        selected="$selected $pid" ;;
    esac
  done
  while [ "$changed" = 1 ]; do
    changed=0
    while read -r pid ppid; do
      case "$pid" in ''|*[!0-9]*) continue ;; esac
      case "$selected " in *" $ppid "*) ;; *) continue ;; esac
      case "$selected " in *" $pid "*) continue ;; esac
      selected="$selected $pid"
      changed=1
    done < <(ps -eo pid=,ppid= 2>/dev/null || true)
  done
  [ -n "$selected" ] || return 0
  for pid in $selected; do kill "$pid" 2>/dev/null || true; done
  sleep 0.3
  for pid in $selected; do kill -9 "$pid" 2>/dev/null || true; done
}

cleanup() {
  stop_test_processes
  if [ -d "$support" ] && [ -f "$work/support.before" ]; then
    while IFS= read -r name; do
      [ -n "$name" ] || continue
      if ! grep -Fxq -- "$name" "$work/support.before"; then
        rm -rf -- "$support/$name"
      fi
    done < <(find "$support" -mindepth 1 -maxdepth 1 -printf '%f\n' 2>/dev/null || true)
  fi
  if [ -d "$config_dir" ] && [ -f "$work/config.before" ]; then
    while IFS= read -r name; do
      [ -n "$name" ] || continue
      if ! grep -Fxq -- "$name" "$work/config.before"; then
        rm -rf -- "$config_dir/$name"
      fi
    done < <(find "$config_dir" -mindepth 1 -maxdepth 1 -printf '%f\n' 2>/dev/null || true)
  fi
  [ "$support_existed" = 1 ] || rmdir "$support" 2>/dev/null || true
  [ "$config_existed" = 1 ] || rmdir "$config_dir" 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT

mkdir -p "$support" "$config_dir"
find "$support" -mindepth 1 -maxdepth 1 -printf '%f\n' 2>/dev/null |
  sort > "$work/support.before" || true
find "$config_dir" -mindepth 1 -maxdepth 1 -printf '%f\n' 2>/dev/null |
  sort > "$work/config.before" || true

# The checks above said these are absent; noclobber keeps a race from writing
# over someone else's file.
(set -o noclobber; printf '%s\n' \
  '{"schema":1,"enabled":true,"cliEnabled":true,"set":"lookOnly","places":[]}' \
  > "$assistant") || {
  echo "test-cli-flatpak.sh: $assistant appeared; refusing to overwrite it" >&2
  exit 1
}
(set -o noclobber; printf '%s\n' '[TestPlace]' 'type = local' > "$conf") || {
  echo "test-cli-flatpak.sh: $conf appeared; refusing to overwrite it" >&2
  exit 1
}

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
