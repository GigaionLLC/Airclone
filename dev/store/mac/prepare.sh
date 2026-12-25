#!/usr/bin/env bash
# Makes a throwaway CI Mac ready for pictures, and prints what it can do:
#
#   bash prepare.sh OUT WIDTH HEIGHT     the display to have, in points, at 2x
#
# Leaves OUT/env.sh behind for shots.sh (which display, where the tools are).
# It writes to the privacy database of the machine: only ever on a CI Mac.
set -uo pipefail
[ -n "${CI:-}" ] || { echo "only on a CI Mac" >&2; exit 2; }
here="$(cd "$(dirname "$0")" && pwd)"
out="$1"; W="$2"; H="$3"; id=""
mkdir -p "$out"; out="$(cd "$out" && pwd)"
tools="$RUNNER_TEMP/tools"; mkdir -p "$tools"

echo "== the machine"
sw_vers -productVersion; uname -m; csrutil status; echo "user $(id -un), session $(launchctl managername)"
sudo -n true && echo "sudo works" || echo "NO sudo"
p=$$; while [ "${p:-1}" -gt 1 ]; do ps -o pid=,ppid=,comm= -p "$p"; p="$(ps -o ppid= -p "$p" | tr -d ' ')"; done

echo "== the tools"
xcrun clang -fobjc-arc -framework Foundation -framework CoreGraphics "$here/vdisplay.m" -o "$tools/vdisplay" || echo "::warning::vdisplay did not build"
xcrun swiftc -O "$here/screen.swift" -o "$tools/screen" 2>&1 | grep -E "error" || true
if ! command -v cliclick >/dev/null; then
  HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 brew install cliclick >"$tools/brew.log" 2>&1 || tail -5 "$tools/brew.log"
fi
command -v cliclick || echo "::warning::no cliclick"
codesign -s - -f "$tools/screen" "$tools/vdisplay" 2>/dev/null

echo "== permissions"
# Only a Mac whose System Integrity Protection is off takes these, as GitHub's own
# are. Our Mac CI has it on: there nothing may take a picture or click, so the
# pictures are made on a GitHub Mac (the input "runner" of the workflow).
if csrutil status | grep -q enabled; then
  echo "::error::this Mac does not allow pictures and clicks; use runner=macos-26"
  exit 1
fi
# Whoever is asked for: the tool itself, or the program that started it all.
me="$(ps -axo comm= | grep -E "Runner.Listener|Runner.Worker|runsvc|hosted-compute-agent|/node$" | sort -u)"
rows() { sudo sqlite3 "$1" "SELECT service,client,client_type,auth_value FROM access;" 2>&1; }
sys="/Library/Application Support/com.apple.TCC/TCC.db"
usr="$HOME/Library/Application Support/com.apple.TCC/TCC.db"
echo "-- before (system)"; rows "$sys"; echo "-- before (user)"; rows "$usr"
grant() { # db service client
  sudo sqlite3 "$1" "INSERT OR REPLACE INTO access (service,client,client_type,auth_value,auth_reason,auth_version,indirect_object_identifier,flags) VALUES ('$2','$3',1,2,4,1,'UNUSED',0);" 2>&1 | grep -v "attempt to write" | head -1
}
cc="$(command -v cliclick || echo /opt/homebrew/bin/cliclick)"
printf '%s\n' "$me" /bin/bash /bin/sh /bin/zsh /usr/bin/osascript /usr/sbin/screencapture /usr/bin/sudo /usr/bin/defaults /bin/cp \
  /bin/launchctl /usr/libexec/sshd-keygen-wrapper /usr/sbin/sshd /usr/libexec/sshd-session "$cc" "$(readlink -f "$cc" 2>/dev/null)" "$tools/screen" | sort -u | grep '^/' >"$tools/clients"
allow() { while read -r c; do
  for s in kTCCServiceAccessibility kTCCServicePostEvent kTCCServiceScreenCapture kTCCServiceSystemPolicyAllFiles; do grant "$sys" "$s" "$c"; done
  grant "$usr" kTCCServiceSystemPolicyAppData "$c"
done <"$tools/clients"
sudo killall tccd 2>/dev/null; sleep 2; }
# Now and then the machine does not take note of it at once. Without it a run makes nothing.
for try in 1 2 3 4 5 6; do
  allow
  rm -f /tmp/may.png; screencapture -x /tmp/may.png 2>/dev/null
  [ -s /tmp/may.png ] && ! cliclick p 2>&1 | grep -q "not enabled" && { echo "pictures and clicks are allowed (try $try)"; break; }
  [ "$try" -lt 6 ] || { echo "::error::this Mac allows no pictures or no clicks; start the run again"; exit 1; }
  sleep $((try * 5))
done
echo "granted to:"; cat "$tools/clients"

echo "== the displays"
"$tools/screen" displays
nohup "$tools/vdisplay" "$W" "$H" >"$tools/vdisplay.log" 2>&1 &
disown
sleep 4; cat "$tools/vdisplay.log"
id="$(sed -n 's/^display //p' "$tools/vdisplay.log")"
if [ -n "$id" ]; then
  "$tools/screen" mode "$id" "$W" "$H" 2; sleep 2
  "$tools/screen" main "$id"; sleep 3
  "$tools/screen" displays
fi

echo "== a first picture (it may bring up a question of the system)"
screencapture -x "$out/00-warmup.png"; sips -g pixelWidth -g pixelHeight "$out/00-warmup.png" 2>/dev/null | tail -2
cliclick p 2>&1; cliclick "m:$((W / 2)),$((H / 2))" 2>&1; cliclick p 2>&1
sleep 2
"$tools/screen" windows
log show --last 1m --style compact --predicate 'subsystem == "com.apple.TCC" AND eventMessage CONTAINS "AUTHREQ_"' 2>/dev/null | cut -c1-260 | tail -15

[ -n "$id" ] || { # no Retina display: the own one, as large as it goes
  d="$("$tools/screen" displays | sed -n 's/^display \([0-9]*\) main=1.*/\1/p')"
  "$tools/screen" mode "$d" 1920 1080 1; W=1920 H=1080; sleep 3
  "$tools/screen" displays
}
cat >"$out/env.sh" <<END
TOOLS="$tools"
SCREEN_W=$W SCREEN_H=$H
VDISPLAY="$id"
END
