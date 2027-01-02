#!/usr/bin/env bash
# What a built iPhone/iPad app must hold: one framework for each pinned rclone
# version, each exporting the four engine symbols, and NO engine in the app
# itself (two Go runtimes in one process are not supported).
#
# Usage: dev/ios/check-engines.sh path/to/Runner.app
# Prints what it sees; exits 1 when something is not as it should be.
set -uo pipefail
APP="${1:?usage: $0 path/to/App.app}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BAD=0
fail() { echo "::error::$1"; BAD=1; }

WANT="RcloneEngine $(python3 -c 'import json,sys
for v in json.load(open(sys.argv[1]))["older"]:
    print("RcloneEngine_" + v["version"][1:].replace(".", "_"))' "$ROOT/dev/rclone-versions.json" | tr '\n' ' ')"

for name in $WANT; do
  bin="$APP/Frameworks/$name.framework/$name"
  if [ ! -f "$bin" ]; then fail "$name.framework is not in the app"; continue; fi
  echo "-- $name ($(stat -f%z "$bin") bytes, $(lipo -archs "$bin"))"
  for f in Info.plist PrivacyInfo.xcprivacy; do
    [ -f "$APP/Frameworks/$name.framework/$f" ] || fail "$name.framework has no $f"
  done
  for arch in $(lipo -archs "$bin"); do
    got="$(nm -arch "$arch" -gU "$bin" | awk '{print $NF}' | sort | tr '\n' ' ')"
    want="_RcloneFinalize _RcloneFreeString _RcloneInitialize _RcloneRPC "
    [ "$got" = "$want" ] || fail "$name $arch exports: $got"
  done
done

# Every Mach-O beside the frameworks (the app, and Xcode's debug dylib).
for f in "$APP"/*; do
  [ -f "$f" ] || continue
  [[ "$(file "$f")" == *Mach-O* ]] || continue
  if [[ "$(nm -g "$f" 2>/dev/null)" == *_RcloneRPC* ]]; then
    fail "$(basename "$f") holds an engine of its own"
  fi
done
[ "$BAD" = 0 ] && echo "engines as they should be"
exit "$BAD"
