# Android emulator scripts — setup, soak, check and TV probe

The scripts in [`dev/android/`](android/) run Airclone's published Android APK, or a local unpublished APK, on headless emulators on a Linux VM with KVM, no GPU and no desktop. They are for stability, functional and TV D-pad checks, not for building the app.

**When to read this:** you are about to run or change an Android emulator job, or you need the VM setup, the GPU mode, the local APK options or the results it writes.

## Scripts and jobs

| Script | What it does |
| :--- | :--- |
| [`android/emulator-vm-setup.sh`](android/emulator-vm-setup.sh) | Re-runnable VM setup: Ubuntu packages and JDK 17, command-line tools, platform-tools, pinned emulator and system images, and four AVDs: `airclone_phone` (API 36), `airclone_tab` (API 36 tablet), `airclone_tv` (API 36 TV) and `airclone_api26` (API 26). Downloads come from Ubuntu's archive, `dl.google.com` and the release host, with published checksums. Only `android-sdk-license` is accepted. |
| [`android/emulator-soak.sh`](android/emulator-soak.sh) | `emulator-soak.sh <avd> [gpu] <minutes> [--apk FILE --apk-sha256 HEX]` boots the AVD, installs the published v1.3.0 x86_64 APK after checking `SHA256SUMS` (or the local APK after checking `--apk-sha256`), and loops open/scroll/Add a remote/search/form+keyboard/back/Settings/look chooser/Transfers/home/reopen/rotate (TV uses D-pad/BACK only). Every 10 s it records emulator pid/exit, adb state, app pid, RSS, CPU, disk and tombstones. Fails on emulator exit, app crash, new tombstone, frozen adb, or black/identical screenshots. |
| [`android/emulator-check.sh`](android/emulator-check.sh) | `emulator-check.sh [avd] [gpu] [--apk FILE --apk-sha256 HEX]` functional check against local SFTP, FTP and WebDAV servers: add remotes, browse, upload/download with SHA-256 match, restart and reopen saved remotes. |
| [`android/tv-dpad-probe.sh`](android/tv-dpad-probe.sh) | `tv-dpad-probe.sh --emulator <avd> [gpu] [outdir] [--apk FILE --apk-sha256 HEX]` runs a D-pad-only filmstrip on the TV AVD. Every step must change the screen; each shot also checks the app pid, window focus and a valid PNG, and the crash buffer is checked at the end. Without `--emulator` it drives an already connected device or running emulator and does not install an APK. |
| [`android/emulator-vm-run.sh`](android/emulator-vm-run.sh) | `ANDROID_VM_HOST=<vm-host> ANDROID_VM_USER=<user> emulator-vm-run.sh <job> [args]` copies the scripts (and any local APK) to the VM, runs one detached job, brings the results back and **always powers the VM off** at the end, including on failure. |

The wrapper's jobs are `setup` (no args), `soak <avd> [gpu] <minutes>`, `check [avd] [gpu]` and `tv-probe [avd] [gpu]` (default `airclone_tv host`). Every job except `setup` also accepts `--apk FILE --apk-sha256 HEX`. `ANDROID_VM_OUT` chooses the local results directory; `ANDROID_VM_SSH_PORT`, `ANDROID_VM_REMOTE_DIR` and `ANDROID_VM_POLL` are optional. Never put real host addresses, user names or home folders in examples or committed files — use placeholders such as `<vm-host>` and `<user>`, and keep real values in the environment.

## Testing a local (unpublished) APK

`--apk FILE` and `--apk-sha256 HEX` are given together; either alone exits 2. The file must exist, the SHA-256 must be 64 hex digits and match the file byte for byte, or the script exits 2 **before an emulator starts**. Without the options nothing changes: the published release is fetched and checked against its `SHA256SUMS`.

A hand-started build can be signed with another key than the published APK, and Android refuses to install over a differently signed app. With `--apk` the three scripts uninstall the existing package on the test AVD first, say so in the output, and then install the local APK without `-r`. A failed install or a missing `dumpsys package` version is a failure, never a pass. The wrapper hashes the file locally too, copies it to `$HOME/<remote-dir>/apk/<run-id>.apk` on the VM and passes both options to the remote script, which hashes the copied file again.

Every run summary (`summary.txt`) records `apk_source` (`published`, `local` or `already-installed`), `apk_release`, `apk_path`, `apk_sha256`, `apk_version_name`, `apk_version_code` and `install_uninstalled_first`. The version fields are read from `dumpsys package com.gigaionllc.airclone` after the install (raw dump in `package-dump.txt`), so a result cannot be mistaken for another build. `tv-dpad-probe.sh` writes `summary.txt` too, including the frames count and result.

## GPU mode: `host` under Xvfb, never `swiftshader`

`host` is the default for every script. The scripts start `Xvfb`, set `LIBGL_ALWAYS_SOFTWARE=1` and use Mesa's `llvmpipe` software renderer, so they work on a VM with no GPU.

