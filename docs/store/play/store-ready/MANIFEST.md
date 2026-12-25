# Google Play - upload-ready assets (`store-ready/`)

The tablet pictures 01, 02, 03, 05 and 06 show **Airclone 1.3.1**. The phone pictures
and the tablet picture 04 show **Airclone 1.3.0**, where 1.3.1 looks the same for 04.
All are the release build for Android, running on Android emulators. `dev/store/frame.py` put each capture on the brand
gradient with one caption. The app is never enlarged: one pixel of the capture is one
pixel of the picture. The 7-inch pictures are captures of their own at 1560x880 and
density 180, not the 10-inch ones made smaller.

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
| Phone | `phone/04-split.png` | 1080x1920 | See two clouds at once with Split |
| Phone | `phone/05-transfers.png` | 1080x1920 | See how far every copy is |
| Phone | `phone/06-photo-backup.png` | 1080x1920 | Back up your camera photos |
| Phone | `phone/07-macos-style.png` | 1080x1920 | Switch to macOS Style |
| Phone | `phone/08-linux-style.png` | 1080x1920 | Switch to Linux Style |
| 10-inch | `tablet-10in/01-main.png` | 2560x1440 | All your clouds in one app |
| 7-inch | `tablet-7in/01-main.png` | 1920x1080 | All your clouds in one app |
| 10-inch | `tablet-10in/02-split.png` | 2560x1440 | See two clouds at once with Split |
| 7-inch | `tablet-7in/02-split.png` | 1920x1080 | See two clouds at once with Split |
| 10-inch | `tablet-10in/03-macos-style.png` | 2560x1440 | Switch to macOS Style |
| 7-inch | `tablet-7in/03-macos-style.png` | 1920x1080 | Switch to macOS Style |
| 10-inch | `tablet-10in/04-linux-style.png` | 2560x1440 | Switch to Linux Style |
| 7-inch | `tablet-7in/04-linux-style.png` | 1920x1080 | Switch to Linux Style |
| 10-inch | `tablet-10in/05-transfers.png` | 2560x1440 | See how far every copy is |
| 7-inch | `tablet-7in/05-transfers.png` | 1920x1080 | See how far every copy is |
| 10-inch | `tablet-10in/06-dark.png` | 2560x1440 | Light or dark, as you like |
| 7-inch | `tablet-7in/06-dark.png` | 1920x1080 | Light or dark, as you like |
| Feature graphic | `feature-1024x500.png` | 1024x500 | - |
| App icon | `icon-512.png` | 512x512 | - |

## How to get them there

Actions → **Play Store page (texts and pictures)**
([`play-listing.yml`](../../../../.github/workflows/play-listing.yml)) sends the text, the
phone and tablet pictures and the TV pictures together. It replaces each set as a whole, in
the order of the file names, and leaves a set alone that Google already has. Run `report`
first, then `validate`, then `apply`.

The feature graphic, the icon and the TV banner are single pictures and are not part of
that: [`play-images.yml`](../../../../.github/workflows/play-images.yml) sends one of them.
It sends *every* picture in the folder you name, and the first two lie together in this
one, so give each a folder of its own first, or upload it in the Console.

## Play requirements these satisfy

- **Phone:** PNG/JPEG - min 2, max 8 - 16:9 or 9:16 - each side 320-3840 px - <= 8 MB.
- **7-inch tablet:** PNG/JPEG - 16:9 or 9:16 - each side 320-3840 px - <= 8 MB.
- **10-inch tablet:** PNG/JPEG - 16:9 or 9:16 - each side **1080**-3840 px - <= 8 MB.
- **Feature graphic:** 24-bit PNG (no alpha) or JPEG - 1024x500 - <= 15 MB.
- **App icon:** 32-bit PNG - 512x512 - <= 1 MB.

## Demo content

The clouds are a small demo set: "Home server" (SFTP) and "Photo archive" (WebDAV) are
two real servers on the machine that ran the emulator. The other cloud names are there
to be seen in the list, "Dropbox" and "Family OneDrive" in a folder named "Family", and
were not opened. All names and documents are invented.

The photos are crops of the six CC0 photographs listed in
[`../DEMO-MEDIA-PROVENANCE.md`](../DEMO-MEDIA-PROVENANCE.md), with new names and dates.
There are no people in them.

## If you take them again

Use the [tablet capture script](../../../../dev/store/play/README.md) to stage
fresh tablet pictures and frame them with the captions above.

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
