#!/usr/bin/env bash
# Serves the two demo clouds until Ctrl+C or kill: bash serve.sh [RCLONE] [KIT_FOLDER]
#   Home server    sftp    127.0.0.1:8022  user and password "sample"
#   Photo archive  webdav  127.0.0.1:8023
# BWLIMIT=300k bash serve.sh   slow, so a copy is still running in its picture.
# LISTEN=0.0.0.0 for a real device; an emulator or simulator needs 127.0.0.1 only.
set -euo pipefail
rclone="${1:-rclone}"
kit="${2:-$(cd "$(dirname "$0")" && pwd)}"
if command -v cygpath >/dev/null; then kit="$(cygpath -m "$kit")"; fi
listen="${LISTEN:-127.0.0.1}"
# A folder of its own for the config, the cache and the host keys: nothing of
# whoever runs this is read or changed.
own="$(mktemp -d)"
: > "$own/rclone.conf"
opts=(--config "$own/rclone.conf" --cache-dir "$own" --bwlimit "${BWLIMIT:-off}" --dir-cache-time 1s)
"$rclone" serve sftp "$kit/cloud-a" --addr "$listen:8022" --user sample --pass sample --authorized-keys "" "${opts[@]}" & a=$!
"$rclone" serve webdav "$kit/cloud-b" --addr "$listen:8023" "${opts[@]}" & b=$!
trap 'kill $a $b 2>/dev/null; rm -rf "$own"' EXIT
trap 'exit 0' INT TERM
wait
