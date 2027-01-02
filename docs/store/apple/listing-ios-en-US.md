# App Store (iOS) — listing details (English, United States)

⚠️ **This file is MACHINE-READ.** [`tool/asc_listing.py`](../../../tool/asc_listing.py)
`--platform IOS` sends its copy straight to App Store Connect, driven by
[`asc-listing.yml`](../../../.github/workflows/asc-listing.yml) and again by
[`asc-submit-review.yml`](../../../.github/workflows/asc-submit-review.yml)
immediately before every submission. Editing this file changes the **live** listing
on the next run. The headings `Description`, `Promotional text` and `Keywords` are
load-bearing: each field is the first fenced block after its heading, and the parser
matches the first occurrence of the literal heading text *anywhere* in the file — so
never rename one, never put another fence between a heading and its block, and never
write one of those heading strings in prose above its real heading. (That is why this
warning drops their `##` prefix.) Unlike the Mac doc, this one keeps no rejected
keyword alternative, so its keywords anchor on the heading itself; do not add one
here without reading how the Mac doc's marker works.

The Mac copy lives in [`listing-en-US.md`](listing-en-US.md); this is a separate
document rather than a find-and-replace of it, because the iOS build is a *different
shape of app*, not the Mac one with a smaller window.

The same four constraints apply as on the Mac listing, and each has already cost
this project a review cycle somewhere:

1. **The App Store build is paid** — nothing may claim the app is free.
2. **The rclone non-affiliation line must be present.**
3. **Never point a reviewer at the command console.**
4. **The copy must not promise what the binary cannot do.**

And some that are specific to iOS, the first one sharper than the Mac sandbox:

5. **iOS has no arbitrary local filesystem.** "Local" on iOS is the app's own
   folder, which the Files app shows as *On My iPhone → Airclone*. There is no
   folder picker, no browsing the device, no mount, and no archive. Cloud remotes
   are the full experience; the local side is a shared drop-box.
6. **macOS Style is not in this build**; the Mac App Store has it from 1.3.0 on. Do not
   name or show it here, and do not name another phone platform.
7. **No "background transfers".** iOS gives a transfer about 30 seconds after the user
   leaves the app. Schedules run in the background only where "Also run while Airclone is
   closed" is ticked, and only when iOS allows it.
8. **No photo library.** The app cannot open or back up the photos of the device: it asks
   for no such permission. The description says so, and "photos" is not a keyword, because
   somebody who buys the app for that is misled.
9. **No link in the description.** The user guide is behind the support address.
10. **These texts are for 1.3.0.** The Split button and moving pins are not in 1.2.0. The review
   notes call the app's own folder "On My iPhone" and "On My iPad", as the app does since 1.3.0;
   until 1.2.0 it says "On My Device". Look at the start page of the final build before you submit.

---

## Subtitle (30 max)

```
Every cloud, one file manager
```

Same as the Mac listing, and it stays true here.

## Promotional text (170 max)

Editable without a new version, unlike the description.

```
New: the Split button opens two folders at once. All your clouds in one app on iPhone and iPad: copy from one to another, and look at the photos and videos in them.
```

## Description (4,000 max)

