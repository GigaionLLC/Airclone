# Android emulator scripts — setup, soak, check and TV probe

The scripts in [`dev/android/`](android/) run Airclone's published Android APK on headless emulators on a Linux VM with KVM, no GPU and no desktop. They are for stability, functional and TV D-pad checks, not for building the app.

**When to read this:** you are about to run or change an Android emulator job, or you need the VM setup, the GPU mode or the results it writes.

## Scripts and jobs

| Script | What it does |
| :--- | :--- |
| [`android/emulator-vm-setup.sh`](android/emulator-vm-setup.sh) | Re-runnable VM setup: Ubuntu packages and JDK 17, command-line tools, platform-tools, pinned emulator and system images, and four AVDs: `airclone_phone` (API 36), `airclone_tab` (API 36 tablet), `airclone_tv` (API 36 TV) and `airclone_api26` (API 26). Downloads come from Ubuntu's archive, `dl.google.com` and the release host, with published checksums. Only `android-sdk-license` is accepted. |
| [`android/emulator-soak.sh`](android/emulator-soak.sh) | `emulator-soak.sh <avd> [gpu] <minutes>` boots the AVD, installs the published v1.3.0 x86_64 APK after checking `SHA256SUMS`, and loops open/scroll/Add a remote/search/form+keyboard/back/Settings/look chooser/Transfers/home/reopen/rotate (TV uses D-pad/BACK only). Every 10 s it records emulator pid/exit, adb state, app pid, RSS, CPU, disk and tombstones. Fails on emulator exit, app crash, new tombstone, frozen adb, or black/identical screenshots. |
| [`android/emulator-check.sh`](android/emulator-check.sh) | `emulator-check.sh [avd] [gpu]` functional check against local SFTP, FTP and WebDAV servers: add remotes, browse, upload/download with SHA-256 match, restart and reopen saved remotes. |
| [`android/tv-dpad-probe.sh`](android/tv-dpad-probe.sh) | `tv-dpad-probe.sh --emulator <avd> [gpu] [outdir]` runs a D-pad-only filmstrip on the TV AVD. Every step must change the screen; each shot also checks the app pid, window focus and a valid PNG, and the crash buffer is checked at the end. Without `--emulator` it drives an already connected device or running emulator. |
| [`android/emulator-vm-run.sh`](android/emulator-vm-run.sh) | `ANDROID_VM_HOST=<vm-host> ANDROID_VM_USER=<user> emulator-vm-run.sh <job> [args]` copies the scripts to the VM, runs one detached job, brings the results back and **always powers the VM off** at the end, including on failure. |

The wrapper's jobs are `setup` (no args), `soak <avd> [gpu] <minutes>`, `check [avd] [gpu]` and `tv-probe [avd] [gpu]` (default `airclone_tv host`). `ANDROID_VM_OUT` chooses the local results directory; `ANDROID_VM_SSH_PORT`, `ANDROID_VM_REMOTE_DIR` and `ANDROID_VM_POLL` are optional. Never put real host addresses, user names or home folders in examples or committed files — use placeholders such as `<vm-host>` and `<user>`, and keep real values in the environment.

## GPU mode: `host` under Xvfb, never `swiftshader`

`host` is the default for every script. The scripts start `Xvfb`, set `LIBGL_ALWAYS_SOFTWARE=1` and use Mesa's `llvmpipe` software renderer, so they work on a VM with no GPU.

Do not use `swiftshader` for stability or soak runs on this VM. The SwiftShader emulator segfaults on the phone AVD when opening Add a remote (RenderThread segfault, emulator exit 139); the 5-minute improved soak reproduced it, while `host` passed full 30-minute runs on all four AVDs. Keep `swiftshader` only for deliberately proving the soak catches that fault.

## One emulator at a time, and the VM off afterwards

All scripts expect serial `emulator-5554`; the TV probe refuses to start if another `qemu-system` is already running. Run jobs **one at a time**, never in parallel: two emulators collide on adb/ports and make memory, CPU and disk numbers meaningless.

For a series of jobs on the VM, run it detached (`setsid nohup`) with a log and an exit-code file per job, and let a failed job not stop the rest. Do **not** use the wrapper for a series: it powers the VM off after each job. Use the wrapper for one job, or as the last job of a visit.

The VM is assumed to be running already; the wrapper does not start it. Always leave the VM off: the wrapper runs `sudo systemctl poweroff` over ssh and waits until ssh no longer answers. If you ran jobs directly, power it off with `sudo systemctl poweroff` over ssh and verify it is unreachable. Never use another power method.

## Outputs, checks and a cold rebuild

`emulator-soak.sh` writes to `$SOAK_OUT` (default `$HOME/soak/<stamp>-<avd>-<gpu>`) and `emulator-check.sh` to `$CHECK_OUT`; both write `summary.txt`, logs, monitor/steps data and screenshots. Exit 0 means the run passed. Call a mode **stable** only after a full 30-minute run; a shorter run is only a filter. Never weaken a check to get a pass — report a failure with its screenshot, UI dump and log.

A cold rebuild needs a Linux VM with KVM and `sudo`, network access to Ubuntu's archive, `dl.google.com` and the Airclone release host, and enough disk and RAM for the images and emulator (about 32 GB used and a peak emulator RSS above 6 GB in the tested runs). Run [`android/emulator-vm-setup.sh`](android/emulator-vm-setup.sh), check `emulator -accel-check`, then run the wrapper or a detached series. The scripts fetch rclone v1.76.1 and the v1.3.0 APK with SHA-256 checks at run time.

## Related

[dev hub](README.md) · [Android TV](android-tv.md) · [emulator-soak.sh](android/emulator-soak.sh) · [emulator-check.sh](android/emulator-check.sh) · [emulator-vm-run.sh](android/emulator-vm-run.sh) · [emulator-vm-setup.sh](android/emulator-vm-setup.sh) · [tv-dpad-probe.sh](android/tv-dpad-probe.sh)
