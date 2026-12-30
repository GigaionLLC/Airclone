#!/usr/bin/env bash
# What a Mac App Store build must hold: librclone.dylib (current) and
# librclone-X.Y.Z.dylib for every older pinned version, each universal
# (arm64 + x86_64), each exporting exactly the four engine symbols, and no
# engine linked into the app executable.
#
# Usage: dev/macos/check-engines.sh path/to/Airclone.app
set -uo pipefail
APP="${1:?usage: $0 /path/to/Airclone.app}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BAD=0
fail() { echo "::error::$1"; BAD=1; }

WANT="librclone.dylib $(python3 -c 'import json,sys
for v in json.load(open(sys.argv[1]))["older"]:
    print("librclone-" + v["version"][1:] + ".dylib")' "$ROOT/dev/rclone-versions.json" | tr '\n' ' ')"

for name in $WANT; do
  bin="$APP/Contents/Frameworks/$name"
  if [ ! -f "$bin" ]; then fail "$name is not in the app"; continue; fi
  archs="$(lipo -archs "$bin")"
  echo "-- $name ($(stat -f%z "$bin") bytes, $archs)"
  for arch in arm64 x86_64; do
    [[ " $archs " == *" $arch "* ]] || fail "$name lacks $arch (has: $archs)"
  done
  for arch in $archs; do
    got="$(nm -arch "$arch" -gU "$bin" 2>/dev/null || true)"
    for sym in _RcloneInitialize _RcloneFinalize _RcloneRPC _RcloneFreeString; do
      awk -v s="$sym" '$NF==s && $(NF-1)!="U" {f=1} END{exit !f}' <<<"$got" \
        || fail "$name $arch does not define $sym"
    done
  done
done

# The app executable itself holds no engine: the libraries above are opened one
# at a time at start.
exe="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Info.plist" 2>/dev/null || echo Airclone)"
bin="$APP/Contents/MacOS/$exe"
if [ -f "$bin" ] && [[ "$(nm -g "$bin" 2>/dev/null)" == *_RcloneRPC* ]]; then
  fail "$(basename "$bin") holds an engine of its own"
fi
[ "$BAD" = 0 ] && echo "engines as they should be"
exit "$BAD"
