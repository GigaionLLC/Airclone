# Microsoft Store — listing details (English, United States)

Paste-ready copy for Partner Center → Store listing. The Microsoft Store release
is **paid**, so this copy does NOT claim the app is free / no-paywall. Windows-
desktop-focused (no mobile/enterprise details). Includes the rclone non-affiliation
line to avoid trademark/impersonation rejections.

⚠️ **This file is what the Store gets.** Every submission sends the blocks below
(`tool/store_submit.py`, from `main`): description, short description, features,
keywords, copyright and license terms, and the pictures in `screenshots/` with their
captions from [`screenshot-captions.txt`](screenshot-captions.txt). So whatever is on
`main` when a version is submitted is what customers read. Each field is the **first**
fenced block after its heading; do not rename the headings. "What's new" comes from
[`../store-release-notes.txt`](../store-release-notes.txt). Check the files with
`python tool/msstore_listing.py`.

**Not sent, because Microsoft does not take them from the API:** the website, support
and privacy policy addresses. Change them by hand in Partner Center → **Properties**.
Also by hand: "Developed by", the system requirements and the two store logos.

> **DO NOT reorder the first two lines of the Description.** Store policy
> **10.2.4.1** requires any dependency on non-integrated software to be disclosed
> *within the first two lines*, and certification failed us on 2026-07-29 for an
> undisclosed **VC++** dependency. The runtime has shipped app-local since v0.5.5;
> line 2 keeps the reviewer from having to take that on faith.
>
> ⚠️ **Using a cloud as a drive is left out on purpose.** It works only with WinFsp,
> which the user installs separately. Whoever adds it to any block must also name
> WinFsp in line 2, because the same policy applies.
>
> ⚠️ **Removal and schedules in the MSIX are still not settled in 1.2.0** (policy
> **10.2.7**). The Store package never runs the Inno uninstaller, so:
> - A task that may run with Airclone closed is registered in Task Scheduler under
>   `Airclone\` (`app/lib/src/state/windows_task_scheduler.dart`), and nothing removes
>   it on uninstall. Deleting the task in Airclone does. **REMOVING AIRCLONE** says so.
> - Nobody has recorded a background run firing from inside `WindowsApps`, and that
>   path changes with every update. So the copy promises schedules with Airclone in
>   the tray, not with Airclone closed. Test it on a packaged install before saying more.
> - Windows keeps files a packaged app newly creates in AppData in a private place and
>   deletes them on uninstall ([Microsoft](https://learn.microsoft.com/en-us/windows/msix/desktop/desktop-to-uwp-behind-the-scenes)).
>   That should include an `rclone.conf` that Airclone made, so the old promise that the
>   file "is never touched" is gone. Not yet tested on a real install.

---

## Description

```
Airclone puts all your clouds in one file manager, next to the files on your PC.
Nothing else has to be installed for what is described here: the full rclone engine and the Microsoft Visual C++ runtime files are included in the app.

Open Google Drive, OneDrive, Dropbox, Amazon S3, your own server and many others, more than 70 storage services in all, and copy files from one to another. Airclone looks and works like the file manager you already know, and it runs on your own PC.

PICK THE STYLE YOU KNOW
You choose a style the first time you open Airclone. You can change it any time in Settings.
• Windows Style, like Windows Explorer: tabs at the top, the usual buttons below them, and your folders and clouds on the left.
• macOS Style, like Finder: a side bar, round buttons, and folders side by side in columns.
• Linux Style, like Nautilus: one slim bar with the path in the middle, and little else in the way.
Every style has a light and a dark version.

WHAT YOU CAN DO
• Copy from one cloud to another. Drag files across, or copy and paste them. Two folders fit side by side in one window.
• Look before you download. Pictures, PDFs, videos and music open inside Airclone, and photos and videos show as small pictures in the list.
• Back up a folder. Choose what, where and how often. A backup only copies, and when a file has changed, the older version is kept too.
• Keep two folders the same. This is called sync. It also deletes what the other folder doesn't have, so Airclone warns you first and offers a trial run that changes nothing.
• Let it work on a schedule. Airclone can stay in the tray without a window and start your backups and syncs at the time you set.
• Encrypt files and their names before they are uploaded, so that they can't be read without your password.
• Pack and unpack archives such as .zip, also in a cloud.
• Open your Airclone in the browser of another device. This is off until you turn it on, and it always asks for a password.
• If you know rclone, there is a console for its commands.

