#!/usr/bin/env bash
# The older engine of the Mac App Store build: one universal dylib for the
# `older` version of dev/rclone-versions.json, librclone-X.Y.Z.dylib, beside the
# current librclone.dylib. The app opens one of them at start.
#
# Usage: dev/desktop/build-librclone-older.sh [-o OUT_DIR]
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT_DIR="${REPO_ROOT}/app/macos/librclone"
while getopts "o:" opt; do
  case "$opt" in
    o) OUT_DIR="$OPTARG" ;;
    *) echo "usage: $0 [-o OUT_DIR]" >&2; exit 2 ;;
  esac
done
mkdir -p "${OUT_DIR}/dSYMs"
# Remove exactly the two dylibs (and dSYMs) of the versions dropped after
# 1.5.0, never a pattern over a folder.
for old in 1.74.4 1.73.5; do
  rm -f "${OUT_DIR}/librclone-${old}.dylib"
  rm -rf "${OUT_DIR}/dSYMs/librclone-${old}.dylib.dSYM"
done

versions="$(python3 -c 'import json,sys
print(json.load(open(sys.argv[1]))["older"]["version"])' \
  "${REPO_ROOT}/dev/rclone-versions.json")"
for v in $versions; do
  one="$(mktemp -d)"
  bash "${REPO_ROOT}/dev/desktop/build-librclone.sh" -v "$v" -o "$one"
  mv "${one}/librclone.dylib" "${OUT_DIR}/librclone-${v#v}.dylib"
  dsymutil "${OUT_DIR}/librclone-${v#v}.dylib" \
    -o "${OUT_DIR}/dSYMs/librclone-${v#v}.dylib.dSYM"
done
ls -l "$OUT_DIR"
