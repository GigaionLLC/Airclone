#!/usr/bin/env bash
# Short CI probe for the link that failed for rclone v1.73.5 (iphoneos arm64):
#   Undefined symbols for architecture arm64:
#     "_internal/cpu.sysctlEnabled", referenced from:
#         _runtime.text in librclone.a[2](go.o)
#
# One version, one target. Builds the c-archive under the old storj patch
# (control) and under the general patch; links each with candidate linker
# settings; prints every result as one LINK-PROBE line. Exit 0 only when the
# general patch links and exports exactly the four Rclone* symbols, so the
# long jobs in engine-versions-proof.yml run only when it does.
#
# Usage: dev/apple-engines/link-probe.sh   (on a Mac with Xcode + Go)
set -uo pipefail

VERSION="v1.73.5"
SDK_NAME="iphoneos"
GOARCH_NAME="arm64"
MIN_VERSION="13.0"          # must match build-librclone-ios.sh
REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CLANG="${REPO_ROOT}/dev/ios/clangwrap.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/airclone-link-probe.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
START=$(date +%s)

exports="$WORK/exports.txt"
printf '_%s\n' RcloneInitialize RcloneFinalize RcloneRPC RcloneFreeString > "$exports"

echo "== link-probe: rclone ${VERSION}, ${SDK_NAME} ${GOARCH_NAME}, $(go env GOVERSION) =="

mkdir -p "$WORK/app"
cp "${REPO_ROOT}/dev/ios/librclone_ios.go" "$WORK/app/main.go"
cd "$WORK/app"
go mod init airclone-librclone-ios >/dev/null 2>&1 || true
if ! go get "github.com/rclone/rclone@${VERSION}" >"$WORK/goget.log" 2>&1; then
  tail -30 "$WORK/goget.log"
  echo "LINK-PROBE result: FAIL (go get rclone ${VERSION})"
  exit 1
fi
STORJ_VER="$(go list -m -f '{{.Version}}' storj.io/common)"
STORJ_SRC="$(go env GOMODCACHE)/storj.io/common@${STORJ_VER}"
echo "== storj.io/common ${STORJ_VER} =="
echo "-- upstream files naming internal/cpu.sysctlEnabled:"
find "$STORJ_SRC" -type f -name '*.go' -exec grep -l 'internal/cpu\.sysctlEnabled' {} + | sed "s|^${STORJ_SRC}/|  |"

GOCACHE_DIR="$WORK/.gocache-${SDK_NAME}-${GOARCH_NAME}"
mkdir -p "$GOCACHE_DIR"

prepare_storj() { # dst, mode: old = write cpu_darwin_arm64.go only; scan = every match
  local dst="$1" mode="$2"
  rm -rf "${dst:?}"
  cp -R "$STORJ_SRC" "$dst"
  chmod -R u+w "$dst"
  case "$mode" in
    old)
      mkdir -p "$dst/internal/hmacsha512"
      printf 'package hmacsha512\n' > "$dst/internal/hmacsha512/cpu_darwin_arm64.go"
      ;;
    scan)
      find "$dst" -type f -name '*.go' | while IFS= read -r f; do
        if grep -q 'internal/cpu\.sysctlEnabled' "$f"; then
          echo "  neutralised $(basename "$f")"
          printf 'package hmacsha512\n' > "$f"
        fi
      done
      ;;
  esac
}

build_archive() { # storj dst, out archive, log
  local dst="$1" out="$2" log="$3"
  go mod edit -replace "storj.io/common=${dst}"
  go mod tidy >/dev/null 2>&1 || true
  mkdir -p "$(dirname "$out")"
  SDK="$SDK_NAME" MIN_VERSION="$MIN_VERSION" GOARCH="$GOARCH_NAME" \
  GOOS=ios CGO_ENABLED=1 CC="$CLANG" CXX="$CLANG" GOCACHE="$GOCACHE_DIR" \
    go build -tags 'noselfupdate' -trimpath \
      -ldflags "-s -w -X github.com/rclone/rclone/fs.Version=${VERSION}" \
      -buildmode=c-archive -o "$out" . >"$log" 2>&1
}

link_dylib() { # archive, out, log, extra linker flags...
  local ar="$1" out="$2" log="$3"; shift 3
  SDK="$SDK_NAME" MIN_VERSION="$MIN_VERSION" GOARCH="$GOARCH_NAME" "$CLANG" -dynamiclib \
    -o "$out" -install_name "@rpath/RcloneEngine.framework/RcloneEngine" \
    -Wl,-force_load,"$ar" \
    -Wl,-exported_symbols_list,"$exports" \
    "$@" \
    -framework CoreFoundation -framework Foundation -framework Security -lresolv >"$log" 2>&1
}

