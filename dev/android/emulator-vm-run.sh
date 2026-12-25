#!/usr/bin/env bash
# Run one Android emulator job on the VM from the workstation, copy the scripts
# over, start the job detached, bring the results back, and shut the VM down
# cleanly at the end - also when the job fails.
#
#   ANDROID_VM_HOST=<address> ANDROID_VM_USER=<user> dev/android/emulator-vm-run.sh <job> [args...]
#
# Jobs:
#   setup                         run emulator-vm-setup.sh
#   soak <avd> [gpu] <minutes>    run emulator-soak.sh (default gpu host)
#   check [avd] [gpu]             run emulator-check.sh
#   tv-probe [avd] [gpu]          run tv-dpad-probe.sh --emulator (default airclone_tv host)
#
# Environment:
#   ANDROID_VM_HOST             required; the VM address or name (no default)
#   ANDROID_VM_USER             required; the ssh user on the VM (no default)
#   ANDROID_VM_OUT              local results directory (default ./airclone-emu-results/<stamp>-<job>)
#   ANDROID_VM_SSH_PORT         optional ssh port (default 22)
#   ANDROID_VM_REMOTE_DIR       optional directory under the remote home (default airclone-emu)
#   ANDROID_VM_POLL             optional poll interval in seconds (default 10)
#
# The VM is assumed to be running; this script does not start it. It always
# runs `sudo systemctl poweroff` over ssh at the end (including on failure) and
# waits until ssh no longer answers.
set -euo pipefail

usage() {
  echo "usage: $0 <setup|soak <avd> [gpu] <minutes>|check [avd] [gpu]|tv-probe [avd] [gpu]>" >&2
  exit 2
}
[ "$#" -ge 1 ] || usage
JOB="$1"
shift

case "$JOB" in
  setup)    [ "$#" -eq 0 ] || usage ;;
  soak)     [ "$#" -eq 2 ] || [ "$#" -eq 3 ] || usage ;;
  check)    [ "$#" -le 2 ] || usage ;;
  tv-probe) [ "$#" -le 2 ] || usage ;;
  *)        usage ;;
esac

