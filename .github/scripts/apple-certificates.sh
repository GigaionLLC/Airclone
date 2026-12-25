#!/usr/bin/env bash
# Apple's own certificates that stand between ours and its root, put into the
# system keychain of a CI Mac.
#
# GitHub's Macs have them. A fresh Mac (our own runner, a new one for each job)
# has not, and then codesign stops with "unable to build chain to self-signed
# root" and errSecInternalComponent. In the keychain of the job they are not
# enough: `security find-identity -v` calls our certificate valid then, and
# codesign still fails (tried 2026-12-24 with all three kinds of signature).
#
# They are public files, checked against the SHA-256 below. Only for a CI Mac:
# this changes the system keychain.
set -euo pipefail
[ "${CI:-}" = true ] || { echo "only for CI" >&2; exit 1; }

dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
while read -r name sha; do
  curl -fsS --proto '=https' --retry 5 --max-time 60 -o "$dir/$name.cer" \
    "https://www.apple.com/certificateauthority/$name.cer"
  echo "$sha  $dir/$name.cer" | shasum -a 256 -c - > /dev/null
  if out="$(sudo -n security add-certificates -k /Library/Keychains/System.keychain "$dir/$name.cer" 2>&1)"; then
    echo "$name: added"
  elif [[ "$out" == *"already"* ]]; then
    echo "$name: was there"
  else
    echo "::error::$name could not be added: $out"
    exit 1
  fi
done <<'CERTS'
DeveloperIDG2CA f16cd3c54c7f83cea4bf1a3e6a0819c8aaa8e4a1528fd144715f350643d2df3a
DeveloperIDCA 7afc9d01a62f03a2de9637936d4afe68090d2de18d03f29c88cfb0b1ba63587f
AppleWWDRCAG3 dcf21878c77f4198e4b4614f03d696d89c66c66008d4244e1b99161aac91601f
CERTS
