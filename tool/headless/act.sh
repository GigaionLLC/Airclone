#!/usr/bin/env bash
# Sends one command to a running app: act.sh RUN COMMAND [ARGUMENTS]
#
#   act.sh RUN help     the commands
#   act.sh RUN stop     end the run
#   act.sh list         what is running
#
# Every command is also added to recorded.sh in the run's folder, which
# run.sh --script can replay.
source "$(dirname "$0")/common.sh"

if [ "${1:-list}" = list ]; then
  docker ps --filter "name=^$PREFIX-run-" --format '{{.Names}}' | sed "s/^$PREFIX-run-//"
  exit 0
fi
name="$1"; shift
usable_name "$name"
box="$PREFIX-run-$name"
case "${1:-help}" in
  stop) docker rm -f "$box" >/dev/null; exit 0 ;;
  help) sed -n "s/^#: //p" "$LAB/inside/act.sh"; exit 0 ;;
esac
docker exec "$box" bash /opt/lab/act.sh "$@"
