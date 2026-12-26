# Mac App Store — listing details (English, United States)

⚠️ **This file is MACHINE-READ.** [`tool/asc_listing.py`](../../../tool/asc_listing.py) sends
its copy straight to App Store Connect, driven by
[`asc-listing.yml`](../../../.github/workflows/asc-listing.yml) and again by
[`asc-submit-review.yml`](../../../.github/workflows/asc-submit-review.yml)
immediately before every submission. Editing this file changes the **live**
listing on the next run. Four structural rules follow from how it is parsed:

- The headings `Description`, `Promotional text` and `Keywords` are load-bearing.
  Do not rename them.
- Each field is **the first fenced block after its heading**, so never let another
  code fence come between a heading and the block it owns.
- The parser matches the *first occurrence of the literal heading text anywhere in
  the file*, so writing one of those heading strings in prose above its real
  heading silently re-anchors the field to the wrong fence. That is why this
  warning names them without their `##` prefix, and why the keyword marker below
  is quoted rather than reproduced.
- **Keywords are the exception, and the dangerous one.** This doc keeps a
  *rejected* keyword alternative for the record and it sits **first**, so the
  parser anchors on the bold `Use this one` marker rather than on the heading.
  Delete or reword that marker and the next run silently ships the rejected set,
  third-party trademarks and all.

The iOS copy is a separate document — [`listing-ios-en-US.md`](listing-ios-en-US.md) —
because the iOS build is a different shape of app, not this one in a smaller window.

**Decisions taken 2026-08-21** (both were flagged as judgement calls; either is one
edit to reverse):
- The `ABOUT THIS VERSION` paragraph **stays**. Someone paying $1.49 and then
  discovering the sandboxed build has no mount or archive is a bad review we would
  have earned, and a listing that matches the binary reads well to a reviewer. Since
  1.3.0 it does not name the direct download any more: a store page does not send
  people out of the store.
- Keywords use the **conservative set**, without third-party marks. A rejection
  costs a review cycle on a first submission; the marginal discovery does not.
  Terms can be added in a later version once approved - that direction is cheap,
  the reverse is not.

Three constraints shape every word here, and each one has already cost this project
a review cycle on another store:

1. **The App Store build is paid**, so nothing may claim the app is free or has no
   paywall (`docs/store/README.md` pricing policy).
2. **The rclone non-affiliation line must be present**, or the listing risks a
   trademark/impersonation rejection.
3. **Never point a reviewer at the command console.** Our own tester notes cited a
   command the console blocks and it cost Microsoft review cycles.

And some that are specific to Apple:

4. **The Mac App Store build is a strictly smaller app than the DMG** — the App
   Sandbox makes OS mount, archive create/extract and "Show in Finder" impossible.
   The copy must not promise them. A screenshot showing them would be a
   straightforward rejection.
5. **macOS Style is in this build from 1.3.0 on, and so are these texts.** Do not send
   them with an older version. Name it only "macOS Style" and never compare it, or
   Airclone, with Finder or anything else Apple makes: guideline 5.2.5 is about apps
   that could be confused with Apple's own. The review notes say openly what it is. If
   Apple refuses it, the way back is in
   [App structure](../../../wiki/core/05-app-structure.md); then take it out here too.
6. **Schedules run only while Airclone is open or in the menu bar**, never when it is closed.
7. **No link in the description**, no word about other places to get the app, and the
   review notes give nobody a command to try. The console is in no picture. The user guide is behind the
   support address.

**Try once in the store build on a Mac before this text goes out:** add a folder, quit,
open Airclone again, open the folder, delete a file in it and look for it in the Trash.
The text promises both, and nobody has recorded that try in the sandboxed app.

---

## Subtitle (30 max) — **already set in App Store Connect**

```
Every cloud, one file manager
```

## Promotional text (170 max)

Editable without a new version, unlike the description — use it for what is new.

```
New: macOS Style, and a Split button that shows two folders side by side. All your clouds in one file manager on your Mac: copy, sync and back up your folders.
```

## Description (4,000 max)

