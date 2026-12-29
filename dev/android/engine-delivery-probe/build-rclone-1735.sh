#!/usr/bin/env bash
# Cross-build the exact rclone v1.73.5 tag for Airclone's Android ABIs.
# Run under flock ~/airclone-scratch/flutter.lock and MemoryMax=9G.
set -euo pipefail
repo="$(cd "$(dirname "$0")/../../.." && pwd)"
source_dir="$repo/build/engine-android-rclone"
ndk="$repo/build/engine-android-sdk/ndk/28.2.13676358"
out="$repo/build/engine-android-built"
[ -d "$source_dir/.git" ] || { echo "missing source: clone rclone tag v1.73.5 into $source_dir" >&2; exit 2; }
[ "$(git -C "$source_dir" describe --tags --exact-match 2>/dev/null)" = v1.73.5 ] ||
  { echo 'source is not exactly the rclone v1.73.5 tag' >&2; exit 2; }
[ -x "$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/x86_64-linux-android26-clang" ] ||
  { echo "missing NDK 28.2.13676358: $ndk" >&2; exit 2; }
export GOMODCACHE="$source_dir/build/engine-android-go-mod"
export GOCACHE="$source_dir/build/engine-android-go-cache"
export GOTOOLCHAIN=local GOOS=android CGO_ENABLED=1
export CGO_LDFLAGS='-fuse-ld=lld -Wl,--hash-style=both -s'
abi="${1:-all}"
case "$abi" in all|x86_64|arm64-v8a|armeabi-v7a) ;; *) echo 'abi must be all, x86_64, arm64-v8a, or armeabi-v7a' >&2; exit 2 ;; esac
build_one() {
  local name="$1" arch="$2" compiler="$3" arm="$4"
  [ "$abi" = all ] || [ "$abi" = "$name" ] || return 0
  export GOARCH="$arch" CC="$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/$compiler"
  if [ -n "$arm" ]; then export GOARM="$arm"; else unset GOARM || true; fi
  mkdir -p "$out/$name"
  (cd "$source_dir" && go build -tags 'android noselfupdate' -trimpath \
    -ldflags '-s -w -buildid= -X github.com/rclone/rclone/fs.Version=v1.73.5' \
    -o "$out/$name/librclone_v1735.so" .)
  file "$out/$name/librclone_v1735.so"
  sha256sum "$out/$name/librclone_v1735.so"
  readelf -lW "$out/$name/librclone_v1735.so" | rg 'LOAD|GNU_RELRO'
}
build_one x86_64 amd64 x86_64-linux-android26-clang ''
build_one arm64-v8a arm64 aarch64-linux-android26-clang ''
build_one armeabi-v7a arm armv7a-linux-androideabi26-clang 7
