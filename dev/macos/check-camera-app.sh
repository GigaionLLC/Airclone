#!/bin/bash
# What a built Airclone.app (Mac) or Runner.app (iPhone) asks the system for:
# the camera, and neither the microphone nor the photo library.
#
#   bash dev/macos/check-camera-app.sh path/to/Built.app
set -euo pipefail
app="${1:?the built .app}"
if [ -f "$app/Contents/Info.plist" ]; then mac=1; plist="$app/Contents/Info.plist"; else mac=0; plist="$app/Info.plist"; fi
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
fail() { echo "::error::$1"; exit 1; }

plutil -convert xml1 -o "$tmp/plist" "$plist"
echo "usage texts: $(grep -oE 'NS[A-Za-z]+UsageDescription' "$tmp/plist" | tr '\n' ' ')"
grep -q NSCameraUsageDescription "$tmp/plist" || fail "no usage text for the camera"
# 1.4.2 had neither.
if grep -E 'NSMicrophoneUsageDescription|NSPhotoLibrary[A-Za-z]*UsageDescription' "$tmp/plist"; then
  fail "a usage text for the microphone or the photo library"
fi

# The camera plugin, wherever it was linked: a framework of its own, or the app.
# A video player may name sound tracks, so AVMediaTypeAudio is looked for in the
# camera's own binary only.
recording='AVCaptureAudio|AVAudioRecorder|[Rr]ecordPermission'
camera_code=0
while IFS= read -r -d '' file; do
  case "$(basename "$file")" in
    camera*) what="$recording|AVMediaTypeAudio" ;;
    Airclone | Runner | *.debug.dylib) what="$recording" ;;
    *) continue ;;
  esac
  case "$(file -b "$file")" in *Mach-O*) ;; *) continue ;; esac
  { nm -u "$file" || true; strings -a "$file"; } > "$tmp/names"
  if grep -q AVCaptureSession "$tmp/names"; then camera_code=1; fi
  echo "read ${file#"$app"/}"
  if grep -E "$what" "$tmp/names" | head -5 | grep .; then
    fail "microphone API in ${file#"$app"/}"
  fi
done < <(find "$app" -type f -print0)
# Or a search that read the wrong files would pass.
[ "$camera_code" = 1 ] || fail "no camera code in any binary that was read"

if [ "$mac" = 1 ]; then
  codesign -d --entitlements - --xml "$app" 2>/dev/null > "$tmp/signed"
  plutil -convert xml1 -o "$tmp/entitlements" "$tmp/signed"
  grep -A1 'com.apple.security.device.camera<' "$tmp/entitlements" | grep -q '<true/>' \
    || fail "the camera entitlement is missing"
  if grep -E 'com\.apple\.security\.device\.(audio-input|microphone)' "$tmp/entitlements"; then
    fail "an entitlement for sound input"
  fi
  echo "entitlements: camera yes, sound input no"
fi
echo "camera only: ok"
