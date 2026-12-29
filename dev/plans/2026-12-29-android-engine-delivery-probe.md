# Android older-engine delivery proof

Status: in progress. Branch `lane/engine-android` from `origin/release/v1.5.0`.
Resume from the first unchecked item. Keep binaries and SDK output under ignored `build/`.

- [~] Build the isolated Play feature and helper APK probe under `dev/android/engine-delivery-probe/`; use a known executable first, then the v1.73.5 tag build.
- [ ] After `.work/android-scan/task/REPORT-details.md` exists, run the probe through bundletool local testing on Android 16 and 8.0; stop the VM when done.
- [ ] Measure base/split/helper sizes and Play library cost. Check which library directory is executable and compare signatures, including a different-key helper.
- [ ] Build rclone v1.73.5 for x86_64, arm64 and armeabi-v7a with NDK 28.2.13676358 and Go; inspect 16 KB alignment and run what the emulator supports.
- [ ] Check scheduled-work and transfer restart semantics in existing app code, then write the short result and changelog entry.

No production runtime, release, signing, or store upload changes are part of this probe. The probe's debug key proves only the security mechanism; it is not production signing evidence.
