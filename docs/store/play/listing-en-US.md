# Google Play — default store listing (en-US)

The page Google Play shows, for the Android app. **This file is what gets sent**, with the
pictures beside it: Actions → **Play Store page (texts and pictures)**
([`play-listing.yml`](../../../.github/workflows/play-listing.yml)). Run it with `report`
(changes nothing), then `validate` (Google checks it, nothing is kept), then `apply`.
Details: [`dev/google-play-store.md`](../../../dev/google-play-store.md).

Keep each paragraph on one line: Play shows a line break exactly where the block has one.
The line about the rclone project is there to avoid a rejection for using its name.

Claims that must not come back:

- **MDM, policy controls, audit logging.** None of them exists in the Android app.
  This is the class of claim that earns an "Unusable Feature" finding
  (`hardening-audit-2026-07-15.md` H-17).
- **Photo backup without the file access permission.** It reads DCIM as a folder, so it needs it.
- **Pausing a running transfer.** Only the *queue* can be paused (`jobs_panel.dart`).
- **A history of versions.** A folder backup keeps one older version of a file (`.replaced`), not all.
- **"Encrypted" thumbnails.** Without a config password the key comes from the name of
  the remote, which `cache_crypto.dart` itself calls obfuscation only.
- **Both rclone versions inside the Play app.** The base app carries the current one; Google
  Play delivers the older one as an on-demand module when the user chooses it. Say that you
  can choose between the two newest rclone versions, not that both are installed.

Before sending a changed text, check Play Console → **Data safety** against the copy: the app reads
the camera roll and copies it to storage the user chose. The form belongs to
[`dev/google-play-store.md`](../../../dev/google-play-store.md). Photo backup uses the
All-files-access grant the app already asks for; nothing here may imply another one.

---

## App name  (max 30 chars)

```
Airclone – Cloud File Manager
```

(29 characters. Most people do not know the name Airclone, and this says what it is. It
is also close to the name in the Microsoft Store.)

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
• Windows Style, in the manner of Windows Explorer
• macOS Style, in the manner of the Mac
• Linux Style, in the manner of the GNOME desktop
Each one has its own form for phones, tablets and Android TV, and a light and a dark version.
The older Airclone look is gone. If you used it, Airclone opens in Windows Style; nothing else in your settings changes.

BACK UP YOUR PHOTOS
Choose a cloud, and Airclone copies your camera roll there by itself, in the background. It uses Wi-Fi only unless you change that, and you decide whether videos go along. It only copies: nothing on your phone is moved or deleted. Android decides the exact moment, so a backup can start a little late.

WHAT YOU CAN DO
• Copy and move files from one cloud to another. Transfers go on while you use other apps, and you see progress, speed and time left. The files go through your device, so use Wi-Fi for large ones.
• Look before you download. Pictures, PDFs, videos and music open inside Airclone, and photos and videos show as small pictures in the list.
• Back up a folder. Choose what, where and how often. When a file has changed, the version before it is kept too.
• Keep two folders the same. This is called sync. It also deletes what the other folder doesn't have, so Airclone warns you first and offers a trial run that changes nothing.
• Encrypt files and their names before they are uploaded, so that they can't be read without your password.
• Pack and unpack archives such as .zip.
• Open a file in another app, or share it.
• Open two folders side by side on a tablet with a wide enough screen.

CAREFUL WITH YOUR FILES
When you paste a file and one with that name is already there, you choose: skip it, replace it, or keep both. Airclone asks before it deletes, because it cannot bring a file back.

YOUR FILES STAY YOURS
There is no Airclone account, no advertising and no tracking. Your files go directly between your device and the clouds you use, never through us, and your sign-ins stay on your device.

ABOUT THE FILE ACCESS PERMISSION
Airclone asks for access to all files so that it can show the storage of your device and back up your photos and the folders you choose. You can browse your clouds without it.

GOOD TO KNOW ABOUT GOOGLE DRIVE
From April 2027, Google Drive and Google Photos will work well only with a sign-in of your own. Making one takes about ten minutes on a computer, and our guide shows every step.

BUILT ON RCLONE
The copying is done by rclone, a well-known open-source program that is normally used by typing commands. It is included, so there is nothing else to install, and you don't need to know any commands. You can choose between the two newest rclone versions in Settings; the older one is downloaded when you choose. Airclone is an independent companion to rclone and is not affiliated with, sponsored by, or endorsed by the rclone project.

HELP
The user guide is on our website: https://airclone.app/guide/

Airclone is open-source software (AGPLv3). Airclone is made by Gigaion, LLC. It is not made by, or connected with, Microsoft, Apple, the GNOME project or the companies whose clouds it opens.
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

(The website address is sent. The other two are not: Google has no field for them here.
A person sets the privacy address in Play Console → App content → Privacy Policy.)

---

## Pictures

What each picture shows, and which ones were left out and why:
[`store-ready/MANIFEST.md`](store-ready/MANIFEST.md) and [`tv/MANIFEST.md`](tv/MANIFEST.md).