: "${ANDROID_VM_HOST:?set ANDROID_VM_HOST to the VM address or name}"
: "${ANDROID_VM_USER:?set ANDROID_VM_USER to the ssh user on the VM}"
VM_HOST="$ANDROID_VM_HOST"
VM_USER="$ANDROID_VM_USER"
SSH_PORT="${ANDROID_VM_SSH_PORT:-22}"
REMOTE_DIR="${ANDROID_VM_REMOTE_DIR:-airclone-emu}"
POLL="${ANDROID_VM_POLL:-10}"
case "$REMOTE_DIR" in
  /*|'') echo "error: ANDROID_VM_REMOTE_DIR must be a relative directory" >&2; exit 2 ;;
esac

SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
for f in emulator-vm-setup.sh emulator-soak.sh emulator-check.sh tv-dpad-probe.sh; do
  [ -r "$SRC_DIR/$f" ] || { echo "error: missing script $SRC_DIR/$f" >&2; exit 2; }
done

STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
RUN_ID="${STAMP}-$$"
OUT_NAME="${JOB}-${STAMP}"
OUT_LOCAL="${ANDROID_VM_OUT:-$PWD/airclone-emu-results/$OUT_NAME}"
mkdir -p "$OUT_LOCAL"

SSH=(ssh -o BatchMode=yes -o ConnectTimeout=10 -p "$SSH_PORT" "$VM_USER@$VM_HOST")
SCP=(scp -q -o BatchMode=yes -o ConnectTimeout=10 -P "$SSH_PORT")

VM_UP=0
# shellcheck disable=SC2317  # called from the EXIT trap
cleanup() {
  local rc=$?
  trap - EXIT
  if [ "$VM_UP" = 1 ]; then
    echo "[run] shutting the VM down"
    "${SSH[@]}" 'sudo systemctl poweroff' >/dev/null 2>&1 || true
    local off=0
    for _ in $(seq 1 30); do
      if ! timeout 5 "${SSH[@]}" true >/dev/null 2>&1; then
        off=1
        break
      fi
      sleep 2
    done
    if [ "$off" = 1 ]; then
      echo "[run] VM is off (ssh no longer answers)"
    else
      echo "[run] warning: VM still answers after 60s" >&2
      rc=1
    fi
  fi
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if ! "${SSH[@]}" true >/dev/null 2>&1; then
  echo "error: cannot ssh to $VM_USER@$VM_HOST:$SSH_PORT" >&2
  exit 1
fi
VM_UP=1

"${SSH[@]}" "mkdir -p \"\$HOME/$REMOTE_DIR/logs\" \"\$HOME/$REMOTE_DIR/status\" \"\$HOME/$REMOTE_DIR/results/$OUT_NAME\""
for f in emulator-vm-setup.sh emulator-soak.sh emulator-check.sh tv-dpad-probe.sh; do
  "${SCP[@]}" "$SRC_DIR/$f" "$VM_USER@$VM_HOST:$REMOTE_DIR/$f"
done

RUNNER_LOCAL="$OUT_LOCAL/run-job.sh"
{
  printf '%s\n' '#!/usr/bin/env bash'
  printf '%s\n' 'set -u'
  # shellcheck disable=SC2016
  printf 'RESULTS="$HOME/%s/results/%s"\n' "$REMOTE_DIR" "$OUT_NAME"
  # shellcheck disable=SC2016
  printf '%s\n' 'mkdir -p "$RESULTS"'
  case "$JOB" in
    setup)
      # shellcheck disable=SC2016
      printf 'bash "$HOME/%s/emulator-vm-setup.sh" > "$RESULTS/setup.log" 2>&1\n' "$REMOTE_DIR"
      ;;
    soak)
      # shellcheck disable=SC2016
      if [ "$#" -eq 2 ]; then
        printf 'SOAK_OUT="$RESULTS" bash "$HOME/%s/emulator-soak.sh" %q %q %q\n' \
          "$REMOTE_DIR" "$1" "host" "$2"
      else
        printf 'SOAK_OUT="$RESULTS" bash "$HOME/%s/emulator-soak.sh" %q %q %q\n' \
          "$REMOTE_DIR" "$1" "$2" "$3"
      fi
      ;;
    check)
      # shellcheck disable=SC2016
      printf 'CHECK_OUT="$RESULTS" bash "$HOME/%s/emulator-check.sh"' "$REMOTE_DIR"
      for arg in "$@"; do printf ' %q' "$arg"; done
      printf '\n'
      ;;
    tv-probe)
      # shellcheck disable=SC2016
      printf 'bash "$HOME/%s/tv-dpad-probe.sh" --emulator %q %q "$RESULTS"\n' \
        "$REMOTE_DIR" "${1:-airclone_tv}" "${2:-host}"
      ;;
  esac
} > "$RUNNER_LOCAL"
chmod +x "$RUNNER_LOCAL"
"${SCP[@]}" "$RUNNER_LOCAL" "$VM_USER@$VM_HOST:$REMOTE_DIR/run-job-$RUN_ID.sh"

LOG_REL="logs/$RUN_ID.log"
EXIT_REL="status/$RUN_ID.exit"
"${SSH[@]}" "rm -f \"\$HOME/$REMOTE_DIR/$EXIT_REL\"; setsid nohup bash -c 'bash \"\$HOME/$REMOTE_DIR/run-job-$RUN_ID.sh\" > \"\$HOME/$REMOTE_DIR/$LOG_REL\" 2>&1; echo \$? > \"\$HOME/$REMOTE_DIR/$EXIT_REL\"' </dev/null >/dev/null 2>&1 & echo started"
echo "[run] job $JOB started on $VM_USER@$VM_HOST as $RUN_ID"

JOB_RC=""
FAILS=0
while :; do
  if out=$("${SSH[@]}" "if [ -f \"\$HOME/$REMOTE_DIR/$EXIT_REL\" ]; then cat \"\$HOME/$REMOTE_DIR/$EXIT_REL\"; fi" 2>/dev/null); then
    FAILS=0
    if [ -n "$out" ]; then
      JOB_RC="$out"
      break
    fi
  else
    FAILS=$((FAILS + 1))
    if [ "$FAILS" -ge 12 ]; then
      echo "error: lost ssh to the VM while waiting for the job" >&2
      JOB_RC=1
      break
    fi
  fi
  sleep "$POLL"
done
echo "[run] job $JOB finished with exit $JOB_RC"

if "${SSH[@]}" "test -d \"\$HOME/$REMOTE_DIR/results/$OUT_NAME\"" >/dev/null 2>&1; then
  if "${SSH[@]}" "tar -C \"\$HOME/$REMOTE_DIR/results/$OUT_NAME\" -cf - ." | tar -C "$OUT_LOCAL" -xf -; then
    :
  else
    echo "[run] warning: copying the results back failed" >&2
  fi
fi
if log_text=$("${SSH[@]}" "cat \"\$HOME/$REMOTE_DIR/$LOG_REL\" 2>/dev/null" 2>/dev/null); then
  printf '%s\n' "$log_text" > "$OUT_LOCAL/console.log"
fi
printf '%s\n' "$JOB_RC" > "$OUT_LOCAL/exit.txt"

if [ -f "$OUT_LOCAL/summary.txt" ]; then
  cat "$OUT_LOCAL/summary.txt"
fi
echo "[run] results in $OUT_LOCAL"
exit "$JOB_RC"
