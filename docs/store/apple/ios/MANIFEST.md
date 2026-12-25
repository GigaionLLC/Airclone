# iOS App Store screenshots

Seven pictures of Airclone 1.3.0 for each device. **Drafts until the owner has seen them;
nothing has been uploaded.** The app in them is the one Apple gets
(`AIRCLONE_IOS_STORE=true`), running on Apple's simulators;
[`frame.py`](../../../../dev/store/frame.py) puts it on the blue ground and writes the
caption. Nobody on this project owns an iPhone or an iPad.

Apple requires **both** sets: the app ships `TARGETED_DEVICE_FAMILY = "1,2"`. They are
separate sets in App Store Connect, so they are separate folders here:
`tool/asc_screenshots.py --device iphone` uploads all of `docs/store/apple/ios/iphone`,
`--device ipad` all of `docs/store/apple/ios/ipad`. Those paths are the script's defaults
and nothing in the release path passes others, so moving a folder breaks the uploader.

| iPhone, 1320 × 2868 (6.9") | Caption | Shows |
| :--- | :--- | :--- |
| `iphone/01-all-your-clouds-1320x2868.png` | All your clouds in one app | Windows Style, the start page with the clouds |
| `iphone/02-gallery-1320x2868.png` | Your cloud photos as a gallery | Windows Style, a folder of photos |
| `iphone/03-photo-1320x2868.png` | Open photos right from the cloud | one photo, opened |
| `iphone/04-split-1320x2868.png` | See two clouds at once with Split | Windows Style, two clouds, one above the other |
| `iphone/05-copy-running-1320x2868.png` | See how far every copy is | one copy at 48%, one done |
| `iphone/06-linux-style-1320x2868.png` | Switch to Linux Style | Linux Style, the same photos |
| `iphone/07-sync-preview-1320x2868.png` | See what a sync will change | Windows Style, the preview of a sync |

| iPad, 2064 × 2752 (13") | Caption | Shows |
| :--- | :--- | :--- |
| `ipad/01-all-your-clouds-2064x2752.png` | All your clouds in one app | Windows Style, clouds on the left, photos on the right |
| `ipad/02-split-2064x2752.png` | See two clouds at once with Split | Windows Style, two clouds side by side |
| `ipad/03-photo-2064x2752.png` | Open photos right from the cloud | one photo, opened |
| `ipad/04-linux-style-2064x2752.png` | Switch to Linux Style | Linux Style, photos |
| `ipad/05-copy-running-2064x2752.png` | See how far every copy is | Windows Style, one copy at 54%, one done |
| `ipad/06-sync-preview-2064x2752.png` | See what a sync will change | Windows Style, the preview of a sync |
| `ipad/07-dark-2064x2752.png` | Light or dark, as you like | Windows Style, dark |

The captures have exactly these sizes too (`simctl io screenshot` takes them at the native
resolution). In the frame they are smaller, 81% on iPhone and 82% on iPad, never larger.

```bash
python dev/store/frame.py --device iphone --check docs/store/apple/ios/iphone/*.png
python dev/store/frame.py --device ipad --check docs/store/apple/ios/ipad/*.png
```

## Why these are legitimate

- **The app is the store build.** It has no macOS Style, so no picture shows or names it.
  Nor is there a mount, an archive, a folder picker or a console, which iOS does not have.
  `store_tour.dart` refuses to start in any other build.
- **Nothing of the app is changed for a picture.** The tour puts settings and made-up
  clouds in place, starts the app's own `main()`, and sends it touches.
- **The photos are real**: CC0 photographs, see
  [`../../play/DEMO-MEDIA-PROVENANCE.md`](../../play/DEMO-MEDIA-PROVENANCE.md). Google once
  rejected drawn ones as *"placeholder images or stock photos"*.
- **The clouds are invented.** "Home server" (SFTP) and "Photo archive" (WebDAV) are two
  small servers on the same Mac with the files of the branch `store-demo-kit`. The others
  are only names in the list. The copy that is running is a real one, and Home server is
  slowed down for it.
- **The menus stay open on the iPad.** In 1.2.0 they closed by themselves after half a second on
  the simulator, so `ipad/06-sync-preview` was hard to reach. In 1.3.0 a menu stays open until
  the size of the window really changes (`app/lib/src/ui/layout_kit/menu.dart`).
- **The start page has another name since 1.3.0:** "This iPhone" or "This iPad". Pictures that
  say "This PC" or "On My Device" are of 1.2.0 and must not go out with 1.3.0.

## How to take them again

```bash
gh workflow run ios-screenshots.yml -f mode=capture                  # all scenes
gh workflow run ios-screenshots.yml -f mode=capture -f only=t_sync   # some: p_ iPhone, t_ iPad
```

[`ios-screenshots.yml`](../../../../.github/workflows/ios-screenshots.yml) builds the app
and boots one simulator per job; `tool/ios_store_tour.py` walks through the scenes and
takes many more pictures than are needed (branch `store/shots-ios` until it is merged).
Beside each there is a `.txt` with every word on the screen. Then choose, **look at each
one at full size**, and frame it.

This set: runs 51697751608 (iPhone 01 to 06), 51702131652 (iPhone 07), 51703385727 (iPad 01, 03,
04 and 07), 51708314844 (iPad 05 and 06) and 51710750360 (iPad 02).

What cost several runs:

- **`integration_test` hangs in views with thumbnails**, for hours. The app draws its own
  frames now, and the taps come from inside it, because `simctl` cannot tap.
- **One simulator per job.** Two are too much for a Mac with 8 GB; our own stopped
  answering, and all it had taken was gone.
- **GitHub's `macos-26` is the better place for it**, but it is not always there: a job that
  finds no Mac within 15 minutes is given up. Start it again.
- **Do not mix the two Macs in one set.** Pictures of the iPhone on our own (macOS 27) have
  no Dynamic Island, those on `macos-26` do.
- **A copy of small photos says 100% at once** when the place it goes TO is slow. The place
  it comes FROM has to be.
- **Some minutes after the start the iPad announces Apple Intelligence** over the app. Take
  the frames after it.

- **The iPad shows the day beside the time**, and takes none from `simctl`. So the workflow sets
  the clock of GitHub's Mac back to a Tuesday, and right again before the upload: with a wrong
  clock nothing can be uploaded.

## A wrong screenshot reached the App Store once

The `01-home` pictures uploaded on 2026-08-29 were the **home screen of the simulator**, not
the app: a fallback step had started nothing and written over the right picture. Hence the
rules: a fallback never overwrites a better picture, a step that could not start the app
takes none, and **somebody looks at every picture** before it goes anywhere.