```
Airclone puts all your clouds in one file manager on your iPhone and iPad. Open Google Drive, OneDrive, Dropbox, Amazon S3, Backblaze B2, your own server and many others, more than 70 storage services in all, and copy files from one to another. It works the way you expect from a file manager, with folders, search, and copy and paste, and it runs on your own device.

CHOOSE HOW IT LOOKS
You pick a style the first time you open Airclone. You can change it any time in Settings.
• Windows Style: several folders open in tabs, and the main buttons within reach.
• Linux Style: one simple bar with the path, and little else in the way.
Both fit iPhone and iPad, and have a light and a dark version.
The older Airclone look is gone. If you used it, Airclone opens in Windows Style; nothing else in your settings changes.

WHAT YOU CAN DO
• Copy and move files from one cloud to another. You see progress, speed and time left, and you can stop a copy. The files go through your device, so use Wi-Fi for large ones.
• See two folders at once. Press Split, and they stand side by side, or one above the other when the screen is narrow.
• Keep your favorite folders at hand. Pin them, and put your pins in the order you like.
• Look before you download. Pictures, PDFs, videos and music open inside Airclone, and photos and videos show as small pictures in the list. Word, Excel, Pages and other documents open in Quick Look.
• Back up a folder, for example from one cloud to another. Choose what, where and how often. A backup only copies, and when a file has changed, the version before it is kept too.
• Keep two folders the same. This is called sync. It also deletes what the other folder doesn't have, so Airclone warns you first and offers a trial run that changes nothing.
• Encrypt files and their names before they are uploaded, so that they can't be read without your password.

CAREFUL WITH YOUR FILES
When you paste a file and one with that name is already there, you choose: skip it, replace it, or keep both. Airclone asks before it deletes, because it cannot bring a file back.

YOUR FILES STAY YOURS
There is no Airclone account, no advertising and no tracking. Your files go directly between your device and the clouds you use, never through us, and your sign-ins stay on your device.

GOOD TO KNOW ABOUT IPHONE AND IPAD
• An app cannot see all files on the device. Airclone has a folder of its own, which the Files app shows under "On My iPhone" or "On My iPad" as Airclone. What you download lands there, and what you put there is ready to upload.
• Airclone cannot open or back up the photo library of your iPhone or iPad. To upload a photo, first save it to Airclone's folder in the Files app.
• When you leave the app, a transfer has about 30 seconds to finish. After that it waits until you come back.
• Scheduled backups and syncs run while Airclone is open. Where "Also run while Airclone is closed" is ticked, they also run in the background when iOS allows it, usually while the device is charging on Wi-Fi.
• Using a cloud as a disk, and packing or unpacking archives such as .zip, are not available.

GOOD TO KNOW ABOUT GOOGLE DRIVE
From April 2027, Google Drive and Google Photos will work well only with a sign-in of your own. Making one takes about ten minutes on a computer, and the guide on our support page shows every step.

BUILT ON RCLONE
The copying is done by rclone, a well-known open-source program that is normally used by typing commands. It is built into the app, so there is nothing else to install, and you don't need to know any commands. You can choose between the two newest rclone versions included in it. Airclone is an independent companion to rclone and is not affiliated with, sponsored by, or endorsed by the rclone project.

Airclone is made by Gigaion, LLC. It is not made by, or connected with, Microsoft or the companies whose clouds it opens.
```

## Keywords (100 max, comma-separated)

Nearly the set of the Mac listing, without "photos" (see 8 above), and as careful: `dropbox`,
`onedrive` and `drive` are third-party trademarks, Apple *has* rejected keyword
sets over them, and a first submission is the wrong place to find out. `rclone`
is deliberately absent — a trademark in the keyword field is the highest-risk
placement, even though the term is central to the description. "s3" is not there
either: it is the name of a product, and Apple wants more than two characters.

```
storage,sync,backup,transfer,copy,server,nas,webdav,sftp,ftp,smb,remote,folder,encrypt,documents
```

## URLs and version

**No version number is pinned here** — it is a per-release fact this doc cannot
track. The version record must match `app/pubspec.yaml` and the macOS listing, since
three stores disagreeing about what version Airclone is would be worse than a
modest-looking number. It is created by `tool/asc_build.py --create-version X.Y.Z`
(releaseType MANUAL) and pinned at submit time by `asc-submit-review.yml`'s
`confirm_version`.

**The three addresses below are sent too**, by the same tool. The privacy address belongs to the
app and not to a version: it can only be changed while a new version is being prepared, and the
tool says so when that is not the case. Support has to lead to a page with an easy way to contact
us (guideline 1.5).

⚠️ **Open question for the owner:** the start page of the guide offers only GitHub under "Help and
contact", in public and with an account there. An e-mail address for support on that page, before the
Apple submission, would settle it.

## Website address

```
https://airclone.app/
```

## Support address

```
https://airclone.app/guide/
```

## Privacy policy address

```
https://airclone.app/privacy.html
```

## Copyright

```
2026 Gigaion, LLC
```

## App Review Information

**Sign-in required: NO.** There is no account.

Notes (4,000 max):

