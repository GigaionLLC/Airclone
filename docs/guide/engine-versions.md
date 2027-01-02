# Choose the rclone engine version

Airclone offers the two newest rclone versions, 1.76.1 (December 9, 2026) and 1.75.2 (October 9, 2026), on every platform. Open **Settings → Engine → rclone engine version** to choose one. Choose the older one only when it helps with a specific cloud or workflow. The choice is remembered by series. A direct Windows, macOS or Linux download also offers a beta.

Where the engines are:

- **Direct Windows (installer and portable zip), macOS (dmg and zip) and Linux (AppImage and tar.gz), and the `.flatpak` from the Releases page:** the current rclone program and both versions' in-process libraries are inside the app; the older 1.75.2 program is not. Choosing 1.75.2 in program mode (Auto or Binary) explains the download and its size (about 30 MB), shows progress, and downloads the program from rclone.org. Airclone checks the archive and the program against pinned SHA256 values before using either. The existing engine keeps running while it downloads; an offline connection, a wrong checksum, a full disk or Cancel changes nothing and says why. Once downloaded, it works offline. In Auto mode a failed download can use the same-version in-process library instead; in Binary mode Airclone says to switch to Auto or In-process. In-process mode alone needs no download. A beta is not offered in a Flatpak.
- **Microsoft Store MSIX, the marked Flathub build, and the Docker/Web UI image:** both programs and both libraries are inside the app, and the choice takes effect at once. These packages never download an engine.
- **Mac App Store:** the two newest rclone versions are inside the app, as two libraries. A different version takes effect after Airclone restarts, because one engine library runs for each start of the app.
- **iPhone and iPad:** the two newest rclone versions are inside the app, as two libraries. A different version takes effect after Airclone restarts. Apple processed the four-engine 1.5.0 app at 298.5 MB; with the two newest engines the estimate is 184 to 196 MB.
- **Android:** the APKs from the Releases page and the F-Droid build carry the two newest rclone versions. Google Play delivers the older one when you pick it (about 25 to 35 MB). There is no beta on Android.

If the chosen engine is missing or cannot start, Airclone goes back to the current stable engine and shows a message. On a direct desktop download, a saved 1.75.2 program choice made in 1.5.0 is downloaded in the background of the next start when the internet is available. The engine running stays unchanged; **Settings → Engine** shows that `rclone v1.75.2 will be used after Airclone restarts`, and the next start runs it (an engine restart that happens by itself meanwhile may pick it up sooner). Offline, Auto mode uses the in-process 1.75.2 library; otherwise Airclone runs 1.76.1, says why once, keeps the choice and shows in **Settings → Engine** how to get 1.75.2 back (connect to the internet and press **Download the rclone v1.75.2 program**). Headless, scheduled, CLI and Web UI runs never wait on a download or a question: Auto uses the in-process library and Binary keeps 1.76.1 with the one-time reason (CLI prints it on standard error, leaving standard output and `--json` clean). If a saved choice names a version this build no longer includes, such as 1.74.4 or 1.73.5 chosen in 1.5.0, Airclone starts with 1.76.1, leaves settings and remotes untouched, and says why once. A scheduled or background run uses the same chosen engine.

**Older rclone versions have known security holes fixed in later releases.** Airclone warns you before the switch and keeps a note in Settings while an older version runs. Extracting an archive is off below 1.76.1: older versions stop a good archive at Airclone's size limit. Airclone saves a config backup before changing engines.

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

On a computer, the files in the app's `engines` folder are checked against the SHA256 values in `engines.json` before they are used. A downloaded older program is stored under the app's `engine-beta` folder as `stable-v1.75.2/rclone` (or `rclone.exe`), written only after its archive and program match the SHA256 values pinned in the app, and checked against that pinned program hash before every start. Its staging folder is removed if anything fails, so a half-written file is never used. A downloaded beta is compared with the hash noted at the download: that finds a damaged or swapped file, but not someone who can also change that note. Your own rclone program is not checked by Airclone.

On macOS the downloaded older program takes the same path as a beta: the Mac's architecture-specific rclone zip (`osx-arm64` or `osx-amd64`), not the universal zip inside the app, fetched into the `engine-beta` folder and launched with `chmod +x`. Dart's HTTP client writes it without a quarantine extended attribute, and rclone's official macOS binaries are signed and notarized by rclone's release process. Airclone verifies the pinned archive and program SHA256 and asks the program for its version before using it.

On the Mac App Store, iPhone and iPad the engines are part of the signed app bundle. Apple checks the signature of the app and of every framework in it, so Airclone does not store a hash of their bytes: Apple re-signs the frameworks when the app is uploaded, which changes them. Airclone checks that the listed library is there and that the engine reports the chosen version when it starts. The engines inside the Android app are protected by the package signature in the same way.

A cloud set up with a newer backend may not open in an older rclone. Airclone names configured clouds it knows the chosen version cannot open before the switch: KDrive and Dosya on 1.75.2. Other newer options may be missing from older versions. Switch back to the current version to use them.