```
Airclone puts all your clouds in one file manager, next to the folders of your Mac. Open Google Drive, OneDrive, Dropbox, Amazon S3, Backblaze B2, your own server and many others, more than 70 storage services in all, and copy files from one to another. It works the way you expect from a file manager, with folders, tabs, and copy and paste, and it runs on your own Mac.

CHOOSE HOW IT LOOKS
You pick a style the first time you open Airclone. You can change it any time in Settings.
• macOS Style: a side bar, round buttons, and folders side by side in columns.
• Windows Style: tabs at the top, a row of buttons below them, and your folders and clouds on the left.
• Linux Style: one slim bar with the path in the middle, and little else in the way.
Each one has a light and a dark version.

WHAT YOU CAN DO
• See two folders at once. Press Split, and they stand side by side in one window.
• Copy from one cloud to another. Drag files across, or copy and paste them. You see progress, speed and time left, and you can stop a copy.
• Keep your favorite folders at hand. Pin them to the side bar and put them in the order you like. You can also drop a folder from a cloud between them.
• Look before you download. Pictures, PDFs, videos and music open inside Airclone, and photos and videos show as small pictures in the list.
• Back up a folder. Choose what, where and how often. A backup only copies, and when a file has changed, the version before it is kept too.
• Keep two folders the same. This is called sync. It also deletes what the other folder doesn't have, so Airclone warns you first and offers a trial run that changes nothing.
• Encrypt files and their names before they are uploaded, so that they can't be read without your password.
• Open your Airclone in the browser of another device. This is off until you turn it on, and it always asks for a password.

Backups and syncs can run on a schedule while Airclone is open. It can also stay in the menu bar without a window. A run that was missed starts once, the next time you open Airclone.

CAREFUL WITH YOUR FILES
When you paste or drop a file and one with that name is already there, you choose: skip it, replace it, or keep both. Files you delete on your Mac go to the Trash. Where that is not possible, Airclone asks first. It also asks before it deletes in a cloud, because it cannot bring a file back from there. Some clouds keep it in their own trash for a while.

YOUR FILES STAY YOURS
There is no Airclone account, no advertising and no tracking. Your files go directly between your Mac and the clouds you use, never through us, and your sign-ins stay on your Mac.

Airclone can only open the folders you choose. You add a folder once, in the standard macOS panel, and Airclone remembers it.

GOOD TO KNOW ABOUT GOOGLE DRIVE
From April 2027, Google Drive and Google Photos will work well only with a sign-in of your own. Making one takes about ten minutes on a computer, and the guide on our support page shows every step.

BUILT ON RCLONE
The copying is done by rclone, a well-known open-source program that is normally used by typing commands. It is built into the app, so there is nothing else to install, and you don't need to know any commands. Airclone is an independent companion to rclone and is not affiliated with, sponsored by, or endorsed by the rclone project.

ABOUT THIS VERSION
This is the Mac App Store edition, which runs inside Apple's App Sandbox. Using a cloud as a disk, and packing or unpacking archives such as .zip, are not available here, because the sandbox does not allow what they need.

Airclone is made by Gigaion, LLC. It is not made by, or connected with, Apple, Microsoft, the GNOME project or the companies whose clouds it opens.
```

## Keywords (100 max, comma-separated)

**Use this one** (98 characters). It leaves out "cloud", "file" and "manager", which the
subtitle already has, to make room for other words. Apple wants more than two characters
in each word and no names of other companies or their products, so "s3" is not in it:

```
storage,sync,backup,transfer,copy,photos,server,nas,webdav,sftp,ftp,smb,remote,folder,encrypt,tabs
```

Rejected alternative, kept for the record (90 characters). `dropbox`, `onedrive`
and `drive` are third-party trademarks; naming genuinely supported services is
normal for a client app and usually accepted, but Apple *has* rejected keyword
sets over third-party marks, and a first submission is the wrong place to spend a
review cycle finding out:

```
cloud storage,file manager,sync,backup,file transfer,s3,webdav,sftp,drive,dropbox,onedrive
```

`rclone` is deliberately **absent from keywords** even though it is central to the
description — a trademark in the keyword field is the highest-risk placement.

## URLs

**No version number is pinned here** — it is a per-release fact and this doc cannot
track it. The version record must equal `app/pubspec.yaml`'s version: Apple requires
the submitted version and the build's `CFBundleShortVersionString` to agree, and
three stores disagreeing about what version Airclone is would be worse than a
modest-looking number. The record is created by `tool/asc_build.py --create-version
X.Y.Z` (releaseType MANUAL) and pinned at submit time by `asc-submit-review.yml`'s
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

**Sign-in required: NO.** Set the toggle off — there is no account.

Notes (4,000 max):