Do not use `swiftshader` for stability or soak runs on this VM. The SwiftShader emulator segfaults on the phone AVD when opening Add a remote (RenderThread segfault, emulator exit 139); the 5-minute improved soak reproduced it, while `host` passed full 30-minute runs on all four AVDs. Keep `swiftshader` only for deliberately proving the soak catches that fault.

## One emulator at a time, and the VM off afterwards

All scripts expect serial `emulator-5554`; the TV probe refuses to start if another `qemu-system` is already running. Run jobs **one at a time**, never in parallel: two emulators collide on adb/ports and make memory, CPU and disk numbers meaningless.

For a series of jobs on the VM, run it detached (`setsid nohup`) with a log and an exit-code file per job, and let a failed job not stop the rest. Do **not** use the wrapper for a series: it powers the VM off after each job. Use the wrapper for one job, or as the last job of a visit.

The VM is assumed to be running already; the wrapper does not start it. Always leave the VM off: the wrapper runs `sudo systemctl poweroff` over ssh and waits until ssh no longer answers. If you ran jobs directly, power it off with `sudo systemctl poweroff` over ssh and verify it is unreachable. Never use another power method.

## UI text and layout assumptions (1.3.0 and 1.3.1)

The scripts drive the app through its semantics text, so a layout change must be checked against both versions. These are the dependencies on the `origin/main..origin/release/v1.3.1` `app/lib` diff:

- **Closed side-bar sections.** 1.3.1 starts with `From Explorer` and `This PC`/the device section closed in Windows Style (`ExplorerNavTree.openAtFirst` keeps only pins and clouds open), and likewise closes them in macOS Style and the earlier Airclone look. The section headers stay visible, but children such as `Internal storage` are hidden until the section is opened. The scripts do not open or depend on rows inside those closed groups: `emulator-check.sh` taps `Download` (in Quick access/Locations, which stay open) and the remote tiles (Cloud, which stays open); `emulator-soak.sh` uses the top bar/`New` and `Transfers`, and home detection accepts the visible headers and home headings (`This phone`, `This tablet`, `This PC`, `This computer`, `This TV`, `Folders`, `Devices and drives`, `Add a remote`, `Cloud`) instead of relying on `Internal storage`. 1.3.1 also remembers opened rows in `SideTreeMemory`; `emulator-check.sh` uninstalls the app for a fresh state and the soak never toggles side-bar groups, so both versions start from the same visible rows.
- **Settings text and rows.** 1.3.1 renames `Restore tabs when Airclone starts` to `Continue where I left off` and adds `Show the open folder in the side bar` below it in Appearance. The scripts match neither restore-tabs label; they use `Appearance`/`APPEARANCE`, `Choose with pictures` and `Choose how Airclone looks`, which are unchanged. Touch scrolls to `Choose with pictures`; the TV focus search allows 8 DOWN presses for any new rows above it.
- **TV layout.** 1.3.1 does not change the TV rail, TV home groups or TV Settings order above `Choose with pictures`. `tv-dpad-probe.sh` steps stay `00-launch`, `01-focus-documents`, `02-focus-movies`, `03-focus-internal-storage`, `04-open-internal-storage`, `05-back-home`, `06-rail-this-tv`, `07-rail-download`, `08-open-download` (the last opens Download, not Transfers). The TV soak's Add a remote/Settings/look chooser/Transfers path is unchanged.
- **`Show the open folder` and cloud folders.** `showOpenFolder` defaults to false and the scripts never enable it; the new `cloudFoldersOpenForNowProvider` only affects folders the app opens by itself, and the scripts have no dependency on it.
- **Restored tabs.** The rename to `Continue where I left off` changes no default: phones and tablets still reopen the last tab. The scripts tolerate starting in a folder because Add a remote, Settings and Transfers are reachable from the folder view and back returns to a visible home header.

## Outputs, checks and a cold rebuild

`emulator-soak.sh` writes to `$SOAK_OUT` (default `$HOME/soak/<stamp>-<avd>-<gpu>`), `emulator-check.sh` to `$CHECK_OUT` and `tv-dpad-probe.sh` to its `[outdir]`; all write `summary.txt`, logs, data and screenshots. Exit 0 means the run passed. Call a mode **stable** only after a full 30-minute run; a shorter run is only a filter. Never weaken a check to get a pass — report a failure with its screenshot, UI dump and log.

A cold rebuild needs a Linux VM with KVM and `sudo`, network access to Ubuntu's archive, `dl.google.com` and the Airclone release host, and enough disk and RAM for the images and emulator (about 32 GB used and a peak emulator RSS above 6 GB in the tested runs). Run [`android/emulator-vm-setup.sh`](android/emulator-vm-setup.sh), check `emulator -accel-check`, then run the wrapper or a detached series. The scripts fetch rclone v1.76.1 and the v1.3.0 APK with SHA-256 checks at run time.

## Related

[dev hub](README.md) · [Android TV](android-tv.md) · [emulator-soak.sh](android/emulator-soak.sh) · [emulator-check.sh](android/emulator-check.sh) · [emulator-vm-run.sh](android/emulator-vm-run.sh) · [emulator-vm-setup.sh](android/emulator-vm-setup.sh) · [tv-dpad-probe.sh](android/tv-dpad-probe.sh)
