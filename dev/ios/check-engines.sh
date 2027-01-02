#!/usr/bin/env bash
# What a built iPhone/iPad app must hold: one framework for each engine version
# of the `ios` platform in dev/rclone-versions.json, each exporting the four
# engine symbols, no other engine framework, and NO engine in the app itself
# (two Go runtimes in one process are not supported). It also checks the raw
# size of the device app against the limit below.
#
# Usage: dev/ios/check-engines.sh path/to/Runner.app
# Prints what it sees; exits 1 when something is not as it should be.
set -uo pipefail
APP="${1:?usage: $0 path/to/App.app}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BAD=0
fail() { echo "::error::$1"; BAD=1; }

WANT="$(python3 - "$ROOT" <<'PY'
import sys
from pathlib import Path
sys.path.insert(0, str(Path(sys.argv[1]) / "tool"))
import engine_versions as ev
data = ev.read()
current = data["current"]["version"]
print(" ".join(
    "RcloneEngine" if item["version"] == current
    else "RcloneEngine_" + item["version"][1:].replace(".", "_")
    for item in ev.versions_for(data, "ios")
))
PY
)"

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

# An old engine left in Frameworks is as wrong as a missing one: it would grow
# the app and offer a version the app's own list does not carry.
for fw in "$APP/Frameworks"/RcloneEngine*.framework; do
  [ -d "$fw" ] || continue
  base="$(basename "$fw" .framework)"
  case " $WANT " in
    *" $base "*) ;;
    *) fail "$base.framework is not part of this platform's engines" ;;
  esac
done

# Every Mach-O beside the frameworks (the app, and Xcode's debug dylib).
for f in "$APP"/*; do
  [ -f "$f" ] || continue
  [[ "$(file "$f")" == *Mach-O* ]] || continue
  if [[ "$(nm -g "$f" 2>/dev/null)" == *_RcloneRPC* ]]; then
    fail "$(basename "$f") holds an engine of its own"
  fi
done

# Size guard for the device app. Apple processed 1.5.0 at 0.906 x its raw file
# sum (298.5 MB processed / 329.6 MB raw). That four-engine raw size less the
# two removed engines is 329.6 - 63.8 (1.74.4) - 62.8 (1.73.5) = 203.0 MB.
# Keeping the processed size under Apple's 200 MB mobile-data prompt means raw
# <= 200 / 0.906 = 220.7 MB; use 220,000,000 bytes. Simulator builds carry fat
# simulator frameworks and are not the shipped app.
IOS_APP_RAW_LIMIT=220000000
PLATFORM="$(/usr/libexec/PlistBuddy -c 'Print :DTPlatformName' \
  "$APP/Info.plist" 2>/dev/null || true)"
case "$APP" in
  *iphonesimulator*) IS_SIMULATOR=1 ;;
  *) IS_SIMULATOR=0 ;;
esac
if [ "$PLATFORM" = "iphoneos" ] || { [ -z "$PLATFORM" ] && [ "$IS_SIMULATOR" = 0 ]; }; then
  RAW="$(python3 - "$APP" <<'PY'
import os
import sys
total = 0
for root, _, names in os.walk(sys.argv[1]):
    for name in names:
        path = os.path.join(root, name)
        if os.path.islink(path):
            continue
        try:
            total += os.path.getsize(path)
        except OSError:
            pass
print(total)
PY
)"
  echo "-- app raw size $RAW bytes (limit $IOS_APP_RAW_LIMIT)"
  if [ "$RAW" -gt "$IOS_APP_RAW_LIMIT" ]; then
    fail "the app's files total $RAW bytes; the raw limit is $IOS_APP_RAW_LIMIT bytes (Apple's processed size would exceed 200 MB)"
  fi
else
  echo "-- simulator app: device size limit skipped"
fi

[ "$BAD" = 0 ] && echo "engines as they should be"
exit "$BAD"
