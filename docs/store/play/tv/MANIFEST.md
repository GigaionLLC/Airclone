# Android TV screenshots

**Airclone 1.2.0**, the release build for Android, on an Android TV emulator at
1920x1080. Play's TV requirement is 16:9 and at least 1280x720, so these are the plain
captures: no frame, no caption, no scaling. They were taken by hand over `adb`, not by
`dev/android/tv-store-shots.sh`, which still writes the names of the set before this one.

| File | Shows |
| :--- | :--- |
| `01-photos.png` | a folder on "Home server" as pictures, focus on a photo |
| `02-photo.png` | a photo from that folder, opened full screen |
| `03-add-cloud.png` | "Add a cloud", focus on Google Drive |
| `04-styles.png` | the choice of Windows Style, macOS Style and Linux Style |

"Home server" is a real SFTP server with demo files on the machine that ran the
emulator. The photos are CC0, see
[`../DEMO-MEDIA-PROVENANCE.md`](../DEMO-MEDIA-PROVENANCE.md).

Actions → **Play Store page (texts and pictures)**
([`play-listing.yml`](../../../../.github/workflows/play-listing.yml)) sends them together
with the text and the other pictures. See
[`../store-ready/MANIFEST.md`](../store-ready/MANIFEST.md).

## The banner, which is not in this folder

A TV listing also needs a **banner** — the tile Play's TV storefront draws — and it
lives one directory across, at
[`../tv-banner/tv-banner-1280x720.png`](../tv-banner/tv-banner-1280x720.png). It is
**exactly 1280x720**, the only size Play accepts for that slot, and
`tool/play_images.py` checks the dimensions before uploading so a wrong file is named
here rather than coming back as an opaque 400.

Generate it from the master icon with `python dev/brand/make-tv-banner.py`, which
writes **both** TV banners: this one, and the 320x180 `drawable-xhdpi/tv_banner.png`
that `android:banner` points at for the TV home screen. They are different images for
different surfaces and neither one complains about being the wrong one — see
[`dev/android-tv.md`](../../../../dev/android-tv.md).

Upload it as its own run of `play-images.yml`: `type: tvBanner`,
`dir: docs/store/play/tv-banner`, `replace: true`, `mode: report` before `apply`.

```bash
python tool/play_images.py --package com.gigaionllc.airclone \
    --type tvBanner --dir docs/store/play/tv-banner --replace --apply
```

## What is deliberately not here

**The first page.** Its title is "This PC" in 1.2.0, which looks wrong on a TV. Since 1.2.1 it
is "This TV", so the next set can have it.

**Transfers and Settings.** Transfers is empty on a fresh device, and a page of
settings says little about the app. Play needs at least one TV screenshot and allows
eight.

## Traps

**Walking from screen to screen.** Every key press is a guess about where the focus
already was, and one wrong guess spoils every picture after it. An early set had three
byte-identical files, all of the wrong screen. Look at the screen after each step.

**Trusting size and uniqueness.** One run wrote the Google Play sign-in screen as a
picture of Airclone, because the app had gone to the background. Size, shape and hash
were all fine. Read `dumpsys window` before each capture and look at each picture.

**Touch.** Scrolling with a touch swipe can leave the focus ring drawn over the page
title. Move with the D-pad keys only, as a viewer does.

**Setting the app up.** The TV image refuses `adb root` and has no file picker, so the
clouds are added by hand in the app. The on-screen keyboard moves the page while you
type: switch it off first and on again afterwards. Start the emulator with `-gpu host`;
with software rendering the phone and tablet emulators closed by themselves.
