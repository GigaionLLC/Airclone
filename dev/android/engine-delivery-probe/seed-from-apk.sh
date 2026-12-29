#!/usr/bin/env bash
set -euo pipefail
[ "$#" -eq 1 ] && [ -f "$1" ] || { echo 'usage: seed-from-apk.sh AIRCLONE_X86_64_APK' >&2; exit 2; }
root="$(cd "$(dirname "$0")" && pwd)"
for module in engine1735 helper; do
  dest="$root/$module/src/main/jniLibs/x86_64/librclone_v1735.so"
  mkdir -p "$(dirname "$dest")"
  unzip -p "$1" lib/x86_64/librclone.so > "$dest"
  [ -s "$dest" ] || { echo "empty engine from $1" >&2; exit 1; }
  chmod 755 "$dest"
  sha256sum "$dest"
done
