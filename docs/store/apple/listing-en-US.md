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
  have earned, and a listing that matches the binary reads well to a reviewer.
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

And one that is specific to Apple:

4. **The Mac App Store build is a strictly smaller app than the DMG** — the App
   Sandbox makes OS mount, archive create/extract and "Show in Finder" impossible.
   The copy must not promise them. A screenshot showing them would be a
   straightforward rejection.
5. **macOS Style is not in this build** (`kMacLayoutInBuild` in
   `app/lib/src/state/build_flavor.dart`): Apple does not take apps that could be
   confused with its own. Do not name it, show it, or compare Airclone with Finder.
   Schedules run only while Airclone is open or in the menu bar.

---

## Subtitle (30 max) — **already set in App Store Connect**

```
Every cloud, one file manager
```

## Promotional text (170 max)

Editable without a new version, unlike the description — use it for what is new.

```
New in 1.2: choose how Airclone looks. All your clouds in one file manager on your Mac: copy from one to another, look at photos and videos, and back up your folders.
```

## Description (4,000 max)

```
Airclone puts all your clouds in one file manager, next to the folders of your Mac. Open Google Drive, OneDrive, Dropbox, Amazon S3, Backblaze B2, your own server and many others, more than 70 storage services in all, and copy files from one to another. It works the way you expect from a file manager, with folders, tabs, and copy and paste, and it runs on your own Mac.

CHOOSE HOW IT LOOKS
You pick a style the first time you open Airclone. You can change it any time in Settings.
• Windows Style: tabs at the top, a row of buttons below them, and your folders and clouds on the left.
• Linux Style: one slim bar with the path in the middle, and little else in the way.
Both have a light and a dark version.

WHAT YOU CAN DO
• Copy from one cloud to another. Drag files across, or copy and paste them. Two folders fit side by side in one window.
• See what is happening. The list of transfers shows progress, speed and time left, and you can stop a copy there.
• Look before you download. Pictures, PDFs, videos and music open inside Airclone, and photos and videos show as small pictures in the list.
• Back up a folder. Choose what, where and how often. A backup only copies, and when a file has changed, the older version is kept too.
• Keep two folders the same. This is called sync. It also deletes what the other folder doesn't have, so Airclone warns you first and offers a trial run that changes nothing.
• Encrypt files and their names before they are uploaded, so that they can't be read without your password.
• Open your Airclone in the browser of another device. This is off until you turn it on, and it always asks for a password.

Backups and syncs can run on a schedule while Airclone is open. It can also stay in the menu bar without a window. A run that was missed starts once, the next time you open Airclone.

CAREFUL WITH YOUR FILES
When you paste or drop a file and one with that name is already there, you choose: skip it, replace it, or keep both. Files you delete on your Mac go to the Trash. In a cloud they are deleted for good, so there Airclone asks first.

YOUR FILES STAY YOURS
There is no Airclone account, no advertising and no tracking. Your files go directly between your Mac and the clouds you use, never through us, and your sign-ins stay on your Mac.

Airclone can only open the folders you choose. You add a folder once, in the standard macOS panel, and Airclone remembers it.

BUILT ON RCLONE
The copying is done by rclone, a well-known open-source program that is normally used by typing commands. It is built into the app, so there is nothing else to install, and you don't need to know any commands. Airclone is an independent companion to rclone and is not affiliated with, sponsored by, or endorsed by the rclone project.

ABOUT THIS VERSION
This is the Mac App Store edition, which runs inside Apple's App Sandbox. Using a cloud as a disk, and packing or unpacking archives such as .zip, are not available here, because the sandbox does not allow what they need. A direct-download edition with those features is available from the Airclone website.

HELP
The user guide is on our website: https://airclone.app/guide/

Airclone is made by Gigaion, LLC. It is not made by, or connected with, Microsoft.
```

## Keywords (100 max, comma-separated)

**Use this one** (96 characters). It leaves out "cloud", "file" and "manager", which the
subtitle already has, to make room for other words:

```
storage,sync,backup,transfer,copy,photos,server,nas,s3,webdav,sftp,ftp,smb,remote,folder,encrypt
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

The website, support and privacy addresses are the blocks below. Support has to lead to a page with a real way to
contact us, which the guide's start page has.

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

To try it without configuring a real cloud account: no folder of the Mac is listed at first, which is deliberate — a sandboxed build seeds no folders of its own, because under the sandbox the home directory is redirected into the app's container and a seeded entry would point somewhere that is not the user's folder. Open the "New" menu and choose "Add a folder to the navigation pane…" to grant access to any folder through the standard macOS panel, then browse, copy and move files within it — this exercises the same transfer engine used for cloud remotes.

To try a cloud remote, open the "New" menu, choose "Add a remote…" and pick any provider; the app walks through that provider's normal setup.

On code execution (guidelines 2.5.2 / 4.7): this build spawns no processes and downloads no code. The rclone engine is statically bundled and runs in-process, which is why mounting a cloud as a disk and archive create/extract are absent from this edition.

On the com.apple.security.network.server entitlement (guideline 2.4.5): it is used for an internal loopback bridge, for signing in to a cloud, and for one optional feature. The bridge: the embedded rclone library exposes a JSON-RPC interface and cannot hand raw file bytes to the app, so image previews, thumbnails, video and audio playback and the PDF viewer stream through a small HTTP endpoint inside the app's own process. It binds InternetAddress.loopbackIPv4 on an ephemeral port, is bound to 127.0.0.1 only, and each request carries a per-session Authorization token. App Sandbox requires this entitlement to call listen() at all, loopback included; without it the build has no previews, thumbnails, media playback or PDF viewer. rclone's own "serve" feature, which does expose a real network server, is deliberately disabled in this build and unreachable by the user. Signing in: while the user signs in to a provider in the browser, the engine listens on 127.0.0.1:53682 for the provider's redirect, and stops afterwards. The optional feature is the Web UI (Settings, Remote access): off by default, it lets the user open their own Airclone in a browser, with a password. It listens on this Mac only unless the user chooses to allow other devices on their network.
```

⚠️ Do **not** mention the command console in these notes, and do not include it in a
screenshot.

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
