# Choose the rclone engine version

Airclone offers rclone 1.76.1 and the last three earlier series on Windows, macOS, Linux and Android: 1.75.2 (October 9, 2026), 1.74.4 (July 8, 2026) and 1.73.5 (April 19, 2026). iPhone and iPad offer the current 1.76.1 and 1.75.2 only, to keep the app smaller. Open **Settings → Engine → rclone engine version** to choose one. Choose an earlier version only when it helps with a specific cloud or workflow. The choice is remembered by series. A direct Windows, macOS or Linux download also offers a beta.

Where the engines are:

- **Direct Windows, macOS and Linux downloads, and the Microsoft Store build:** all four programs and libraries are inside the app and the choice takes effect at once.
- **Flatpak:** all four programs and libraries are inside the app, in both the Flatpak from the Releases page and the Flathub build, and the choice takes effect at once. A beta is not offered in a Flatpak.
- **Mac App Store:** all four libraries are inside the app. A different version takes effect after Airclone restarts, because one engine library runs for each start of the app. The app is 259.6 MB zipped with all four instead of 100.6 MB (about 159 MB larger).
- **iPhone and iPad:** the two engine libraries for 1.76.1 and 1.75.2 are inside the app. A different version takes effect after Airclone restarts. Apple processed the four-engine 1.5.0 app at 298.5 MB; with two engines the estimate is 184 to 196 MB. If an update no longer includes the earlier version chosen before, Airclone starts with 1.76.1 and says why once.
- **Android:** the APKs from the Releases page and the F-Droid build carry all four versions (the arm64 APK is about 133 MB). Google Play delivers an older one when you pick it (about 25 to 35 MB). There is no beta on Android.

If the chosen engine is missing or cannot start, Airclone goes back to the current stable engine and shows a message. A scheduled or background run uses the same chosen engine.

**Older rclone versions have known security holes fixed in later releases.** Airclone warns you before the switch and keeps a note in Settings while an older version runs. Extracting an archive is off below 1.76.1: older versions stop a good archive at Airclone's size limit, and the oldest ones could write outside the destination folder. Airclone saves a config backup before changing engines.

### Links and two-way sync on an older version

rclone 1.76.0 and 1.76.1 closed ways in which work through a link could reach outside the folder you chose. So below 1.76.1 Airclone does nothing to a link on this computer, or through one. These are refused, with a message that says how to get back:

- Deleting, moving, renaming, replacing or copying a link, or anything reached through a linked folder.
- Deleting, syncing, copying or moving a folder that has a link anywhere in it, or cannot be read through to find out. That includes the folder you copy into, so copying into a large folder that holds a link somewhere is refused too.
- Every two-way sync, also between two clouds.
- The same from the console and from a scheduled or background run, and in the engine inside the app on iPhone, iPad and the Mac App Store.

Files and folders without links work as usual, and so do clouds. Links on an SFTP server are handled as on 1.76.1. A drive that you mount writes through your system, which these checks do not see.

From the console and saved commands, only commands that just read are run below 1.76.1: about, cat, check, cryptcheck, hashsum, help, listremotes, ls, lsd, lsf, lsjson, lsl, md5sum, sha1sum, size, tree and version, with the command first, no switch that writes a file and no `--rc` switch.

Looking through a folder for links takes at most 30 seconds, and Stop ends it. A folder that is not done by then is refused.

**Do not use an older version on folders that other people can write to.** Airclone looks before rclone acts, and a link put there in between gets past it. So does everything else that "known security holes" stands for.

A scheduled two-way task does not run below 1.76.1. Its history says so once, and it runs by itself after you go back.

### An included engine is checked every time

On a computer, the files in the app's `engines` folder are checked against the SHA256 values in `engines.json` before they are used. A downloaded beta is compared with the hash noted at the download: that finds a damaged or swapped file, but not someone who can also change that note. Your own rclone program is not checked by Airclone.

On the Mac App Store, iPhone and iPad the engines are part of the signed app bundle. Apple checks the signature of the app and of every framework in it, so Airclone does not store a hash of their bytes: Apple re-signs the frameworks when the app is uploaded, which changes them. Airclone checks that the listed library is there and that the engine reports the chosen version when it starts. The engines inside the Android app are protected by the package signature in the same way.

A cloud set up with a newer backend may not open in an older rclone. Airclone names configured clouds it knows the chosen version cannot open before the switch: KDrive and Dosya on all three older versions, and Huawei Drive on 1.73.5. Other newer options may be missing from older versions. Switch back to the current version to use them.
