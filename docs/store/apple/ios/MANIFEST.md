# iOS App Store screenshots

Six pictures of Airclone 1.2.0 for each device. **Drafts until the owner has seen them;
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
| `iphone/04-copy-running-1320x2868.png` | See how far every copy is | a copy at 42% |
| `iphone/05-linux-style-1320x2868.png` | Switch to Linux Style | Linux Style, the same photos |
| `iphone/06-sync-preview-1320x2868.png` | See what a sync will change | Windows Style, the preview of a sync |

| iPad, 2064 × 2752 (13") | Caption | Shows |
| :--- | :--- | :--- |
| `ipad/01-main-2064x2752.png` | Your clouds in one window | Windows Style, clouds on the left, photos on the right |
| `ipad/02-two-folders-2064x2752.png` | Two folders side by side | Windows Style, two clouds at once |
| `ipad/03-copy-running-2064x2752.png` | See how far every copy is | Windows Style, a copy at 28% |
| `ipad/04-linux-style-2064x2752.png` | Switch to Linux Style | Linux Style, photos |
| `ipad/05-sync-preview-2064x2752.png` | See what a sync will change | Windows Style, the preview of a sync |
| `ipad/06-dark-2064x2752.png` | Go dark whenever you like | Windows Style, dark |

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
- **One picture is hard to reach by hand in 1.2.0.** `ipad/05-sync-preview` comes from the
  Transfer menu, and on the iPad simulator the drop-down menus of 1.2.0 close by themselves
  after about half a second. Since 1.3.0 they stay open until the size of the window really
  changes (`app/lib/src/ui/layout_kit/menu.dart`). That was tested with simulated changes of
  the window only: open that menu once on an iPad, or leave the picture out.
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

This set: runs 51553693198, 51565541708, 51571203357 and 51574648925.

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

## A wrong screenshot reached the App Store once

The `01-home` pictures uploaded on 2026-08-29 were the **home screen of the simulator**, not
the app: a fallback step had started nothing and written over the right picture. Hence the
rules: a fallback never overwrites a better picture, a step that could not start the app
takes none, and **somebody looks at every picture** before it goes anywhere.
