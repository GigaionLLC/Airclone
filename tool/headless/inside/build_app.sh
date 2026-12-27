#!/usr/bin/env bash
# Runs in the build container. /src/app and /src/packages are the checkout, read
# only; /work is this build's own volume. The path is the same for every build,
# so CMake's absolute paths stay right when one build starts as a copy of another.
set -euo pipefail

exec 9>/work/.lock
flock -n 9 || { echo "another build of this name is running" >&2; exit 1; }

if [ -d /from ] && [ ! -d /work/src ]; then
  echo "== starting from a copy of the other build"
  cp -a /from/. /work/
fi

# Compared by content and written with today's time. Keeping the checkout's times
# would leave ninja with an old object file after a switch to a checkout whose
# files are older.
mkdir -p /work/src
rsync -rlpc --delete /src/packages /work/src/ --exclude=.dart_tool --exclude=build
rsync -rlpc --delete /src/app /work/src/ \
  --exclude=/app/build --exclude=/app/.dart_tool --exclude=/app/linux/flutter/ephemeral \
  --exclude='/app/.flutter-plugins*' \
  --exclude=/app/{android,ios,macos,windows,web,test,integration_test,test_driver}

cd /work/src/app
deps="$(cat pubspec.yaml pubspec.lock ../packages/*/pubspec.yaml | sha256sum)"
if [ ! -f .dart_tool/package_config.json ] || [ "$(cat /work/.deps 2>/dev/null)" != "$deps" ]; then
  flutter pub get --enforce-lockfile
  echo "$deps" >/work/.deps
fi
mode="${LAB_BUILD_MODE:-release}"
defines=()
[ "$mode" != profile ] || defines+=(--dart-define=AIRCLONE_STARTUP_TRACE=true)
flutter build linux "--$mode" --no-pub "${defines[@]}"

rm -rf /work/bundle.new
cp -a "build/linux/x64/$mode/bundle" /work/bundle.new
cp /opt/rclone/rclone /work/bundle.new/rclone
rm -rf /work/bundle
mv /work/bundle.new /work/bundle
/work/bundle/airclone --version
