# Google Play - upload-ready assets (`store-ready/`)

The phone and tablet pictures show **Airclone 1.2.0**, the release build for Android,
running on Android emulators. `dev/store/frame.py` put each capture on the brand
gradient with one caption. The app is never enlarged: one pixel of the capture is one
pixel of the picture. The 7-inch pictures are captures of their own at 1560x880, not
the 10-inch ones made smaller.

Check all of them (size, format, no alpha) from the repository root:

```bash
python dev/store/frame.py --check docs/store/play/store-ready/*/*.png
```

**Do not run `dev/store/gen_store_shots.py` for this folder any more.** It made the set
before this one from the raw captures in `../phone` and `../tablet-10in`, which show the
app before 1.2.0, and it writes this file anew. The feature graphic and the app icon
are unchanged: they show only the logo and the name.

## Where each file goes in Play Console -> Store listing -> Graphics

| Slot | File | Dimensions | Caption |
| :--- | :--- | :--- | :--- |
| Phone | `phone/01-home.png` | 1080x1920 | All your clouds in one app |
| Phone | `phone/02-gallery.png` | 1080x1920 | Your cloud photos as a gallery |
| Phone | `phone/03-photo.png` | 1080x1920 | Open photos right from the cloud |
| Phone | `phone/04-select.png` | 1080x1920 | Copy or move several at once |
| Phone | `phone/05-transfers.png` | 1080x1920 | See how far every copy is |
| Phone | `phone/06-photo-backup.png` | 1080x1920 | Back up your camera photos |
| Phone | `phone/07-macos-style.png` | 1080x1920 | Switch to macOS Style |
| Phone | `phone/08-linux-style.png` | 1080x1920 | Or use Linux Style |
| 10-inch | `tablet-10in/01-main.png` | 2560x1440 | Your clouds in one window |
| 7-inch | `tablet-7in/01-main.png` | 1920x1080 | Your clouds in one window |
| 10-inch | `tablet-10in/02-split.png` | 2560x1440 | Two folders side by side |
| 7-inch | `tablet-7in/02-split.png` | 1920x1080 | Two folders side by side |
| 10-inch | `tablet-10in/03-macos-style.png` | 2560x1440 | Switch to macOS Style |
| 7-inch | `tablet-7in/03-macos-style.png` | 1920x1080 | Switch to macOS Style |
| 10-inch | `tablet-10in/04-transfers.png` | 2560x1440 | See how far every copy is |
| 7-inch | `tablet-7in/04-transfers.png` | 1920x1080 | See how far every copy is |
| 10-inch | `tablet-10in/05-linux-style.png` | 2560x1440 | Or use Linux Style |
| 7-inch | `tablet-7in/05-linux-style.png` | 1920x1080 | Or use Linux Style |
| 10-inch | `tablet-10in/06-dark.png` | 2560x1440 | Go dark whenever you like |
| 7-inch | `tablet-7in/06-dark.png` | 1920x1080 | Go dark whenever you like |
| Feature graphic | `feature-1024x500.png` | 1024x500 | - |
| App icon | `icon-512.png` | 512x512 | - |

## How to get them there

Not through the Console's "Add assets" button — it opens a native file dialog, which
nothing but a human sitting at that machine can drive. Use Actions → **Play Store
listing images** ([`play-images.yml`](../../../../.github/workflows/play-images.yml)),
which needs no local credentials, once per image type:

| `type` | `dir` |
| :--- | :--- |
| `phoneScreenshots` | `docs/store/play/store-ready/phone` |
| `sevenInchScreenshots` | `docs/store/play/store-ready/tablet-7in` |
| `tenInchScreenshots` | `docs/store/play/store-ready/tablet-10in` |

`featureGraphic` and `icon` are **single-image** slots, and `feature-1024x500.png` and
`icon-512.png` both sit loose in this folder — the uploader sends *every* image in the
directory you name, so pointing either slot at `store-ready/` would send both. Give
each its own directory first, or upload those two in the Console.

Three rules, all cheap to get wrong:

- **`replace: true`.** Play *appends* an uploaded image to the set rather than
  overwriting it, so a second run without it leaves duplicates in the listing.
- **`mode: report` first, then `apply`.** Report shows exactly what would be sent and
  changes nothing.
- **One run per slot.** The uploader takes a directory, not a manifest, and sends
  every `.png`/`.jpg` in it — in sorted order — to the one slot you named.

It writes **images only** — it cannot touch the listing text, attach a build or
publish — and Play holds the uploaded set as a **draft** until someone reviews and
sends it. `tool/play_images.py` is the same thing locally, if you have the service
account key.

## Play requirements these satisfy

- **Phone:** PNG/JPEG - min 2, max 8 - 16:9 or 9:16 - each side 320-3840 px - <= 8 MB.
- **7-inch tablet:** PNG/JPEG - 16:9 or 9:16 - each side 320-3840 px - <= 8 MB.
- **10-inch tablet:** PNG/JPEG - 16:9 or 9:16 - each side **1080**-3840 px - <= 8 MB.
- **Feature graphic:** 24-bit PNG (no alpha) or JPEG - 1024x500 - <= 15 MB.
- **App icon:** 32-bit PNG - 512x512 - <= 1 MB.

## Demo content

The clouds are a small demo set: "Home server" (SFTP) and "Photo archive" (WebDAV) are
two real servers on the machine that ran the emulator. The other cloud names are there
to be seen in the list and were not opened. All names and documents are invented.

The photos are crops of the six CC0 photographs listed in
[`../DEMO-MEDIA-PROVENANCE.md`](../DEMO-MEDIA-PROVENANCE.md), with new names and dates.
There are no people in them.

## If you take them again

- Start the emulator with `-gpu host`. With software rendering it closed by itself
  several times.
- Changing the screen size of a running emulator closes menus and resets scroll
  positions and the photo selected in the gallery view. Set the size first.
- Look at every picture at full size. The size check cannot see an empty list or an
  error message.

## Deliberately omitted

**No "video playing" screenshot.** The Android emulator cannot render video at
all - media_kit forces software rendering there and `eglCreateContext` fails
with `EGL_BAD_ATTRIBUTE` - and video thumbnails go through the same libmpv
path. With no physical device available, capturing the loading or error state
and presenting it as the video feature would misrepresent the app. Add this
shot when hardware is available.
