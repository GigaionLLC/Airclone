# Google Play tablet screenshots

`shots.sh` runs on the emulator host after the tablet AVD is available. It uses
[the emulator check harness](../../android/emulator-check.sh) with the local APK
support from `da9023b7` and its installed-job hook. The harness starts
`airclone_tab` under Xvfb with `-gpu host` in a read-only AVD session. It stops
its emulator and Xvfb when the job ends. The host stays up.

Use the API 36 Google APIs x86_64 AVD with `adb root` and Android user 0. Supply
the verified 1.3.1 x86_64 APK, a checkout of the `store-demo-kit` branch, rclone,
and Python with Pillow. Keep the AVD free for the full run and outside
07:00–08:00 UTC.

```bash
bash dev/store/play/shots.sh --apk /path/to/airclone-android-x86_64.apk \
  --kit /path/to/store-demo-kit --rclone /path/to/rclone --out /path/to/new-output
```

`--dry-run` verifies the APK, prints the device and caption plan, and writes
the scene preferences without invoking adb, the emulator, or the demo servers.
Set `PLAY_PYTHON` to the Python executable that has Pillow if needed.

The kit supplies invented SFTP and WebDAV connections. The servers listen on
host loopback, and the guest reaches that address through `10.0.2.2`. The
script gives each run its own demo files and starts each scene with fresh app
data. The release build reads `files/rclone.conf` and the legacy Flutter XML
preferences in `shared_prefs`, installed as the app's UID with its SELinux
label. The app's file import can add the connections. The emulator fixtures
also seed the layout, theme and open tabs so each scene starts independently.
The folded navigation sections come from the release's own defaults.

Each device has a native capture at its own display size and density: 2080x1172
at 240 for 10-inch and 1560x880 at 180 for 7-inch (the same layout in dp). The
script reproduces 01, 02, 03, 05 and 06 with the
[existing captions](../../../docs/store/play/store-ready/MANIFEST.md).
The old Linux Style scene still shows the same sidebar groups in the release
code. Use `--include-linux` to make an extra comparison candidate for 04.
For 05, the app copies Music and Films through its own Copy and Paste actions
against the local demo servers.

Raw images are saved under `raw/tablet-{10,7}in/` and
[frame.py](../frame.py) writes `store-ready/tablet-{10,7}in/` in the run output.
Review both sizes at full resolution, then copy the accepted framed files to
the listing. Confirm the 9:30 status bar, closed sidebar sections, selected
folders and active transfer before accepting the images.