CONTROL_BUILD=fail CONTROL_LINK=skipped CONTROL_NODEAD=skipped
DYN_LINK=skipped DYN_UNDEF=skipped
SCAN_BUILD=fail SCAN_LINK=skipped SCAN_EXPORTS=skipped SCAN_GOT=""

prepare_storj "$WORK/storj-control" old
if build_archive "$WORK/storj-control" "$WORK/control/librclone.a" "$WORK/build-control.log" &&
   test -f "$WORK/control/librclone.h"; then
  CONTROL_BUILD=ok
else
  tail -20 "$WORK/build-control.log"
fi
echo "LINK-PROBE build control_current_patch build=$CONTROL_BUILD"

if [ "$CONTROL_BUILD" = ok ]; then
  if link_dylib "$WORK/control/librclone.a" "$WORK/control.dylib" "$WORK/link-control.log" \
       -Wl,-dead_strip; then
    CONTROL_LINK=ok
  else
    CONTROL_LINK=fail
  fi
  echo "LINK-PROBE candidate control_current_patch link=$CONTROL_LINK sysctl_in_error=$(grep -c 'sysctlEnabled' "$WORK/link-control.log" 2>/dev/null || true)"
  [ "$CONTROL_LINK" = fail ] && sed -n '1,6p' "$WORK/link-control.log" | sed 's/^/    /'

  if link_dylib "$WORK/control/librclone.a" "$WORK/control-nodead.dylib" "$WORK/link-nodead.log" \
       >/dev/null 2>&1; then
    CONTROL_NODEAD=ok
  else
    CONTROL_NODEAD=fail
  fi
  echo "LINK-PROBE candidate control_without_dead_strip link=$CONTROL_NODEAD sysctl_in_error=$(grep -c 'sysctlEnabled' "$WORK/link-nodead.log" 2>/dev/null || true)"

  if link_dylib "$WORK/control/librclone.a" "$WORK/control-dyn.dylib" "$WORK/link-dyn.log" \
       -Wl,-dead_strip -Wl,-undefined,dynamic_lookup; then
    DYN_LINK=ok
    if nm -u "$WORK/control-dyn.dylib" 2>/dev/null | grep -q 'sysctlEnabled'; then
      DYN_UNDEF=yes
    else
      DYN_UNDEF=no
    fi
  else
    DYN_LINK=fail
  fi
  echo "LINK-PROBE candidate control_undefined_dynamic_lookup link=$DYN_LINK undefined_sysctlEnabled=$DYN_UNDEF"
fi

prepare_storj "$WORK/storj-scan" scan
if build_archive "$WORK/storj-scan" "$WORK/scan/librclone.a" "$WORK/build-scan.log" &&
   test -f "$WORK/scan/librclone.h"; then
  SCAN_BUILD=ok
else
  tail -20 "$WORK/build-scan.log"
fi
if [ "$SCAN_BUILD" = ok ]; then
  if link_dylib "$WORK/scan/librclone.a" "$WORK/scan.dylib" "$WORK/link-scan.log" \
       -Wl,-dead_strip; then
    SCAN_LINK=ok
  else
    SCAN_LINK=fail
    sed -n '1,6p' "$WORK/link-scan.log" | sed 's/^/    /'
  fi
fi
if [ "$SCAN_LINK" = ok ]; then
  SCAN_GOT="$(nm -gU "$WORK/scan.dylib" | awk '{print $NF}' | sort | tr '\n' ' ')"
  if [ "$SCAN_GOT" = "_RcloneFinalize _RcloneFreeString _RcloneInitialize _RcloneRPC " ]; then
    SCAN_EXPORTS=ok
  else
    SCAN_EXPORTS=bad
  fi
fi
echo "LINK-PROBE candidate patch_scan_linkname build=$SCAN_BUILD link=$SCAN_LINK exports=$SCAN_EXPORTS got=$SCAN_GOT"

SECS=$(( $(date +%s) - START ))
echo "LINK-PROBE summary seconds=$SECS control_link=$CONTROL_LINK control_without_dead_strip=$CONTROL_NODEAD dynamic_lookup_link=$DYN_LINK dynamic_lookup_undefined=$DYN_UNDEF scan_link=$SCAN_LINK scan_exports=$SCAN_EXPORTS"
if [ "$SCAN_BUILD" = ok ] && [ "$SCAN_LINK" = ok ] && [ "$SCAN_EXPORTS" = ok ]; then
  echo "LINK-PROBE result: PASS (patch_scan_linkname links and exports the four symbols)"
  exit 0
fi
echo "LINK-PROBE result: FAIL"
exit 1
