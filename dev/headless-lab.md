# Headless lab: the real desktop app in a container

[`tool/headless/`](../tool/headless/run.sh) builds the Linux release app from any checkout and runs it
on a virtual display with sample data. A script clicks and types like a person, saves numbered
pictures, and checks the files on disk. It needs only Docker: no desktop, no installed Flutter, and
nothing of yours. Several runs can go at the same time. While somebody works on the PC, put `LAB_CPUS=3` in
front of a command: its containers then use no more than that many processors. Every container that builds or runs
the app has a memory cap too: 12g for a build and 6g for a run. `LAB_MEMORY` overrides that cap for a command
(for example `LAB_CPUS=6 LAB_MEMORY=6g ./readme.sh readme`).

**When to use it:** to see a change on screen, to repeat a bug, or to check a whole flow (copy, name
conflict, rename, delete) when nobody is at a desktop. For logic, `flutter test` is faster.

## Use it

From Git Bash on Windows (Docker Desktop, Linux containers) or a shell on Linux:

```bash
cd tool/headless
./build.sh ../..                                   # this checkout, as the build "main"
./run.sh 1400x900 --script scripts/files.sh        # replay; pictures in out/<name>/
```

By hand, to find the points to click:

```bash
./run.sh 1400x900 --name try --dark                # stays up
./act.sh try double 653 533                        # one command at a time
./act.sh try shot work                             # out/try/01-work.png
./act.sh try stop
```

