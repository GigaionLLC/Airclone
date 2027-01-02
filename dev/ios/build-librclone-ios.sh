#!/usr/bin/env bash
# Builds the iPhone/iPad engines: one DYNAMIC FRAMEWORK per rclone version.
#
# The app holds several versions and opens exactly one of them, at start, with
# dlopen. Nothing of Go is linked into the app itself:
#
#  - Go cannot build `-buildmode=c-shared` for iOS. So each version is built as a
#    c-archive and then linked, alone, into its own dynamic library
#    (-force_load, only the four Rclone* symbols exported, two-level namespace).
#  - A Go runtime starts as soon as the image holding it is loaded, called or
#    not. Two of them in one process are not supported. That is why the current
#    version is a framework too: linked into the app it would always be running.
#
# Versions: the two pinned in dev/rclone-versions.json. The current one
# (RCLONE_VERSION below) is RcloneEngine.framework; the other one is
# RcloneEngine_X_Y_Z.framework. Every platform carries these same two.
#
#  - The package built is dev/ios/librclone_ios.go, a trimmed re-export, NOT
#    rclone's own librclone. See that file for why cmd/mount2 makes the stock one
#    unusable for the simulator slice.
#  - storj.io/common carries a go:linkname into the Go runtime that breaks the
#    c-archive relink, so it is neutralised through a module replace.
#  - Each target gets its OWN GOCACHE. A shared cache silently poisons the
#    simulator build with device-tagged artifacts (golang/go#57442).
#  - Each version gets its OWN module directory: a shared go.mod keeps the newer
#    dependencies when an older rclone is asked for.
#
# Go does NOT apply its own //go:cgo_ldflag directives for c-archive, so the link
# below must name CoreFoundation, Security and libresolv.
#
# Out: app/ios/librclone/{device,simulator}/*.framework (what Xcode embeds, see
# embed-engines.sh), device/dSYMs, and one .xcframework per version.
#
# Usage: dev/ios/build-librclone-ios.sh [-v CURRENT_VERSION] [-o OUT_DIR] [-c]
#        -c builds the current version only.
set -euo pipefail

RCLONE_VERSION="v1.76.1"
MIN_VERSION="13.0"          # must match IPHONEOS_DEPLOYMENT_TARGET
REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT_DIR="${REPO_ROOT}/app/ios/librclone"
CURRENT_ONLY=""

while getopts "v:o:c" opt; do
  case "$opt" in
    v) RCLONE_VERSION="$OPTARG" ;;
    o) OUT_DIR="$OPTARG" ;;
    c) CURRENT_ONLY=1 ;;
    *) echo "usage: $0 [-v CURRENT_VERSION] [-o OUT_DIR] [-c]" >&2; exit 2 ;;
  esac
done

ROOT_WORK="${HOME}/.airclone-librclone-ios"
CLANG="${REPO_ROOT}/dev/ios/clangwrap.sh"

OLDER=""
if [ -z "$CURRENT_ONLY" ]; then
  OLDER="$(python3 - "$REPO_ROOT" "$RCLONE_VERSION" <<'PY'
import sys
from pathlib import Path
sys.path.insert(0, str(Path(sys.argv[1]) / "tool"))
import engine_versions as ev
current = sys.argv[2]
version = ev.read()["older"]["version"]
if version != current:
    print(version)
PY
)"
fi

