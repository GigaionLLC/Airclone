# Microsoft Store — listing details (English, United States)

The texts of the page in the Microsoft Store. The Microsoft Store release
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
> ⚠️ **Line 2 also names WinFsp**, because the app offers to use a cloud as a drive and
> that needs a driver from someone else. The notes for the testers say so too
> ([D2](../../../dev/windows-signing-and-store.md)). No other block may praise the feature
> without naming WinFsp.
>
> ⚠️ **These texts are for 1.2.1.** Do not send them with an older version: Split, moving
> pins, the Console button and Open in Terminal are not in 1.2.0.
>
> ⚠️ **REMOVING AIRCLONE depends on the trial on a real Windows, see the release list**
> (policy **10.2.7**). The Store package never runs an uninstaller of ours. From 1.2.1 its
> scheduled tasks have an end date, and Windows deletes them after it, at most six months
> after the app is gone. A trial with a small test program in a package passed on a GitHub
> Windows machine on 2026-12-24 (run 51580254860): the task was gone after its end date, and a
> new `rclone.conf` lay in the package's own folder and went with it. Only files that the app
> makes new are kept there ([Microsoft](https://learn.microsoft.com/en-us/windows/msix/desktop/desktop-to-uwp-behind-the-scenes)),
> so the text says "may". Airclone's own package has not been tried: install it, make a
> task, uninstall it, before you submit this paragraph.
>
> ⚠️ **Schedules are promised with Airclone in the tray only.** 1.2.1 starts its tasks in a
> way that also works after an update. The test program of that trial could write such a task and
> was started by it; the packaged Airclone has not been seen doing it while closed. Say more
> only after that was seen.

**Words that stay out of every block:** "free", the GitHub releases page or any download
outside the Store (policy 10.2.5), and in the search terms the names of other products,
such as rclone or S3 (policy 10.1.3).

---

## Description

(The paragraph REMOVING AIRCLONE depends on the trial on a real Windows, see the release list.)

```
Airclone puts all your clouds in one file manager, next to the files on your PC.
The full rclone engine and the Microsoft Visual C++ runtime files are included in the app. Only the extra feature of using a cloud as a drive needs WinFsp, which you install yourself.

Open Google Drive, OneDrive, Dropbox, Amazon S3, your own server and many others, more than 70 storage services in all, and copy files from one to another. Airclone looks and works like the file manager you already know, and it runs on your own PC.

PICK THE STYLE YOU KNOW
You choose a style the first time you open Airclone. You can change it any time in Settings.
• Windows Style, in the manner of Windows Explorer: tabs at the top, the usual buttons below them, and your folders and clouds on the left.
• macOS Style, in the manner of the Mac: a side bar, round buttons, and folders side by side in columns.
• Linux Style, in the manner of the GNOME desktop: one slim bar with the path in the middle, and little else in the way.
Each one has a light and a dark version.

WHAT YOU CAN DO
• See two folders at once. Press Split, and they stand side by side in one window.
• Copy from one cloud to another. Drag files across, or copy and paste them. You see progress, speed and time left, and you can stop a copy.
• Keep your favorite folders at hand. Drop a folder on the side bar to pin it there, and put your pins in the order you like.
• Look before you download. Pictures, PDFs, videos and music open inside Airclone, and photos and videos show as small pictures in the list.
• Back up a folder. Choose what, where and how often. A backup only copies, and when a file has changed, the version before it is kept too.
• Keep two folders the same. This is called sync. It also deletes what the other folder doesn't have, so Airclone warns you first and offers a trial run that changes nothing.
• Let it work on a schedule. Turn on the tray in Settings, and when you close the window, Airclone keeps running as a small icon next to the clock. It starts your backups and syncs at the time you set.
• Encrypt files and their names before they are uploaded, so that they can't be read without your password.
• Pack and unpack archives such as .zip, also in a cloud.
• Open your Airclone in the browser of another device. This is off until you turn it on, and it always asks for a password.
• If you know rclone, there is a Console button for many of its commands. Open in Terminal opens a folder of your PC in Windows Terminal or PowerShell.

CAREFUL WITH YOUR FILES
When you paste or drop a file and one with that name is already there, you choose: skip it, replace it, or keep both. Files you delete on your PC go to the Recycle Bin. Where that is not possible, Airclone asks first. It also asks before it deletes in a cloud, because it cannot bring a file back from there. Some clouds keep it in their own trash for a while.

YOUR FILES STAY YOURS
There is no Airclone account, no advertising and no tracking. Your files go directly between your PC and the clouds you use, never through us, and your sign-ins stay on your PC.

GOOD TO KNOW ABOUT GOOGLE DRIVE
From April 2027, Google Drive and Google Photos will work well only with a sign-in of your own. Making one takes about ten minutes on a computer, and our guide shows every step.

BUILT ON RCLONE
The copying is done by rclone, a well-known open-source program that is normally used by typing commands. With Airclone you don't need to know any of them. Airclone is an independent companion to rclone and is not affiliated with, sponsored by, or endorsed by the rclone project.

HELP
The user guide is on our website: https://airclone.app/guide/

REMOVING AIRCLONE
Uninstall it in Windows Settings, like any other app. This removes the app and the settings it saved. If you set up your clouds in this version, export your configuration first: Windows may delete it together with the app. If you let Airclone run tasks while it is closed, turn that off before you uninstall; otherwise Windows deletes those scheduled tasks by itself within six months.

Airclone is made by Gigaion, LLC. It is not made by, or connected with, Microsoft, Apple, the GNOME project or the companies whose clouds it opens.
```

## What's new in this version

Every submission fills this field from
[`../store-release-notes.txt`](../store-release-notes.txt), the same short text the other
stores get. The block below is only used if someone pastes it into a **staged** draft. It has
what is only true on Windows. Its part about scheduled tasks depends on the same trial as
REMOVING AIRCLONE.

```
TWO FOLDERS AT ONCE
• The new Split button shows two folders side by side in one window, in every style.
• "Open on the other side" is in the menu of every folder.

YOUR SIDE BAR
• Drop a folder on the side bar to pin it there.
• Pins, clouds and whole groups can be put in the order you like.

ALSO NEW
• A Console button opens a console for many rclone commands below your files.
• Open in Terminal opens a folder of your PC in Windows Terminal or PowerShell.
• A USB stick shows up soon after you plug it in.

SAFER WITH YOUR FILES
• On an SFTP server, deleting, moving or syncing a folder no longer empties another folder that a link in it leads to.
• A copy tells you which links it left out.

SCHEDULED TASKS
Open Airclone once after this update, so that your scheduled tasks keep running while it is closed. Tasks run then only if "Also run while Airclone is closed" is switched on for them.
```

## Short description (<= 270 chars)

```
All your clouds in one file manager, next to the files on your PC. Open Google Drive, OneDrive, Dropbox and many more, copy from one to another, and back up your folders. Choose Windows Style, macOS Style or Linux Style. No Airclone account, no tracking.
```

## Product features (one per line)

```
All your clouds in one file manager, next to the files on your PC
More than 70 storage services, such as Google Drive, OneDrive, Dropbox and Amazon S3
Three styles to choose from: Windows Style, macOS Style and Linux Style
Light and dark version of every style
Copy and move files from one cloud to another
Split button: two folders side by side in one window
Pin folders on the side bar and put them in the order you like
Pictures, PDFs, videos and music open inside the app
Small pictures of your photos and videos, also in a cloud
Folder backup that only copies and keeps the previous version of a changed file
Sync with a warning and a trial run that changes nothing
Backups and syncs on a schedule, with Airclone as a small icon next to the clock
Asks before a pasted or dropped file replaces another one
Files deleted on your PC go to the Recycle Bin
Encrypts files and their names before upload, if you want
Packs and unpacks archives such as .zip
Can be opened in the browser of another device, with a password
Console button for many rclone commands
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
file manager
SFTP WebDAV FTP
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
- Screenshots (sent with every submission, in order of name): everything in `screenshots/`, with
  the captions of [`screenshot-captions.txt`](screenshot-captions.txt).
