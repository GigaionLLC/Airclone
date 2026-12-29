# Android engine delivery probe

An isolated Java Android app tests two candidate places for an older rclone:
an on-demand Play feature and a separately installed, same-signed engine APK.
It never uses production signing or cloud credentials. The probe is not wired
into Airclone's release or F-Droid build.

Place an Android x86_64 rclone executable at both of these paths (the script
below takes an existing Airclone x86_64 APK), under the ignored `jniLibs`
directories:

```sh
dev/android/engine-delivery-probe/seed-from-apk.sh /path/to/airclone-android-x86_64.apk
```

To test the requested older engine instead, clone the public rclone
`v1.73.5` tag into `build/engine-android-rclone`, install NDK 28.2.13676358
under `build/engine-android-sdk`, run `build-rclone-1735.sh x86_64` under the
shared build lock and 9 GB memory cap, then copy its output to the two ignored
`jniLibs/x86_64/librclone_v1735.so` paths. The script also accepts `all` for
Airclone's 32-bit and ARM64 ABIs. It sets `fs.Version=v1.73.5` at link time,
matching Airclone's release build, so `core/version` will not say `-DEV`.

Build with JDK 17, Android SDK platform 36 and build-tools, Gradle 8.14.3,
and Android Gradle Plugin 8.11.1. From this directory:

```sh
gradle --offline :base:bundleDebug :helper:assembleDebug
java -jar /path/to/bundletool.jar build-apks --bundle=base/build/outputs/bundle/debug/base-debug.aab \
  --output=build/probe.apks --local-testing
java -jar /path/to/bundletool.jar install-apks --apks=build/probe.apks
adb install helper/build/outputs/apk/debug/helper-debug.apk
adb shell am start -n com.gigaionllc.engineprobe/.ProbeActivity
adb logcat -d -s EngineDeliveryProbe:I
```

For the negative signature test, sign only the helper APK with another debug
keystore, install it, and confirm `helper-signature-match=false`. Run on API 36
and API 26; inspect `split-nativeLibraryDir`, `helper-nativeLibraryDir`,
`*-exec-error`, and `*-core-version` in logcat. Native executable size is
measured on the built AAB, split APKs, and helper APK, not inferred from source.
