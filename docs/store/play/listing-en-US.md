# Google Play — default store listing (en-US)

Paste-ready copy for the Play Console "Create default store listing" form.
Feature-first so it matches the screenshots; includes an rclone non-affiliation
line to avoid trademark/impersonation rejections.

⚠️ **Nothing pushes this text.** [`play-images.yml`](../../../.github/workflows/play-images.yml)
writes **images only** — it cannot change a word of the listing. Editing this file
therefore does not change the live listing; someone has to paste the block into
Play Console → Store listing. Assume the live text is whatever was last pasted, not
what is written here, and re-paste after any correction.

**Pending paste as of 2026-12-23:** name, short and full description, rewritten for
1.2.0. Paste them together with the new pictures. Keep each paragraph on one line:
Play shows a line break exactly where the block has one.

Claims that must not come back:

- **MDM, policy controls, audit logging.** None of them exists in the Android app.
  This is the class of claim that earns an "Unusable Feature" finding
  (`hardening-audit-2026-07-15.md` H-17).
- **Pausing a running transfer.** Only the *queue* can be paused (`jobs_panel.dart`).
- **"Encrypted" thumbnails.** Without a config password the key comes from the name of
  the remote, which `cache_crypto.dart` itself calls obfuscation only.

Before pasting, check Play Console → **Data safety** against the copy: the app reads
the camera roll and copies it to storage the user chose. The form belongs to
[`dev/google-play-store.md`](../../../dev/google-play-store.md). Photo backup uses the
All-files-access grant the app already asks for; nothing here may imply another one.

---

## App name  (max 30 chars)

```
Airclone – Cloud File Manager
```

Recommended (29 characters): most people do not know the name Airclone, and this says
what it is. It is also close to the name in the Microsoft Store. The plain alternative:

```
Airclone
```

## Short description  (max 80 chars)

```
All your clouds in one file manager. Copy between them and back up your photos.
```

(Leads with what the user does, not the app name. rclone is explained in the full text.)

## Full description  (max 4000 chars)

```
Airclone puts all your clouds in one file manager, next to the files on your device. Open Google Drive, OneDrive, Dropbox, Amazon S3, your own server and many others, more than 70 storage services in all, and copy files from one to another. It looks and works like the file manager you know from your computer, and it runs on your own phone, tablet or TV.

PICK THE STYLE YOU KNOW
You choose a style the first time you open Airclone. You can change it any time in Settings.
• Windows Style, arranged like Windows Explorer
• macOS Style, arranged like Finder
• Linux Style, arranged like Nautilus
Each one is made for phones, tablets and Android TV, and has a light and a dark version.

BACK UP YOUR PHOTOS
Choose a cloud, and Airclone copies your camera roll there by itself, in the background. It uses Wi-Fi only unless you change that, and you decide whether videos go along. It only copies: nothing on your phone is moved or deleted. Android decides the exact moment, so a backup can start a little late.

WHAT YOU CAN DO
• Copy and move files from one cloud to another. Transfers go on while you use other apps, and you see progress, speed and time left.
• Look before you download. Pictures, PDFs, videos and music open inside Airclone, and photos and videos show as small pictures in the list.
• Back up a folder. Choose what, where and how often. When a file has changed, the older version is kept too.
• Keep two folders the same. This is called sync. It also deletes what the other folder doesn't have, so Airclone warns you first and offers a trial run that changes nothing.
• Encrypt files and their names before they are uploaded, so that they can't be read without your password.
• Pack and unpack archives such as .zip.
• Open a file in another app, or share it.
• Open two folders side by side on a tablet with a wide enough screen.

CAREFUL WITH YOUR FILES
When you paste a file and one with that name is already there, you choose: skip it, replace it, or keep both. Airclone asks before it deletes, because on a phone and in a cloud files are deleted for good.

YOUR FILES STAY YOURS
There is no Airclone account, no advertising and no tracking. Your files go directly between your device and the clouds you use, never through us, and your sign-ins stay on your device.

ABOUT THE FILE ACCESS PERMISSION
Airclone asks for access to all files so that it can show the storage of your device and back up the folders you choose. Your clouds work without it.

BUILT ON RCLONE
The copying is done by rclone, a well-known open-source program that is normally used by typing commands. It is included, so there is nothing else to install, and you don't need to know any commands. Airclone is an independent companion to rclone and is not affiliated with, sponsored by, or endorsed by the rclone project.

HELP
The user guide is on our website: https://airclone.app/guide/

Airclone is open-source software (AGPLv3). Airclone is made by Gigaion, LLC. It is not made by, or connected with, Microsoft, Apple or the GNOME project.
```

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

---

## Screenshot checklist (the actual blocker for the rejection)

- [x] Thumbnail/gallery screenshots are BACK. The gradient swatches that read as placeholder
      images are gone — `IMG_0100–0105.jpg` are now real CC0 photographs (provenance in
      `../DEMO-MEDIA-PROVENANCE.md`), so the gallery shot ships on phone and both tablet sizes.
- [x] Tablet screenshots are framed + captioned exactly like the phone ones — same generator
      (`dev/store/gen_store_shots.py`), same gradient, same caption band.
- [x] The set grew from 2 phone / 3 per tablet to **8 phone / 6 per tablet**.
- [x] **Demo remotes no longer look fabricated.** They were named after real providers while
      their subtitle read `webdav` — "Google-Drive · webdav" — the same credibility smell as the
      placeholder images. The backing has to be webdav (the emulator reaches a host
      `rclone serve webdav`), so the remotes are now named for something that type is plausible
      for: **Home-NAS**, **Studio-Drive**, **Archive-Backups**. All 14 screenshots re-shot.
- [x] Assets are uploaded from this repo, not through the Console's "Add assets"
      button (which opens a native file dialog nothing but a human at that machine can
      drive). Run Actions → **Play Store listing images**
      ([`play-images.yml`](../../../.github/workflows/play-images.yml)), one run per
      image type, with `replace: true` — Play **appends** otherwise and leaves
      duplicates — and `mode: report` before `mode: apply`. Slot-to-folder pairs are in
      [`store-ready/MANIFEST.md`](store-ready/MANIFEST.md).
- [ ] Send the draft. The workflow writes **images only** and Play holds the change as
      a draft until someone reviews and sends it — and the text above still has to be
      pasted into the Console by hand.
