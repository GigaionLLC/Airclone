#!/usr/bin/env bash
# Package a built Flutter Linux bundle as a Flatpak bundle (.flatpak).
#
#   dev/linux/build-flatpak.sh [BUNDLE_DIR] [OUTPUT]
#
# Defaults to app/build/linux/x64/release/bundle and airclone.flatpak in the repo
# root. Produces a SINGLE-FILE bundle a user installs with:
#
#   flatpak install --user ./airclone.flatpak
#
# Needs flatpak + flatpak-builder and the GNOME runtime/SDK. Unlike the AppImage
# script this one cannot fetch its own tooling: flatpak-builder is not
# distributable as a standalone binary, so it has to be installed.
#
# WHY IT BUILDS FROM THE PREBUILT BUNDLE. The GNOME SDK has no Flutter
# toolchain, and teaching the manifest to fetch one so it can rebuild what CI
# just built serves nobody for a direct download. Our own offline source recipe
# lives in app/linux/flathub/ and is separate from this release Flatpak. It is
# not submitted while Flathub does not accept AI-assisted packaging — see
# dev/plans/flathub-plan.md.
#
# THE APP ID IS `com.gigaionllc.airclone`, AND IT IS ALSO THE ONE IN OUR OWN
# SOURCE RECIPE (app/linux/flathub/). Its domain is gigaionllc.com, which
# Gigaion, LLC controls, and it is already the Android, iOS and macOS
# identifier. An ID cannot be renamed without a resubmission, so it does not
# move. It is written in several files that must agree — APPLICATION_ID in
# linux/CMakeLists.txt (what the running window reports), the manifests, and
# the .desktop, .metainfo.xml and icon file names — or the app loses its icon
# in the dock; app/test/linux_app_id_test.dart holds them together.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# flatpak-builder builds for the host architecture; only the defaults below
# need to know it. release.yml passes both paths explicitly, per architecture.
case "$(uname -m)" in
  aarch64|arm64) FLUTTER_ARCH=arm64; DEFAULT_OUT=airclone-aarch64.flatpak ;;
  *) FLUTTER_ARCH=x64; DEFAULT_OUT=airclone.flatpak ;;
esac
BUNDLE="${1:-$REPO/app/build/linux/$FLUTTER_ARCH/release/bundle}"
OUTPUT="${2:-$REPO/$DEFAULT_OUT}"
PKG="$REPO/app/linux/packaging"
APP_ID="com.gigaionllc.airclone"
# The MANIFEST is the source of truth for which runtime this builds against.
# FLATPAK_RUNTIME_VERSION overrides it AND rewrites the staged copy, so the two
# can never disagree - which is how you try a bump without committing one.
MANIFEST_RUNTIME=""
RUNTIME_VERSION="${FLATPAK_RUNTIME_VERSION:-}"
WORK="${FLATPAK_WORK:-$(mktemp -d)}"

say() { printf '\n== %s\n' "$*"; }

MANIFEST_RUNTIME="$(sed -n "s/^runtime-version: *'\{0,1\}\([0-9][0-9]*\)'\{0,1\} *$/\1/p" \
  "$PKG/$APP_ID.yml" | head -1)"
[ -n "$MANIFEST_RUNTIME" ] || {
  echo "Could not read runtime-version from the manifest." >&2
  exit 1
}
RUNTIME_VERSION="${RUNTIME_VERSION:-$MANIFEST_RUNTIME}"

[ -x "$BUNDLE/airclone" ] || {
  echo "No Flutter bundle at $BUNDLE — run 'flutter build linux --release' first." >&2
  exit 1
}
[ -x "$BUNDLE/airclone-cli" ] || {
  echo "No console program at $BUNDLE/airclone-cli — build it with 'dart tool/build_cli.dart --out $BUNDLE' first." >&2
  exit 1
}
command -v flatpak >/dev/null || { echo "flatpak is not installed." >&2; exit 1; }
command -v flatpak-builder >/dev/null || {
  echo "flatpak-builder is not installed." >&2; exit 1;
}

say "Ensuring the GNOME runtime is available"
flatpak remote-add --user --if-not-exists flathub \
  https://dl.flathub.org/repo/flathub.flatpakrepo