| Command | What to know |
| :--- | :--- |
| `build.sh CHECKOUT [NAME] [--from OTHER]` | Every NAME is a build of its own. `--from` starts a new one as a copy, which saves the native compile. |
| `run.sh WxH [options]` | `--build`, `--light`/`--dark`, `--layout explorer\|mac\|linux\|airclone`, `--text-scale 1.5` (the desktop's text size), `--ui-scale 1.25` (our own Interface size), `--pref KEY=JSON`, `--sample VOLUME`, `--script FILE`, `--keep`. Run it bare for all of them. |
| `readme.sh BUILD` | Takes the pictures of the README again; see below. |
| `act.sh RUN COMMAND` | `act.sh RUN help` lists the commands. `act.sh list` shows what is running. |

A point is a pixel of the app window, the same as in its picture. Every `act.sh` command that worked
is added to `out/<name>/recorded.sh`, which `run.sh --script` replays.

## Scripts

A script is bash with the `act.sh` commands as functions; [`scripts/files.sh`](../tool/headless/scripts/files.sh)
is the example. It stops at the first command that fails, saves a picture of that moment, and `run.sh`
exits with an error. `out/<name>/` then holds the pictures, `contact-sheet.png`, `log.txt`, the app's
own output in `app.log`, and the script.

- `shot` waits until the app is still: nothing moves, and the app and its engine have no work. It
  cannot know that an answer is on its way when nothing on screen says so. After a copy, use
  `expect-same` or `expect-file` first, then `wait 2`: the list follows the disk up to a second later.
- A click goes to a point, not to a button. A layout change moves the points; look at the contact
  sheet when a script starts to fail.

## The pictures of the README

[`readme.sh`](../tool/headless/readme.sh) takes all of them again, straight into
[`docs/screenshots/`](../docs/screenshots). It takes about four minutes. Look at every picture before
you commit it: the script knows that a run worked, not that it looks good.

```bash
cd tool/headless
./build.sh ../.. readme              # the version to show
./readme.sh readme                   # or, for a few: --only linux, --only dark, --only transfers
```

`--linux BUILD` takes the Linux Style pictures from another build, `--out DIR` saves them elsewhere.
If somebody else is using another version of the lab on this PC, run both commands with
`LAB_IMAGE=airclone-headless-readme` in front, which gives you an image of your own.

| File, each as `-light.png` and `-dark.png`, 1280x800 | Shows |
| :--- | :--- |
| `style-windows`, `style-macos`, `style-linux` | The same folder in each style |
| `two-folders` | Two folders side by side, in Windows Style |
| `transfers` | A copy that is running, with the list of transfers open, in macOS Style |
| `quick-connect`, `conflict-guard`, `sync-dry-run`, `thumbnails-grid`: only light, without `-light` | For the guide |

- **Everything in them is made up.** [`readme/sample.py`](../tool/headless/readme/sample.py) draws the
  photos and makes the files; [`readme/setup.sh`](../tool/headless/readme/setup.sh) makes the seven
  clouds. "Home server" (SFTP) and "Photo archive" (S3) really answer, from inside the container. The
  other five have invented sign-ins and are only there to be seen in the list: do not open them in a picture.
- **The app opens at the right folder by itself,** through its own stored settings (`window_tabs_v1`,
  `view_memory_v1`, `explorer_view_v1`). Linux Style does not do that yet and goes there by typing the
  path; once it does, `readme/still-linux.sh` can go. The pictures of every step stay in `out/readme/`.
- **To add one,** add a `picture` line to `readme.sh`, and a script in `readme/` if it has to do something.
  The last picture a script takes is the one that is saved, with 256 colors to keep it small. Above
  250 KB `readme.sh` fails.
- The Linux lab maps the Segoe UI font requests to Open Sans for the Windows Style pictures.
  The image installs its fontconfig file with mode 644 so the `lab` user can read it on
  builds from restrictive checkouts. Run `fc-match 'Segoe UI'` as `lab` to verify the alias.
- The free space shown is that of the Docker disk, so it differs a little each time.

## Web UI and website pictures

For the Web UI, run the matching Airclone build with `--webui` on loopback
with demo credentials and files. Use
[`capture-screenshots.py`](webui/capture-screenshots.py) with `--only desktop` for
the wide guide picture. Set `--chrome` or `AIRCLONE_CHROME` for a different
Chromium executable, `--prefs` for the browser's initial settings, and
`--settle` if remote thumbnails need longer to finish drawing. The script
resizes each picture to the guide's dimensions.

For the browser-and-phone picture, capture the desktop and phone in each
theme. Save the raw PNGs in `light/` and `dark/` under one capture directory,
then run [`compose-any-browser.py`](webui/compose-any-browser.py) with the
capture directory and a separate output directory. The frames use a demo
address and the picture has a transparent background.

After reviewing the originals, run `node website/tools/pictures.mjs` with
FFmpeg for the guide's WebP copies. For the home page, run
`python website/tools/home-pictures.py style-windows two-folders any-browser`
with Pillow. The home-page script accepts `--source` and `--out` for staging
candidates before copying them into the website. See the [1.3.1 picture refresh](plans/screenshots-1.3.1.md).

## What is in it

- **Remotes:** Work (many kinds of file, 5,000 files in one folder, odd and very long names, media),
  Backup (already has a `Report 2.txt`), Photos, Slow (two seconds for each request, 64 KB/s),
  Read only (writing is refused) and Failing (wrong password). The last three are `rclone serve`
  inside the container. Paths in a script start at the sample home: `remotes/work/Documents`.
- **Versions:** Ubuntu 24.04, Flutter 3.47.0 checked by commit, and the rclone that `release.yml` pins.
  When CI moves to another Flutter, change both `flutter_` lines in the
  [`Dockerfile`](../tool/headless/Dockerfile).
- **Isolation:** a run has no network but its own loopback, and mounts only its output folder and the
  lab's own volumes. A build reads `app/` and `packages/` of the checkout, read only, and has network
  for packages. The rest of the checkout, where secrets can be, is not mounted.

## Startup timing

Use a profile build with the same instrumentation on both revisions. A run
pairs a fresh container and home with a second launch in the same container.
It seeds a saved local folder and both a bundled and a managed rclone. This
does not clear the host's filesystem cache.

```sh
LAB_CPUS=6 LAB_IMAGE=airclone-headless-startup LAB_BUILD_MODE=profile \
  tool/headless/build.sh . startup-base
LAB_CPUS=6 LAB_IMAGE=airclone-headless-startup \
  tool/headless/startup.sh startup-base 10 > startup-base.log
```

Each line gives the pair, cold or warm, and a monotonic microsecond timestamp
for a startup milestone. Subtract the run's `main` timestamp. `content frame`
is the first frame that was built with Home or with rows of the open folder in
it, `content shown` is when that frame was on the screen. `frame N` gives the
time to build and to draw each of the first 20 frames. Compare median and worst
values separately for cold and warm, and count the `rclone` start marks per run.
Release builds do not emit the marks.

The lab draws without a GPU. The first frame with something new in it can take
2 to 4 seconds, all of it drawing, while the shaders are made. They are kept for
later launches in the same container.

To inspect a warm launch, set `LAB_STARTUP_CAPTURE` to an output folder.
The lab captures the window 250, 500 and 900 ms after Dart enters `main()`, or
at the times in `LAB_STARTUP_TIMES`. It launches once more in between, so that
the pictures do not wait for shaders.
Set `LAB_STARTUP_LAYOUT` to `explorer`, `mac`, `linux` or `airclone` and
`LAB_STARTUP_SIZE` to a window size such as `390x800` for the phone layout.
Keep capture off when comparing timings.

## Time and space

Measured 2026-12-22 on a 20-thread PC with Docker Desktop.

| Step | Time |
| :--- | :--- |
| The image, once | 3.5 to 6.5 min |
| First build of the app | 3 min 25 s |
| A new build with `--from` | about 50 s |
| One changed Dart file, to a picture of it | 59 s |
| Build with nothing changed | 9 s |
| Start until the app is ready | 4 s |
| `scripts/files.sh` with its 10 pictures and 10 checks | 22 s; six runs at once 29 s |

The image is 3.8 GB, a build 0.8 GB, the package cache 0.3 GB. To remove a build:
`docker volume rm airclone-headless-build-NAME`. Everything the lab makes is called
`airclone-headless…`; never clean up with `docker system prune`, which also takes other projects' data.

## What it cannot show

- **Windows and macOS.** No Windows title bar, tabs in the title bar, Mica, snap or Explorer drag, and
  nothing of macOS. The Explorer layout is the same Dart code as on Windows, but in another font: Segoe UI
  may not be shipped, so Open Sans stands in and text is a little wider.
- **Drag to or from other programs.** Drags inside the app work. There is no other program in the image, but
  one can be put in: an own image `FROM` this one with a file manager, given to `run.sh` as `LAB_IMAGE`.
  The app is 1400 wide on a screen of 2560, so the other window goes to its right.
- **A Linux desktop.** No window frame, compositor, tray, system password store, sound or Wayland.
  `app.log` always starts with a few warnings about sound and accessibility; they mean nothing.
- **Speed and smoothness.** Everything is drawn by the processor. Do not judge animation here.
- **The real clouds.** No sign-in, no internet, no update check. Free space is that of the Docker disk
  and changes between runs.