CAREFUL WITH YOUR FILES
When you paste or drop a file and one with that name is already there, you choose: skip it, replace it, or keep both. Files you delete on your PC go to the Recycle Bin. In a cloud they are deleted for good, so there Airclone asks first.

YOUR FILES STAY YOURS
There is no Airclone account, no advertising and no tracking. Your files go directly between your PC and the clouds you use, never through us, and your sign-ins stay on your PC.

BUILT ON RCLONE
The copying is done by rclone, a well-known open-source program that is normally used by typing commands. With Airclone you don't need to know any of them. Airclone is an independent companion to rclone and is not affiliated with, sponsored by, or endorsed by the rclone project.

HELP
The user guide is on our website: https://airclone.app/guide/

REMOVING AIRCLONE
Uninstall it in Windows Settings, like any other app. If you set up backups or other tasks with a schedule, delete those tasks in Airclone first, or Windows can keep their entries in Task Scheduler. If you want to use your cloud connections again later, export them first in Airclone's settings.

Airclone is made by Gigaion, LLC. It is not made by, or connected with, Microsoft, Apple or the GNOME project.
```

## What's new in this version

Every submission fills this field from
[`../store-release-notes.txt`](../store-release-notes.txt), the same short text the other
stores get. The block below is only used if someone pastes it into a **staged** draft.

```
Choose how Airclone looks: Windows Style, macOS Style or Linux Style. Airclone asks once when it starts, and you can change it any time in Settings → Appearance.

SAFER WITH YOUR FILES
• Deleting a link to a folder on your PC no longer empties the real folder.
• Deleting from a search, or from Find duplicates, removes exactly the file you picked.
• Replacing a file keeps the old one until the new one has arrived.
• Files you delete on your PC go to the Recycle Bin.

ALSO NEW
• The list of transfers opens when you start one. You can turn that off.
• A new folder on S3 and similar storage stays there, also while it is empty.
• The newest rclone, 1.76.1, is included.

GOOGLE DRIVE AND GOOGLE PHOTOS
From April 1, 2027, Google will limit the sign-in that all apps with rclone share. It will be slow and often fail. A sign-in of your own avoids this, and Airclone shows you the steps.

Full release notes: https://github.com/GigaionLLC/Airclone/releases
```

## Short description (<= 270 chars)

```
All your clouds in one file manager, next to the files on your PC. Open Google Drive, OneDrive, Dropbox and many more, copy from one to another, and back up your folders. Choose Windows, macOS or Linux Style. No Airclone account, no tracking.
```

## Product features (one per line)

```
All your clouds in one file manager, next to the files on your PC
More than 70 storage services, such as Google Drive, OneDrive, Dropbox and Amazon S3
Three styles to choose from: Windows Style, macOS Style and Linux Style
Light and dark version of every style
Copy and move files from one cloud to another
Two folders side by side in one window
Pictures, PDFs, videos and music open inside the app
Small pictures of your photos and videos, also in a cloud
Folder backup that only copies and keeps older versions of changed files
Sync with a warning and a trial run that changes nothing
Backups and syncs on a schedule, with Airclone in the tray
Asks before a pasted or dropped file replaces another one
Files deleted on your PC go to the Recycle Bin
Encrypts files and their names before upload, if you want
Packs and unpacks archives such as .zip
Can be opened in the browser of another device, with a password
Console for rclone commands
No Airclone account, no advertising, no tracking
rclone engine and Visual C++ runtime files included
```

## Keywords (up to 7)

```
cloud file manager
cloud storage
cloud sync
cloud backup
file transfer
rclone
S3 SFTP WebDAV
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

## Copyright and trademark info

```
© 2026 Gigaion, LLC. Airclone is an independent companion to rclone and is not affiliated with, sponsored by, or endorsed by the rclone project.
```

## Applicable license terms (required)

```
Airclone is open-source software licensed under the GNU Affero General Public License, version 3 (AGPLv3). Full terms: https://github.com/GigaionLLC/Airclone/blob/main/LICENSE
```

## Developed by

```
Gigaion, LLC
```

## Additional system requirements (optional — Minimum hardware)

```
Windows 10 version 1809 or later (64-bit)
```

## Images (in docs/store/windows/)

- Store logo — 1:1 Box art (required): `store-boxart-1080.png` (use the 1080, not the soft 2160 upscale).
- Store logo — 2:3 Poster (recommended): `store-poster-720x1080.png`.
- Screenshots (sent with every submission, in order of name): `screenshots/01-dual-pane-browse.png` … `05-native-skins.png`.
  Excluded `thumbnails-grid` — its thumbnails are placeholder gradient swatches.
