# Choose the rclone engine version

Airclone 1.5.0 includes rclone 1.76.1 and the last three earlier series: 1.75.2 (October 9, 2026), 1.74.4 (July 8, 2026) and 1.73.5 (April 19, 2026). Open **Settings → Engine → rclone engine version** to choose one. Choose an earlier version only when it helps with a specific cloud or workflow. The choice is remembered by series.

The engines come inside the app:

- **Direct Windows, macOS and Linux downloads, and the Microsoft Store build:** all four programs and libraries are inside the app and the choice takes effect at once.
- **Mac App Store:** all four libraries are inside the app. A different version takes effect after Airclone restarts, because one engine library runs for each start of the app. The app is about 159 MB larger zipped with all four (about 260 MB instead of 101 MB).
- **iPhone and iPad:** all four engine libraries are inside the app. A different version takes effect after Airclone restarts. The app is about 66 MB larger with all four (about 115 MB instead of 49 MB, unsigned).
- **Android:** the APKs from the Releases page carry all four versions; Google Play delivers an earlier one when you pick it (about 25 to 35 MB). F-Droid has the current one only.

If the chosen engine is missing or cannot start, Airclone goes back to the current stable engine and shows a message. A scheduled or background run uses the same chosen engine. A beta remains available only where Airclone already permits it; see [Trying a beta of rclone](getting-started.md#trying-a-beta-of-rclone).

**Older rclone versions have known security holes fixed in later releases.** Airclone warns you before the switch and keeps a note in Settings while an older version runs. Extracting an archive is off below 1.76.1: older versions stop a good archive at Airclone's size limit, and the oldest ones could write outside the destination folder. Airclone saves a config backup before changing engines.

### Links and two-way sync on an older version

rclone 1.76.0 and 1.76.1 closed ways in which work through a link could reach outside the folder you chose. So below 1.76.1 Airclone does nothing to a link on this computer, or through one. These are refused, with a message that says how to get back:

- Deleting, moving, renaming, replacing or copying a link, or anything reached through a linked folder.
- Deleting, syncing, copying or moving a folder that has a link anywhere in it, or cannot be read through to find out. That includes the folder you copy into, so copying into a large folder that holds a link somewhere is refused too.
- Every two-way sync, also between two clouds.
- The same from the console and from a scheduled or background run.

Files and folders without links work as usual, and so do clouds. Links on an SFTP server are handled as on 1.76.1. A drive that you mount writes through your system, which these checks do not see.

From the console and saved commands, only commands that just read are run below 1.76.1: about, cat, check, cryptcheck, hashsum, help, listremotes, ls, lsd, lsf, lsjson, lsl, md5sum, sha1sum, size, tree and version, with the command first, no switch that writes a file and no `--rc` switch.

Looking through a folder for links takes at most 30 seconds, and Stop ends it. A folder that is not done by then is refused.

**Do not use an older version on folders that other people can write to.** Airclone looks before rclone acts, and a link put there in between gets past it. So does everything else that "known security holes" stands for.

A scheduled two-way task does not run below 1.76.1. Its history says so once, and it runs by itself after you go back.

### An included engine is checked every time

On a computer, the files in the app's `engines` folder are checked against the SHA256 values in `engines.json` before they are used. A downloaded beta is compared with the hash noted at the download: that finds a damaged or swapped file, but not someone who can also change that note. Your own rclone program is not checked by Airclone.

On the Mac App Store, iPhone and iPad the engines are part of the signed app bundle. Apple checks the signature of the app and of every framework in it, so Airclone does not store a hash of their bytes: Apple re-signs the frameworks when the app is uploaded, which changes them. Airclone checks that the listed library is there and that the engine reports the chosen version when it starts. The engines inside the Android app are protected by the package signature in the same way.

A cloud set up with a newer backend may not open in an older rclone. Airclone names configured clouds it knows the chosen version cannot open before the switch: KDrive and Dosya on all three older versions, and Huawei Drive on 1.73.5. Other newer options may be missing from older versions. Switch back to the current version to use them.

On Android, the APKs from the Releases page carry all four versions, and Google Play downloads an earlier one when you pick it (about 25 to 35 MB). F-Droid has the current one only. There is no beta on Android.

The Flathub and F-Droid builds show the engine version they run but have no version selector. Their engine arrives with the app or store update. A beta remains available only where Airclone already permits it; see [Trying a beta of rclone](getting-started.md#trying-a-beta-of-rclone).