```
Airclone is a file manager for cloud storage that the user already owns. There is no Airclone account, no sign-in and no server of ours involved — the app talks directly to whichever storage the user configures, using their own credentials, which stay on the device.

The first time it opens, the app asks which look to use. Press "Use this look"; it can be changed later in Settings under Appearance.

To try it without a cloud account: tap "On My iPhone" on the home page (on an iPad, double tap "On My iPad"). The Files app shows that folder as Airclone. Files can be added there from Files and copied or moved within the app, which exercises the same transfer engine as cloud remotes.

NEW IN 1.5.0
- "Keep file details (metadata)" in Transfer options, off by default, with "Use this choice for new tasks".
- New open-source QR scanner for Import QR Config (camera only).
- Backups keep every replaced version, dated.
- Clean up old versions: 500 at a time, with Stop and "Delete these too".
- Edit on a saved task keeps its folders and says "Save".
- Single files work in Copy / Move / Sync selection.
- Settings, Engine: choose between the two newest rclone versions; a change works after Airclone restarts. Older ones have known security holes, so Airclone warns.
- Very large S3 folders load in parts.

The Console button runs a fixed list of rclone commands inside the app. It is no shell and starts no other program.

To try a cloud remote, tap "Add a remote" on the home page and pick any provider.

On code execution (guidelines 2.5.2 / 4.7): this build spawns no processes and downloads no code. The two newest rclone versions are compiled into the app and run in-process; the user's choice selects one, and nothing is downloaded or executed. Older ones have known security holes, so Airclone warns first. Mounting a cloud as a drive and archive create/extract are absent on iOS.

Camera and Face ID: the camera is used only to scan a configuration QR code the user generates themselves, and Face ID only to unlock an encrypted rclone configuration stored on the device. Neither is required to use the app.

WHAT THE APP DOES, AND FOR WHOM (guideline 2.1). Airclone browses, previews, transfers and organises files across more than 70 storage providers (Google Drive, Dropbox, OneDrive, S3, Backblaze B2, WebDAV, SFTP and others) through one interface. People keep files across unrelated cloud accounts with no single place to see or move them; the alternatives are single-provider apps or separate tools. Audience: individuals and small teams using more than one provider - photographers, developers, researchers, anyone migrating between services.

EXTERNAL SERVICES. rclone (MIT licence) is the transfer engine, compiled into the app in two versions as signed frameworks and run in-process; nothing is downloaded or executed at runtime. Airclone is an independent companion to rclone and is not affiliated with, sponsored by, or endorsed by the rclone project. The only other external parties are the storage providers the user configures, contacted directly. There are no analytics, no telemetry, no crash reporting, no advertising SDKs, no authentication service, no payment processor and no AI services. Airclone operates no server.

REGIONAL DIFFERENCES. The app is the same in every region except France, left out for its encryption declaration.

REGULATED INDUSTRY / THIRD-PARTY MATERIAL. The app operates in no regulated industry and provides no regulated service. The third-party material is the logos of cloud services for the user's connections, and the rclone engine, used under its MIT licence, which permits binary redistribution; the licence and attribution ship in the app and the source is public at https://github.com/GigaionLLC/Airclone

ACCOUNTS AND PURCHASES. There is no account registration, login or account deletion, no in-app purchase or subscription, and no user-generated content or social features.
```

**NEW IN 1.5.0 is there because guideline 2.3.1(a) asks for it:** every new feature, by name, in
these notes. Write that paragraph anew for each version, or take it out; `tool/test_store_pages.py`
refuses an old one. `asc-version.yml` with `notes` sends these notes.

⚠️ **The console** is named in one fixed sentence and in no picture. Why is in
[the Mac listing](listing-en-US.md#app-review-information).

## Related

- [`review-replies.md`](review-replies.md) — the exact App Review reply texts that were sent, and why they are worded that way

## Screenshots

Captured on simulators by
[`ios-screenshots.yml`](../../../.github/workflows/ios-screenshots.yml) —
`xcrun simctl io screenshot` gives native resolution, so no rescaling is involved.
What is banked so far, and how, is in [`ios/MANIFEST.md`](ios/MANIFEST.md).

| Device class | Required? | Size |
| :--- | :--- | :--- |
| iPhone 6.9" | yes | 1320 × 2868 |
| iPad 13" | **yes** — the app ships `TARGETED_DEVICE_FAMILY = "1,2"` | 2064 × 2752 |

⚠️ **No screenshot may show mount, archive, a folder picker, or browsing outside
the app's own folder** — the iOS build has none of those.

⚠️ **Use real media.** Google rejected a screenshot from this project as
*"placeholder images or stock photos"* when it showed gradient tiles named
`IMG_0100.jpg…`. The rig fetches the same CC0 photographs the Play listing uses —
provenance in [`../play/DEMO-MEDIA-PROVENANCE.md`](../play/DEMO-MEDIA-PROVENANCE.md).
