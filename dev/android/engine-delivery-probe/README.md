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
gradle --offline :base:bundleDebug :base:bundleRelease :baseline:assembleRelease :helper:assembleRelease
java -jar /path/to/bundletool.jar build-apks --bundle=base/build/outputs/bundle/debug/base-debug.aab \
  --output=build/probe.apks --local-testing
java -jar /path/to/bundletool.jar install-apks --apks=build/probe.apks
adb install helper/build/outputs/apk/release/helper-x86_64-release.apk
adb shell am start -n com.gigaionllc.engineprobe/.ProbeActivity
adb logcat -d -s EngineDeliveryProbe:I
```

For the negative signature test, sign only the helper APK with another debug
keystore, install it, and confirm `helper-signature-match=false`. Run on API 36
and API 26; inspect `split-nativeLibraryDir`, `helper-nativeLibraryDir`,
`*-exec-error`, and `*-core-version` in logcat. Native executable size is
measured on the built AAB, split APKs, and helper APK, not inferred from source.

## Sizes

Release builds are shrunk and signed with the debug key. `baseline` is the same
app shape without the Play library, so `bundletool get-size total` of the base
module minus the baseline APK is what the library and the probe code cost.
Measured 2026-12-29 with rclone v1.73.5 built from its tag (NDK 28.2.13676358,
Go 1.27.2): engine module download 24.9 MB (arm64-v8a), 26.1 MB (armeabi-v7a),
34.6 MB (x86_64); library plus probe code about 76 KB.

`com.google.android.play:feature-delivery:2.1.0` is under the Play Core SDK
terms, not a free licence, so it must not reach the F-Droid build.

## Emulator results (2026-12-29, x86_64, Android 16 and 8.0)

The base also needs an engine as `jniLibs/<abi>/librclone.so` for all three ABIs
(a bundle refuses modules with different ABI sets). `run-emulator.sh` repeats the
run.

- `--local-testing` puts the module's binary in the app's private files; starting
  it fails with `Permission denied`. It does not stand for a Play install.
- A real split install (`adb install-multiple -r -p`) puts it in the app's
  library folder and it runs (`core/version` 1.73.5).
- With `--dont-kill` the running app and its engine survive. The library folder
  changes: on 8.0 the old path is gone at once, on 16 it was still there two
  minutes later. Ask for `nativeLibraryDir` again after installing a module.
- A same-key helper APK runs; one signed with another key is refused.

Not covered: delivery by Google Play itself, ARM devices, 16 KB pages, TV.
