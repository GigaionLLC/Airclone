# Choose the rclone engine version

Airclone 1.5.0 includes rclone 1.76.1. On a direct Windows, macOS or Linux download, open **Settings → Engine → rclone engine version** to choose the current version, one of the last three earlier series, or a beta. The earlier choices are 1.75.2 (October 9, 2026), 1.74.4 (July 8, 2026) and 1.73.5 (April 19, 2026). Choose an earlier version only when it helps with a specific cloud or workflow. The choice is remembered by series.

An earlier version downloads only when you choose it. Airclone fetches it from `downloads.rclone.org` over HTTPS, checks its SHA256 against the value included in Airclone, then asks the program to report its exact version. If the download fails or you are offline, the running engine stays in place. If the chosen program is later missing or cannot start, Airclone goes back to the current stable engine and shows a message. A scheduled run, the command line and Assistant access use the same chosen engine.

**Older rclone versions have known security holes fixed in later releases.** Airclone warns you before the switch and keeps a note in Settings while an older version runs. Extracting an archive is off below 1.76.1: older versions stop a good archive at Airclone's size limit, and the oldest ones could write outside the destination folder. Airclone saves a config backup before changing engines.

### Links and two-way sync on an older version

rclone 1.76.0 and 1.76.1 closed ways in which work through a link could reach outside the folder you chose. So below 1.76.1 Airclone does nothing to a link on this computer, or through one. These are refused, with a message that says how to get back:

- Deleting, moving, renaming, replacing or copying a link, or anything reached through a linked folder.
- Deleting, syncing, copying or moving a folder that has a link anywhere in it, or cannot be read through to find out. That includes the folder you copy into, so copying into a large folder that holds a link somewhere is refused too.
- Every two-way sync, also between two clouds.
- The same from the console, from a scheduled run, the command line and Assistant access.

Files and folders without links work as usual, and so do clouds. Links on an SFTP server are handled as on 1.76.1. A drive that you mount writes through your system, which these checks do not see.

From the console, the command line and saved commands, only commands that just read are run below 1.76.1: about, cat, check, cryptcheck, hashsum, help, listremotes, ls, lsd, lsf, lsjson, lsl, md5sum, sha1sum, size, tree and version, with the command first, no switch that writes a file and no `--rc` switch.

Looking through a folder for links takes at most 30 seconds, and Stop ends it. A folder that is not done by then is refused.

**Do not use an older version on folders that other people can write to.** Airclone looks before rclone acts, and a link put there in between gets past it. So does everything else that "known security holes" stands for.

A scheduled two-way task does not run below 1.76.1. Its history says so once, and it runs by itself after you go back.

### A downloaded engine is checked every time

Before Airclone starts a downloaded rclone, it compares the program with a SHA256 that is in the app. If the file has changed, it is not started and not deleted: Airclone says so, goes back to the current version, and you can choose the older one again to download it anew. The check is made once for each file while Airclone runs, and again when the file changes. For a beta nothing is fixed in advance, so Airclone compares with the hash it noted at the download: that finds a damaged or swapped file, but not someone who can also change that note. The engine that comes with Airclone, a program of your own and the engines inside the Android app are not checked this way.

A cloud set up with a newer backend may not open in an older rclone. Airclone names configured clouds it knows the chosen version cannot open before the switch: KDrive and Dosya on all three older versions, and Huawei Drive on 1.73.5. Other newer options may be missing from older versions. Switch back to the current version to use them.

On Android, the APKs from the Releases page carry all four versions, and Google Play downloads an earlier one when you pick it (about 25 to 35 MB). F-Droid has the current one only. There is no beta on Android.

The Microsoft Store and Mac App Store builds, iPhone and iPad, Flathub and F-Droid show the engine version they run but have no version selector. Their engine arrives with the app or store update. A beta remains available only where Airclone already permits it; see [Trying a beta of rclone](getting-started.md#trying-a-beta-of-rclone).