# Both, and non-interactively: the SDK is needed to BUILD, the Platform to RUN,
# and flatpak-builder's error when one is missing names only the other.
flatpak install --user --noninteractive flathub \
  "org.gnome.Platform//$RUNTIME_VERSION" "org.gnome.Sdk//$RUNTIME_VERSION" || {
  echo "Could not install the GNOME runtime $RUNTIME_VERSION." >&2
  echo "Set FLATPAK_RUNTIME_VERSION to a version Flathub still offers." >&2
  exit 1
}

say "What the runtime already provides"
# The Flutter binary hard-links libmpv (media preview) and libsecret (the
# credential store). The AppImage gets them by copying from the build host;
# a Flatpak cannot — the sandbox has no access to the host's libraries, so
# anything the runtime lacks has to be BUILT as a module in the manifest.
# Printing it makes that a fact rather than a guess, and shows when a runtime
# bump changes the answer.
flatpak run --user --command=sh "org.gnome.Sdk//$RUNTIME_VERSION" -c \
  'ldconfig -p | grep -E "libmpv|libplacebo|libass|libsecret|libavcodec|appindicator|dbusmenu" || true' \
  2>/dev/null | sed 's/^/  /' || echo "  (could not inspect the runtime)"

say "Staging the build context"
CTX="$WORK/context"
rm -rf "$CTX"; mkdir -p "$CTX/bundle" "$CTX/icons"
cp -a "$BUNDLE"/. "$CTX/bundle/"
cp "$PKG/$APP_ID.desktop" "$PKG/$APP_ID.metainfo.xml" "$CTX/"
cp "$PKG"/icons/*.png "$CTX/icons/"
cp "$PKG/$APP_ID.yml" "$CTX/"
# The tray's appindicator modules (#54), which the manifest names by path.
cp -a "$PKG/flatpak-modules" "$CTX/"
if [ "$RUNTIME_VERSION" != "$MANIFEST_RUNTIME" ]; then
  echo "  building against runtime $RUNTIME_VERSION, not the manifest's $MANIFEST_RUNTIME"
  sed -i "s/^runtime-version: .*/runtime-version: '$RUNTIME_VERSION'/" \
    "$CTX/$APP_ID.yml"
fi
# The host-side fusermount the manifest installs, for mounting. See the manifest.
cp "$PKG/fusermount-wrapper.sh" "$CTX/"

# /app/bin/airclone. Keeps the bundle intact under /app/airclone (see the
# manifest) while giving Flatpak the single `command` it expects on PATH.
cat > "$CTX/airclone-launcher" <<'LAUNCHER'
#!/bin/sh
# `airclone-cli` starts the hidden host with flatpak-spawn, which waits for the
# command in the new sandbox to exit. Return the launcher shell at once and keep
# the app running in that sandbox: otherwise the caller's sandbox and its stdout
# pipe stay open until the hidden app ends.
if [ "${1:-}" = "--assistant-host" ]; then
  /app/airclone/airclone "$@" </dev/null >/dev/null 2>&1 &
  exit 0
fi
# The Flutter binary must be executed from its own directory tree so it can find
# data/ and lib/ beside itself; exec keeps the PID so the sandbox still tracks it.
exec /app/airclone/airclone "$@"
LAUNCHER
chmod +x "$CTX/airclone-launcher"
# /app/bin/airclone-cli. The console program stays beside the app under
# /app/airclone, where it finds Airclone as its sibling; this launcher gives it
# the name `flatpak run --command=airclone-cli` expects.
cat > "$CTX/airclone-cli-launcher" <<'LAUNCHER'
#!/bin/sh
exec /app/airclone/airclone-cli "$@"
LAUNCHER
chmod +x "$CTX/airclone-cli-launcher"
echo "  staged $(du -sh "$CTX" | cut -f1)"

say "Building"
# --force-clean so a previous half-build cannot contribute files, and a private
# state dir so this never collides with a user's own flatpak-builder cache.
flatpak-builder \
  --force-clean \
  --state-dir "$WORK/state" \
  --repo "$WORK/repo" \
  --user \
  "$WORK/build" \
  "$CTX/$APP_ID.yml"

say "Exporting a single-file bundle"
rm -f "$OUTPUT"
flatpak build-bundle "$WORK/repo" "$OUTPUT" "$APP_ID" \
  --runtime-repo=https://flathub.org/repo/flathub.flatpakrepo

say "Done"
ls -lh "$OUTPUT"
echo "Install with:  flatpak install --user $OUTPUT"