```
Airclone is a file manager for cloud storage that the user already owns. There is no Airclone account, no sign-in and no server of ours involved — the app talks directly to whichever storage the user configures, using their own credentials, which stay on the Mac.

The first time it opens, the app asks which look to use. Press "Use this look"; it can be changed later in Settings under Appearance.

On guideline 5.2.5: one of the looks to choose from is called "macOS Style". It has a side bar and shows folders side by side in columns. The window keeps its normal title bar with the name Airclone, and the app's icon and name are also at the top of the side bar. It is not the default; the user has to choose it. None of its icons or artwork are Apple's: they are our own, apart from a few open source ones and the logos of cloud services. The app's own name and icon stay in the menu bar and the Dock, and the app does not claim to be made by, or connected with, Apple.

To try it without configuring a real cloud account: no folder of the Mac is listed at first, which is deliberate — a sandboxed build seeds no folders of its own, because under the sandbox the home directory is redirected into the app's container and a seeded entry would point somewhere that is not the user's folder. To grant access to any folder through the standard macOS panel, open the "New" menu and choose "Add a folder to the navigation pane…" (in macOS Style, which has no "New" menu: choose "Add a folder…" in the side bar, under Favorites). Then browse, copy and move files within it — this exercises the same transfer engine used for cloud remotes.

To try a cloud remote, open the "New" menu and choose "Add a remote…" (in macOS Style: "Add a remote…" in the side bar, under Cloud), and pick any provider.

NEW IN 1.3.1
- "Undo" after a rename or a move: Cmd+Z, or the menu of the folder.
- "Calculate size" in the menu of a folder shows its size in the list. Smaller folders on the Mac's own disks are counted by themselves; Settings under Appearance has a switch for that.
- Hidden characters in file names are shown as marks, and a file is checked once more before it is replaced.
- In Windows Style, the side bar remembers every group, cloud and folder the user opened or closed, also after a restart. A cloud that cannot be reached is closed.
- "Continue where I left off" is the new name of the setting "Restore tabs when Airclone starts". It opens the folders, tabs and split views of last time.
- "Show the open folder in the side bar" is new in Settings under Appearance in Windows Style.
- The Console button runs a fixed list of rclone commands inside the app. It is no shell and starts no other program.

On code execution (guidelines 2.5.2 / 4.7): this build spawns no processes and downloads no code. The rclone engine is statically bundled and runs in-process, which is why mounting a cloud as a disk and archive create/extract are absent from this edition.

On the com.apple.security.network.server entitlement (guideline 2.4.5): it is used for an internal loopback bridge, for signing in to a cloud, and for one optional feature. The bridge: the embedded rclone library exposes a JSON-RPC interface and cannot hand raw file bytes to the app, so image previews, thumbnails, video and audio playback and the PDF viewer stream through a small HTTP endpoint inside the app's own process. It binds InternetAddress.loopbackIPv4 on an ephemeral port, is bound to 127.0.0.1 only, and each request carries a per-session Authorization token. App Sandbox requires this entitlement to call listen() at all, loopback included. rclone's own "serve" feature, which does expose a real network server, is deliberately disabled in this build and unreachable by the user. Signing in: while the user signs in to a provider in the browser, the engine listens on 127.0.0.1:53682 for the provider's redirect, and stops afterwards. The optional feature is the Web UI (Settings, Remote access): off by default, it lets the user open their own Airclone in a browser, with a password. It listens on this Mac only unless the user chooses to allow other devices on their network.
```

**NEW IN 1.3.1 is there because guideline 2.3.1(a) asks for it:** every new feature, by name, in
these notes. Write that paragraph anew for each version, or take it out; `tool/test_store_pages.py`
refuses an old one. `asc-version.yml` with `notes` sends these notes.

⚠️ **The console:** 1.3.0 gives it a button that a reviewer sees, and 2.3.1(a) asks for new
features to be named, so the notes say what it is in one fixed sentence. Never give a command to
try, and never show it in a screenshot. `tool/asc_build.py` lets that sentence through
(`CONSOLE_NOTE` in `tool/listing_fields.py`) and refuses every other word about the console.

## Screenshots — Mac, 1280×800 / 1440×900 / 2560×1600 / 2880×1800

Captured automatically on a CI Mac and uploaded from `mac/store-ready/` by
`tool/asc_screenshots.py`. **What ships is whatever is in that directory**, so
[`mac/store-ready/MANIFEST.md`](mac/store-ready/MANIFEST.md) is the single source of
truth for the set — what is banked, how the exact dimensions are achieved, and which
shots are still worth adding. Do not keep a second wish-list here; the two would
disagree within a release.

Two constraints on any shot, which belong with the copy rather than with the rig:

⚠️ **Use the restocked real media** from `D:\AircloneDemo` — Google rejected a
screenshot from this project as *"placeholder images or stock photos"* when it
showed gradient tiles named `IMG_0100.jpg…`. See
[`../play/DEMO-MEDIA-PROVENANCE.md`](../play/DEMO-MEDIA-PROVENANCE.md).

⚠️ **No screenshot may show mount, archive or "Show in Finder"** — the sandboxed
build does not have them.