mkdir -p "${OUT_DIR:?}"
# Only what this script makes.
for old in "${OUT_DIR:?}"/device "${OUT_DIR:?}"/simulator "${OUT_DIR:?}"/*.xcframework; do
  if [ -e "$old" ]; then rm -rf "${old:?}"; fi
done
mkdir -p "${OUT_DIR}/device/dSYMs" "${OUT_DIR}/simulator"

exports="$(mktemp)"
printf '_%s\n' RcloneInitialize RcloneFinalize RcloneRPC RcloneFreeString > "$exports"

build_archive() { # version, sdk, goarch, out_dir
  local version="$1" sdk="$2" goarch="$3" out="$4"
  echo "== ${version} ${sdk} ${goarch} =="
  mkdir -p "$out"
  SDK="$sdk" MIN_VERSION="$MIN_VERSION" GOARCH="$goarch" \
  GOOS=ios CGO_ENABLED=1 CC="$CLANG" CXX="$CLANG" \
  GOCACHE="${ROOT_WORK}/.gocache-${sdk}-${goarch}" \
    go build -tags 'noselfupdate' -trimpath \
      -ldflags "-s -w -X github.com/rclone/rclone/fs.Version=${version}" \
      -buildmode=c-archive -o "${out}/librclone.a" .
  # A c-archive emits the header beside the archive, but only if the main package
  # actually uses cgo - so its absence is a real signal, not a cosmetic one.
  test -f "${out}/librclone.h" || { echo "no header emitted - cgo not in play?" >&2; exit 1; }
}

link_dylib() { # sdk, goarch, archive, name, out
  SDK="$1" MIN_VERSION="$MIN_VERSION" GOARCH="$2" "$CLANG" -dynamiclib \
    -o "$5" -install_name "@rpath/$4.framework/$4" \
    -Wl,-force_load,"$3" \
    -Wl,-exported_symbols_list,"$exports" -Wl,-dead_strip \
    -framework CoreFoundation -framework Foundation -framework Security -lresolv
}

# The privacy manifest of each framework. Go and rclone read file times, free
# disk space and a monotonic clock: Apple's "required reason" APIs.
privacy_manifest() {
  cat <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>NSPrivacyTracking</key><false/>
  <key>NSPrivacyTrackingDomains</key><array/>
  <key>NSPrivacyCollectedDataTypes</key><array/>
  <key>NSPrivacyAccessedAPITypes</key>
  <array>
    <dict>
      <key>NSPrivacyAccessedAPIType</key><string>NSPrivacyAccessedAPICategoryFileTimestamp</string>
      <key>NSPrivacyAccessedAPITypeReasons</key><array><string>C617.1</string><string>3B52.1</string></array>
    </dict>
    <dict>
      <key>NSPrivacyAccessedAPIType</key><string>NSPrivacyAccessedAPICategoryDiskSpace</string>
      <key>NSPrivacyAccessedAPITypeReasons</key><array><string>E174.1</string><string>85F4.1</string></array>
    </dict>
    <dict>
      <key>NSPrivacyAccessedAPIType</key><string>NSPrivacyAccessedAPICategorySystemBootTime</string>
      <key>NSPrivacyAccessedAPITypeReasons</key><array><string>35F9.1</string></array>
    </dict>
  </array>
</dict>
</plist>
PLIST
}

framework() { # dir, name, bundle_id, version, platform, binary
  local fw="$1/$2.framework"
  mkdir -p "$fw"
  cp "$6" "$fw/$2"
  privacy_manifest > "$fw/PrivacyInfo.xcprivacy"
  cat > "$fw/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleExecutable</key><string>$2</string>
  <key>CFBundleIdentifier</key><string>$3</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>$2</string>
  <key>CFBundlePackageType</key><string>FMWK</string>
  <key>CFBundleShortVersionString</key><string>$4</string>
  <key>CFBundleVersion</key><string>$4</string>
  <key>CFBundleSupportedPlatforms</key><array><string>$5</string></array>
  <key>MinimumOSVersion</key><string>${MIN_VERSION}</string>
</dict>
</plist>
PLIST
  plutil -lint "$fw/Info.plist" "$fw/PrivacyInfo.xcprivacy"
}

build_engine() ( # version, framework name, bundle id
  version="$1" name="$2" id="$3"
  WORK="${ROOT_WORK}/${version}"
  mkdir -p "$WORK"
  cp "${REPO_ROOT}/dev/ios/librclone_ios.go" "$WORK/main.go"
  cd "$WORK"
  [ -f go.mod ] || go mod init airclone-librclone-ios
  go get "github.com/rclone/rclone@${version}"

  # --- storj.io/common: neutralise the go:linkname that breaks the relink ------
  STORJ_VER="$(go list -m -f '{{.Version}}' storj.io/common 2>/dev/null || true)"
  if [ -n "$STORJ_VER" ]; then
    STORJ_SRC="$(go env GOMODCACHE)/storj.io/common@${STORJ_VER}"
    STORJ_DST="${WORK}/storj-patched-${STORJ_VER}"
    echo "== patching storj.io/common ${STORJ_VER} =="
    rm -rf "${STORJ_DST:?}"
    cp -R "$STORJ_SRC" "$STORJ_DST"
    chmod -R u+w "$STORJ_DST"
    # Upstream carries //go:linkname sysctlEnabled internal/cpu.sysctlEnabled
    # in internal/hmacsha512. The file name moved between versions:
    # sha512block_darwin_arm64.go in v0.0.0-20251107171817 (rclone v1.73.5),
    # cpu_darwin_arm64.go from v0.0.0-20260225132117 (rclone v1.74.4 and up).
    # A _darwin_arm64.go file is compiled for ios too (go/build/build.go:
    # ios satisfies the darwin build tag), while Go's internal/cpu/cpu_darwin.go
    # is `darwin && !ios` and does not define sysctlEnabled there, so the
    # reference survives into the final link. Overwrite every file naming it.
    find "${STORJ_DST}/internal/hmacsha512" -type f -name '*.go' | while IFS= read -r f; do
      if grep -q 'internal/cpu\.sysctlEnabled' "$f"; then
        echo "  neutralised $(basename "$f")"
        printf 'package hmacsha512\n' > "$f"
      fi
    done
    go mod edit -replace "storj.io/common=${STORJ_DST}"
    go mod tidy >/dev/null 2>&1 || true
  fi

  build_archive "$version" iphoneos        arm64 "${WORK}/out/ios-arm64"
  build_archive "$version" iphonesimulator arm64 "${WORK}/out/ios-arm64-sim"
  # x86_64 simulator is NOT optional: `flutter build ios --simulator` emits a FAT
  # x86_64+arm64 app.
  build_archive "$version" iphonesimulator amd64 "${WORK}/out/ios-amd64-sim"

  out="${WORK}/out"
  link_dylib iphoneos        arm64 "$out/ios-arm64/librclone.a"     "$name" "$out/device.dylib"
  link_dylib iphonesimulator arm64 "$out/ios-arm64-sim/librclone.a" "$name" "$out/sim-arm64.dylib"
  link_dylib iphonesimulator amd64 "$out/ios-amd64-sim/librclone.a" "$name" "$out/sim-amd64.dylib"
  lipo -create "$out/sim-arm64.dylib" "$out/sim-amd64.dylib" -output "$out/sim.dylib"

  short="${version#v}"
  framework "${OUT_DIR}/device"    "$name" "$id" "$short" iPhoneOS        "$out/device.dylib"
  framework "${OUT_DIR}/simulator" "$name" "$id" "$short" iPhoneSimulator "$out/sim.dylib"

  # A dSYM with the binary's UUID, or App Store Connect warns for each framework.
  # Before the strip, which leaves the exported symbols only.
  dsym="${OUT_DIR}/device/dSYMs/${name}.framework.dSYM"
  dsymutil "${OUT_DIR}/device/${name}.framework/${name}" -o "$dsym"
  xcrun strip -x "${OUT_DIR}/device/${name}.framework/${name}"
  # The linker's ad-hoc signature does not survive strip.
  codesign --force --sign - "${OUT_DIR}/device/${name}.framework/${name}"

  xcodebuild -create-xcframework \
    -framework "${OUT_DIR}/device/${name}.framework" -debug-symbols "$dsym" \
    -framework "${OUT_DIR}/simulator/${name}.framework" \
    -output "${OUT_DIR}/${name}.xcframework"
)

build_engine "$RCLONE_VERSION" RcloneEngine com.gigaionllc.airclone.engine
for v in $OLDER; do
  n="${v#v}"
  build_engine "$v" "RcloneEngine_${n//./_}" "com.gigaionllc.airclone.engine.v${n//./-}"
done

echo "== built =="
for fw in "${OUT_DIR}"/device/*.framework "${OUT_DIR}"/simulator/*.framework; do
  bin="$fw/$(basename "$fw" .framework)"
  echo "  ${fw#"${OUT_DIR}/"}: $(lipo -archs "$bin"), $(stat -f%z "$bin") bytes"
done
