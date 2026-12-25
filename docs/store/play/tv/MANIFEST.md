# Android TV screenshots

**Airclone 1.3.0**, the release build for Android, on an Android TV emulator at
1920x1080. Play's TV requirement is 16:9 and at least 1280x720, so these are the plain
captures: no frame, no caption, no scaling. They were taken by hand over `adb`, not by
`dev/android/tv-store-shots.sh`, which still writes the names of the set before this one.

| File | Shows |
| :--- | :--- |
| `01-home.png` | the first page, "This TV", with the clouds |
| `02-photos.png` | a folder on "Photo archive" as pictures, focus on a photo |
| `03-photo.png` | a photo from that folder, opened full screen |
| `04-add-cloud.png` | "Add a cloud", focus on Google Drive |
| `05-styles.png` | the choice of Windows Style, macOS Style and Linux Style |

"Photo archive" is a real WebDAV server with demo files on the machine that ran the
emulator. The other clouds have made-up sign-ins and were not opened. The photos are CC0, see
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

## If you take them again

- The TV images of Android give no access to the data of the app, so the clouds have to be
  added in the app itself. There is no file chooser either: a config cannot be imported.
- Start the emulator with `-gpu host`.
- The on-screen keyboard moves the page. Close it before a tap.
