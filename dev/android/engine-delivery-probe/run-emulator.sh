#!/usr/bin/env bash
# Runs on a Linux emulator host from ~/engine-android: run-emulator.sh <avd> <label>
# Needs next to it: bt.jar local.apks release.apks helper.apk helper-other.apk
set -u
D=~/engine-android; S=~/android-sdk; export ANDROID_SDK_ROOT=$S ANDROID_HOME=$S
A=$S/platform-tools/adb; P=com.gigaionllc.engineprobe; H=$P.helper
AVD=$1; L=$D/log-$2.txt; : > $L
JAVA=$(command -v java || ls -d ~/jdk*/bin/java ~/*/jdk*/bin/java 2>/dev/null | head -1)
export JAVA_HOME=$(dirname "$(dirname "$(readlink -f "$JAVA")")")
BT() { "$JAVA" -jar $D/bt.jar "$@"; }
say() { echo "== $*" | tee -a $L; }
logs() { $A logcat -d -s EngineDeliveryProbe:I | grep -v '^---' | sed 's/^.*EngineDeliveryProbe: //' | cut -c1-260 | tee -a $L; $A logcat -c; }
launch() { $A shell am start -W -n $P/.ProbeActivity "$@" >/dev/null 2>&1; }
clean() { $A uninstall $P >/dev/null 2>&1; $A uninstall $H >/dev/null 2>&1; }

cd $D
Xvfb -displayfd 3 -screen 0 1920x2600x24 -nolisten tcp 3>$D/xvfb.display >$D/xvfb.log 2>&1 </dev/null &
XPID=$!
for i in $(seq 40); do [ -s $D/xvfb.display ] && break; sleep 0.5; done
DISPLAY=:$(tr -d '[:space:]' < $D/xvfb.display) LIBGL_ALWAYS_SOFTWARE=1 nohup $S/emulator/emulator -avd $AVD -port 5554 \
  -no-window -no-audio -no-boot-anim -no-snapshot -no-metrics -gpu host > $D/emulator-$2.log 2>&1 </dev/null &
EPID=$!
export ANDROID_SERIAL=emulator-5554
stop() { clean; $A emu kill >/dev/null 2>&1; for i in $(seq 40); do kill -0 $EPID 2>/dev/null || break; sleep 1; done; kill $XPID 2>/dev/null; }
trap stop EXIT
timeout 240 $A wait-for-device
for i in $(seq 120); do [ "$($A shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break; sleep 2; done
say "android $($A shell getprop ro.build.version.release | tr -d '\r') sdk $($A shell getprop ro.build.version.sdk | tr -d '\r')"
$A shell getconf PAGE_SIZE | tee -a $L
sleep 10; clean; $A logcat -c

say "A local-testing: bundletool emulated on-demand module"
BT install-apks --apks=$D/local.apks --adb=$A 2>&1 | tail -3 | tee -a $L
launch; sleep 40; logs
say "A2 relaunch"
$A shell am force-stop $P; launch; sleep 30; logs
clean

say "B real split install: base first"
BT install-apks --apks=$D/release.apks --adb=$A 2>&1 | tail -3 | tee -a $L
$A shell pm path $P | tee -a $L
BT get-device-spec --adb=$A --output=$D/spec-$2.json --overwrite >/dev/null 2>&1
rm -rf $D/ex-$2; BT extract-apks --apks=$D/release.apks --device-spec=$D/spec-$2.json --modules=engine1735 --output-dir=$D/ex-$2 2>&1 | tail -3 | tee -a $L
ENGINE=$(ls $D/ex-$2/engine1735*.apk 2>/dev/null)
echo "engine splits: $(echo $ENGINE | xargs -n1 basename | tr '\n' ' ')" | tee -a $L
launch --ez hold true; sleep 25; logs
PID=$($A shell pidof $P | tr -d '\r')
say "B add the module while the app and its own engine run (pid $PID)"
$A install-multiple -r -p $P --dont-kill $ENGINE 2>&1 | tee -a $L
sleep 15; echo "app pid after: $($A shell pidof $P | tr -d '\r')" | tee -a $L; logs
$A shell pm path $P | tee -a $L
say "B restart the app, module installed"
$A shell am force-stop $P; launch; sleep 30; logs

say "C helper APK, same key (app restarted)"
$A install $D/helper.apk 2>&1 | tail -1 | tee -a $L
$A shell am force-stop $P; launch; sleep 30; logs
say "C helper removed"
$A uninstall $H | tee -a $L
$A shell am force-stop $P; launch; sleep 20; logs
say "C helper APK signed with another key"
$A install $D/helper-other.apk 2>&1 | tail -1 | tee -a $L
$A shell am force-stop $P; launch; sleep 20; logs
say "denials"
$A logcat -d -b all 2>/dev/null | grep -i 'avc: *denied' | grep -i 'engineprobe\|rclone' | head -5 | cut -c1-300 | tee -a $L
say done
