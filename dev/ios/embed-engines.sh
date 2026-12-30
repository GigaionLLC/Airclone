#!/bin/sh
# Xcode build phase of the Runner target: puts the engine frameworks into the
# app. They are NOT linked - the app opens one of them with dlopen at start - so
# they are copied here rather than listed in the Frameworks phase.
# Built by dev/ios/build-librclone-ios.sh.
set -eu
case "$PLATFORM_NAME" in
  iphonesimulator) SRC="$SRCROOT/librclone/simulator" ;;
  *) SRC="$SRCROOT/librclone/device" ;;
esac
if [ ! -d "$SRC/RcloneEngine.framework" ]; then
  echo "error: no engine in $SRC - run dev/ios/build-librclone-ios.sh first" >&2
  exit 1
fi
DST="${TARGET_BUILD_DIR:?}/${FRAMEWORKS_FOLDER_PATH:?}"
mkdir -p "$DST"
# cp writes into an existing framework: a build before this one may have left it.
for fw in "$SRC"/RcloneEngine*.framework; do
  mkdir -p "$DST/$(basename "$fw")"
  cp -R "$fw/." "$DST/$(basename "$fw")/"
  # The same identity Xcode signs the app with. An unsigned archive has none:
  # the export signs what is in Frameworks.
  if [ "${CODE_SIGNING_ALLOWED:-NO}" != "NO" ] && [ -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]; then
    codesign --force --sign "$EXPANDED_CODE_SIGN_IDENTITY" "$DST/$(basename "$fw")"
  fi
done
# Into the archive's dSYMs folder.
if [ "$PLATFORM_NAME" = "iphoneos" ] && [ -d "$SRC/dSYMs" ] && [ -n "${DWARF_DSYM_FOLDER_PATH:-}" ]; then
  mkdir -p "$DWARF_DSYM_FOLDER_PATH"
  cp -R "$SRC"/dSYMs/*.dSYM "$DWARF_DSYM_FOLDER_PATH/"
fi
