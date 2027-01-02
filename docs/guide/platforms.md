# What works on each platform

<!-- Maintainers: AGENT.md rule 20. Any change to which platform or build
     gets a feature updates this page in the same commit, marked from the gate in code. -->

Airclone is one app on every platform, but each operating system and each store puts limits on it.
This page shows what you get on each build, and explains *why* a feature is missing where it is.

A missing feature is usually missing for one of three reasons:

- **The platform cannot do it.** For example, a phone has no way to mount a network drive.
- **The store forbids it.** For example, the Mac App Store does not allow an app to start another
  program.
- **We have not built it yet.** Those are marked ⏳, and each one could change in a future release.

## How to read the tables

| Mark | Meaning |
| :---: | :--- |
| ✅ | Available. |
| ⚠️ | Available, with a condition. The notes under the table say what it is. |
| ⏳ | Not yet. The platform allows it, but it has not been built. |
| ❌ | Not available on this platform or build, and the [reasons below](#why-some-features-are-missing) say why. |

**The columns are builds, not just operating systems.** The same operating system can have two
builds with different limits:

- **Windows** is the installer or the portable zip. **Windows (MS Store)** is the Microsoft Store
  package; the `.msix` on the Releases page is that same package and behaves the same way. The
  differences between the two columns are how the app and its rclone engine are updated, and that
  the Store package carries the older rclone program inside while the direct download fetches it
  when you choose 1.75.2 in program mode.
- **macOS** is the signed download from GitHub. **macOS (App Store)** is the Mac App Store build,
  which runs inside Apple's App Sandbox and has real limits (see below).
- **Linux** is the AppImage or the tar.gz. **Linux (Flatpak)** is the Flatpak from
  the Releases page (the Flathub build carries the older program inside as well). Both columns
  cover **x86_64 and ARM64** (from v0.24.0): the ARM64 builds are the same app, built natively, and
  every row below applies to them unchanged.
- **Android** is the same app whether it comes from **Google Play** or the **APK** on the Releases
  page. Only updates and delivery of the older rclone version differ: Play updates itself and
  downloads the older one when you choose it, while the APK carries the two newest and tells
  you when a new version is out. **Android TV** is that same build on a television.
- **iPhone / iPad** comes from the App Store, the free TestFlight beta, or (from v0.24.1) the unsigned
  `airclone-ios-unsigned.ipa` on the Releases page, which a sideloading tool such as AltStore, SideStore
  or Sideloadly signs with your own Apple ID. All three are the same app; only updates differ: the
  App Store and TestFlight update it, and a sideloaded copy tells you when a new version is out.

**The layout follows the screen, not just the device.** Windows, macOS and Linux Style each have a form
for computers, phones, tablets and television, and the size of the window decides which one you see. A
desktop window dragged narrow gets the phone form, and an iPad or an Android tablet gets the tablet form.
The ⚠️ marks for tablets below are about what needs a wider window or a mouse and keyboard.

## Browsing and files

| Feature | Windows | Windows (MS Store) | macOS | macOS (App Store) | Linux | Linux (Flatpak) | Android | Android TV | iPhone / iPad |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| Calculate folder sizes in the list | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Automatic sizes for eligible local folders | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ |
| Browse every remote, previews, thumbnails, video and audio | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Very large S3 folders load in parts | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Save mobile data: only small thumbnails load | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ✅ | ❌ | ⏳ |
| Search, find duplicates, get a public link | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Deleting on this computer's disk goes to the Recycle Bin or Trash | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ |
| Choose your style, when you first start and in Settings | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Windows Style and Linux Style | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| macOS Style | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ |
| Two folders at once with `Split` | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ one side at a time | ✅ |
| Interface size (80–250%, and `AIRCLONE_SCALE`) | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ |
| Tree view | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ |
| Drag and drop (between the sides and to or from the OS) | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ |
| Keyboard shortcuts and the Ctrl+K command palette | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ⚠️ | ⚠️ | ⚠️ |
| Open a file in another app / share sheet | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ Quick Look |
| Choose the audio track and subtitles; subtitle files beside a video | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Image subtitles (Blu-ray PGS, DVD VobSub) | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ |
| Show in File Explorer / Finder / file manager | ✅ | ✅ | ✅ | ❌ | ✅ | ✅ | ❌ | ❌ | ❌ |
| Open in Terminal, in the folder you are in | ✅ | ✅ | ✅ | ❌ | ✅ | ⚠️ permission | ❌ | ❌ | ❌ |
| Compress, extract and list archives | ✅ | ✅ | ✅ | ❌ | ✅ | ✅ | ✅ | ✅ | ❌ |
| Window backdrop (Mica / Acrylic) | ✅ Win 11 | ✅ Win 11 | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ |

- **Save mobile data** matters on phones and tablets only (❌ is "not needed"). The iPhone app cannot
  tell yet whether it is on mobile data, so it loads thumbnails as usual. See
  [Thumbnails](browsing.md#thumbnails).
- **The Recycle Bin or Trash** is that of the system. Phones, tablets and televisions have none that an app
  could use for this, so there a delete is permanent and says so. In the Web UI it is the bin of the
  computer that runs the Airclone app; a server without a desktop has none. See
  [The item menu](browsing.md#the-item-menu).
- **Tablets** (⚠️) get the mouse and keyboard features of a style when its window is wide enough, and
  stay touch-first on a narrow one. On a television, a style has its own form with large tiles and rows for the
  remote control.
- **Choose your style** is shown once when you first open Airclone, and any time from Settings →
  Appearance. Windows Style is selected at first, on every system. See
  [Choosing how Airclone looks](getting-started.md#choosing-how-airclone-looks).
- **The three styles** have a form for every size of window on computers and in the Web UI, for phones, for tablets
  and, with large tiles and rows, for the remote control of a television. What each one has is under
  [Windows Style](browsing.md#windows-style), [macOS Style](browsing.md#macos-style) and
  [Linux Style](browsing.md#linux-style).
- **macOS Style** (❌) is not in the iPhone and iPad version, from the App Store or as the `.ipa`. The Mac App Store
  version and its Web UI have it since 1.3.0.
- **The older Airclone look is gone.** If you used it, Airclone starts in Windows Style and shows the one-time
  note about the older look; nothing else in your settings changes, and you can pick another style in
  Settings → Appearance.
- **Open in another app** on a desktop opens a file straight from a drive you have already mounted
  for that remote, with no download first. Without a mount, and on phones, it downloads a copy
  first, as before. This follows wherever mounting works; see
  [Mounting and sharing](mount-and-share.md#where-mounting-works).
- **Open in Terminal** is for folders on this computer, and for a remote while Airclone has it mounted. The
  Flatpak needs the permission that mounting needs, and the Web UI does not have it. See
  [Open in Terminal](browsing.md#open-in-terminal).
- **Audio tracks and subtitles** are chosen in the built-in player, and that player is not in the
  Web UI, where the browser plays the file itself. Subtitle files next to a video (`.srt`, `.ass`,
  `.ssa`, `.vtt`) are picked up on every build above.
- **Interface size** is a desktop setting. Phones, tablets and TVs follow the system's own display
  and font size instead, and the Web UI has the browser's zoom, so they have nothing to add (❌ is
  "not needed", not "not built").
- **Very large S3 folders** load in parts on S3 connections: the first 5,000 items appear after
  a few seconds, more load as you scroll or press `Load more` (up to 100,000), `Stop` stops
  loading, and `Name starts with` asks S3 for that prefix. Until the whole folder is loaded,
  sorting, search and `Select all` cover only the loaded files, and the notice in the file area
  says so. Other clouds keep the normal listing. See [Very large S3 folders](browsing.md#very-large-s3-folders).

- **Folder sizes** are on request in the Web UI and on mobile and TV. See
  [Folder sizes in the list](browsing.md#folder-sizes-in-the-list) for when a
  computer can calculate them by itself.

## Copying, syncing and transfers

| Feature | Windows | Windows (MS Store) | macOS | macOS (App Store) | Linux | Linux (Flatpak) | Android | Android TV | iPhone / iPad |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| Copy, Move and Sync, with filters and dry run | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Undo a verified rename or move | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Two-way sync (bisync) | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Set as sync source, then Sync … into this folder | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Transfer concurrency | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Engine flags | ✅ | ✅ | ✅ | ❌ | ✅ | ✅ | ✅ | ✅ | ❌ |
| Bandwidth limit control | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ⚠️ | ⚠️ | ⚠️ |
| Default downloads folder | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ |
| Transfers keep going when you switch to another app | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ⚠️ about 30 s |

- **Copy, Move, Sync and Two-way sync** are in the transfer dialog, with filters and dry run. It is in
  the desktop `Tools` menu and the phone's **⋯** sheet. `Keep file details (metadata)` and its
  `Use this choice for new tasks` remember box are in the same dialog on every build.
- **Engine flags** are given to rclone when Airclone starts it as a program of its own. The iPhone, iPad
  and Mac App Store builds run rclone inside the app, and the Web UI uses the engine of the computer that
  hosts it, so they do not have the setting.
- **Android** keeps a transfer running in the background, with a notification. **iOS** suspends an
  app shortly after you leave it: a transfer gets about 30 seconds to finish, then waits until you
  come back. Settings → Transfers → `Keep the screen on during transfers` (on by default) stops the
  phone locking itself while one runs.
- **Download on iPhone and iPad** always saves into `Downloads` in **On My iPhone** (**On My iPad** on
  an iPad). In the Files app that is On My iPhone → Airclone. iOS has no folder picker to choose another.

## Backup and scheduling

| Feature | Windows | Windows (MS Store) | macOS | macOS (App Store) | Linux | Linux (Flatpak) | Android | Android TV | iPhone / iPad |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| Back up a folder (the wizard) and saved tasks | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Scheduled tasks run while Airclone is open | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Scheduled tasks run with Airclone closed | ✅ | ✅ | ⏳ | ⏳ | ⏳ | ⏳ | ✅ | ✅ | ⚠️ when iOS allows |
| Camera-roll (photo) backup | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ✅ | ⚠️ | ❌ |
| Keep running in the tray with the window closed | ✅ | ✅ | ✅ | ✅ | ⚠️ tray host | ⚠️ tray host | ❌ | ❌ | ❌ |
| Start in the tray when you sign in | ✅ | ⏳ | ⚠️ macOS 13+ | ⚠️ macOS 13+ | ⚠️ tray host | ⏳ | ❌ | ❌ | ❌ |

- **Saved tasks and Back up a folder** are in Settings → Automation. The desktop top bar has a
  `Saved tasks` button too.
- **On macOS and Linux**, a schedule runs while Airclone is open. A run missed while it was closed
  starts once on the next launch. Hidden in the tray counts as open: turn on Settings → Tray →
  `Closing the window keeps Airclone running in the tray` and schedules keep running with the window
  closed. See [Keeping Airclone in the tray](tray.md).
- **The tray is off by default.** Until you turn it on, closing the window quits, as before. If
  something is still running the first time you close it, Airclone asks.
- **"Tray host" on Linux** means your desktop must show StatusNotifier (AppIndicator) icons. KDE,
  Cinnamon, Xfce and Ubuntu do. Plain GNOME needs the *AppIndicator and KStatusNotifierItem Support*
  extension. Without one there is no icon, and closing the window quits.
- **Starting at sign-in** is not built for the Microsoft Store build, which has to declare a startup
  task in its package, or for the Flatpak, which needs the Background portal. On the Flatpak you can
  add `flatpak run com.gigaionllc.airclone --tray` to your desktop's startup applications yourself.
  On macOS it needs macOS 13 or later.
- **On iPhone and iPad** a schedule runs while Airclone is open, and iOS runs it in the background
  when it allows: usually while the phone is charging on Wi-Fi, often overnight. A run iOS does not
  get to starts once on the next launch.
- **Android TV** shows the photo backup section, but a television has no camera roll to copy.

## Drives, sharing and remote access

| Feature | Windows | Windows (MS Store) | macOS | macOS (App Store) | Linux | Linux (Flatpak) | Android | Android TV | iPhone / iPad |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| Mount a remote as a drive | ⚠️ WinFsp | ⚠️ WinFsp | ⚠️ macFUSE | ❌ | ⚠️ FUSE | ⚠️ permission | ❌ | ❌ | ❌ |
| Serve a remote on your network (HTTP, WebDAV, FTP, SFTP, DLNA) | ✅ | ✅ | ✅ | ⏳ | ✅ | ✅ | ❌ | ❌ | ❌ |
| Host the Web UI for other devices | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ |
| *Open* someone else's Web UI in your browser | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

- **Mounting needs a driver you install yourself.** On Windows that is [WinFsp](https://winfsp.dev/).
  On macOS it is macFUSE or FUSE-T, and mounting on macOS has not yet been tested end to end. On
  Linux it is FUSE (`sudo apt install fuse3`). The Flatpak also needs one permission that you grant
  it; see [Mounting from the Flatpak](mount-and-share.md#mounting-from-the-flatpak-needs-one-permission).
- **Hosting the Web UI** is in Settings → Remote access, or run
  `airclone --webui` on a desktop build. Any device with a browser can open it, phones included. You
  then see and control the *host's* files, disks and transfers; see [The Web UI](web-ui.md).
- **Docker** (from v0.24.0) is the Linux build serving the Web UI, for x86_64 and ARM64, so it has
  the Linux column's features with one exception: **mounting is off**, because FUSE needs extra
  container privileges. See [Running Airclone in Docker](docker.md).

## Your remotes, security and the console

| Feature | Windows | Windows (MS Store) | macOS | macOS (App Store) | Linux | Linux (Flatpak) | Android | Android TV | iPhone / iPad |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| Sign in to a remote again (replace an expired sign-in) | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Command console | ✅ | ✅ | ✅ | ⚠️ subset | ✅ | ✅ | ✅ | ✅ | ⚠️ subset |
| Encrypt the config with a password | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Remember the config password in the OS vault | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Unlock with fingerprint or face | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ | ⏳ | ✅ | ❌ | ✅ |
| Choose where the config file lives | ✅ | ✅ | ✅ | ❌ | ✅ | ✅ | ❌ | ❌ | ❌ |
| Export a config as a file or a QR code | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Import a QR by scanning it with the camera | ⏳ | ⏳ | ✅ | ❌ | ⏳ | ⏳ | ✅ | ❌ | ✅ |
| Keep an encrypted config backup that survives uninstalling | — | ❌ export first | — | ❌ export first | — | ❌ export first | ✅ | ✅ | ❌ |
| Recent locations list | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

- **The console on iPhone, iPad and the Mac App Store build** runs a translated subset of commands,
  not the full rclone command line, because those builds run rclone inside the app. The `Console` button
  and the console say so. See [The command console](console.md#two-engines-two-consoles).
- **The console below the files** is there on computers and on tablets, in windows wide enough for it.
  Phones and TVs open the console in a tab of its own.
- **Where there is no camera scan** (Windows, Linux, the Mac App Store version and Android TV), move the
  config as a file: `Export File Config` on the other device, then `Import File Config` here. An Android
  TV needs a file manager for that, and many have none.
- **The uninstall-proof backup** is not needed where the config lives outside the app and stays when you
  remove it (—). In the Microsoft Store version, a config that the app made itself lies in the app's own
  folder, and Windows deletes it when you uninstall; the Mac App Store version and the Flatpak can keep it in
  a folder of their own as well. Before you uninstall one of these, save it with Settings → Config → Import &
  export → `Export File Config`; see
  [Before you uninstall on a computer](config-and-devices.md#before-you-uninstall-on-a-computer). On Android, uninstalling deletes the app's private
  storage and your remotes with it, so this switch keeps an encrypted copy outside the app. See
  [Surviving an uninstall](config-and-devices.md#android-surviving-an-uninstall).

## Command line and AI assistants

Both are for computers: Windows (installer, portable zip and Microsoft Store), the macOS download from the website, and Linux
(AppImage, tar.gz and Flatpak).

- **The command line** (including `airclone-cli console`, with **rclone commands in the terminal**
  in Settings → Assistant access) is the program `airclone-cli` (`airclone-cli.exe` on Windows). It is beside
  `airclone.exe` in the Windows installer and portable zip and in the Windows Store package; inside
  `Airclone.app/Contents/MacOS/` on macOS; in the Linux AppImage and tar.gz; and in the Flatpak as
  `flatpak run --command=airclone-cli com.gigaionllc.airclone`. It is not added to `PATH`. On
  Linux and macOS the app's own program also hands a command word (or `--mcp`) over to it, including
  the AppImage and the Flatpak app. See [The command line](command-line.md).
- **On the Microsoft Store version** the program is inside the app package and is not added to
  your command line: the package keeps only its `airclone.exe` alias for scheduled tasks, because
  the Store refuses a headless second application and Windows allows one app execution alias per
  application. Run `airclone-cli.exe` by its full path in the package folder.
- **AI assistants** are programs of your own; Airclone has no AI in it. They use **Settings → Assistant access**. The switch **Let commands in a terminal use
  Airclone** is the second switch on that page and is on the same builds. See
  [AI assistants](ai-assistants.md).

## The rclone engine and updates

| Feature | Windows | Windows (MS Store) | macOS | macOS (App Store) | Linux | Linux (Flatpak) | Android | Android TV | iPhone / iPad |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| Current rclone engine included, nothing to download | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Update the rclone engine from Settings | ✅ | ❌ | ✅ | ❌ | ✅ | ⚠️ | ❌ | ❌ | ❌ |
| Choose an earlier rclone series | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Try a beta of rclone | ✅ | ❌ | ✅ | ❌ | ✅ | ❌ | ❌ | ❌ | ❌ |
| Use an rclone program of your own | ✅ | ✅ | ✅ | ❌ | ✅ | ⚠️ | ❌ | ❌ | ❌ |
| Choose the engine (separate process or in-app) | ✅ | ✅ | ✅ | ❌ | ✅ | ✅ | ❌ | ❌ | ❌ |
| The app updates itself | ⏳ | ✅ Store | ⏳ | ✅ Store | ⏳ | ⏳ | ⚠️ Play only | ⚠️ Play only | ✅ Store |
| Buttons for this guide and the website, in Settings → About | ✅ | ❌ | ✅ | ❌ | ✅ | ✅ | ⚠️ APK only | ⚠️ APK only | ❌ |

- **Which rclone runs.** Every platform offers the two newest rclone versions, 1.76.1 and 1.75.2. Choose in Settings. On direct Windows, macOS and Linux downloads (and the Release-page Flatpak), choosing 1.75.2 in program mode downloads its program from rclone.org (about 30 MB) the first time; the Microsoft Store package, marked Flathub build and Docker image carry both programs inside. On the Mac App Store and iPhone and iPad a different version takes effect after Airclone restarts; Google Play downloads the older one when you choose it. Older versions have known security holes. If a saved program choice cannot be downloaded yet, online starts fetch it in the background and the next start uses it (the running engine stays unchanged and Settings shows the restart note); offline Auto uses the in-process 1.75.2 library and otherwise 1.76.1 runs with a one-time reason that keeps the choice; if a saved choice names a version this build no longer includes, Airclone starts with 1.76.1 and says why once. See [Choose the rclone engine version](engine-versions.md). Another rclone on your computer is used only when you name it there.
- **Engine updates.** Every store build gets the current engine with the app, through the store.
  Google Play downloads an older one when you choose it. The Flatpak from the Releases page can
  update its engine in Settings; the Flathub Flatpak cannot. iPhone, iPad and the F-Droid version
  run only the engines that shipped with the app.
- **A beta of rclone** can be chosen in Settings where Airclone may bring its own engine: the Windows,
  macOS and Linux downloads. A store or a Flatpak delivers the engine with the app. See
  [Trying a beta of rclone](getting-started.md#trying-a-beta-of-rclone).
- **An rclone program of your own** can be named in Settings on a computer. The Mac App Store version may
  not start other programs, and a Flatpak only one that runs inside its sandbox. See
  [Using an rclone of your own](getting-started.md#using-an-rclone-of-your-own).
- **App updates.** A download tells you that a new version is out when you press `Check for updates`, and
  you install it yourself. Google Play and the other store builds make no request to GitHub at all; their
  store delivers the update.
- **The guide and the website** open in your browser when you press a button in Settings → About. The
  website also offers downloads, and a store does not allow an app to point there, so the store builds
  and the iPhone and iPad app do not have these buttons. Neither does the Web UI.

## Why some features are missing

**Phones and tablets cannot mount a drive.** Mounting needs a filesystem driver (FUSE on Linux and
macOS, WinFsp on Windows) that plugs into the operating system. Android and iOS do not let an app
add one. To use a file in another app on a phone, use **Open in another app** or the share sheet.

**Phones and tablets do not serve to your network or host the Web UI.** A server has to stay
reachable, but a phone stops apps you are not looking at: iOS within seconds, Android whenever it
needs the memory or battery. A server that stops when the screen turns off is not something you can
point other devices at. The phone is where you *open* the Web UI, not where it runs.

**iPhone and iPad cannot start another program.** iOS gives apps no way to run a separate process,
so Airclone runs rclone inside the app itself. That rules out anything rclone offers only as a
separate command: archives, the full command-line console, engine flags, and swapping in an rclone of your own. iOS
also pauses an app shortly after you leave it, so there is no scheduling with the app closed, and a
transfer only runs while Airclone is on screen.

**The Mac App Store build runs in Apple's App Sandbox.** A sandboxed app may only run code that was
signed with it, may only open the folders you choose for it, and cannot load a filesystem driver.
So that build runs rclone inside the app, like iOS, and cannot mount, show a file in Finder, open a
terminal, work with archives, take engine flags, or download a newer engine. Serving to your network is turned off in that build to
keep Apple's review simple; the sandbox would allow it. A folder of your Mac cannot be
[pinned by dropping it](browsing.md#pinned-folders-and-the-order-of-the-side-bar) there; that page says how to add it instead. **If you need these on a Mac, use the signed
download from the Releases page.** It is the same app without the sandbox.

**The Microsoft Store build is a packaged (MSIX) app.** Windows checks that a packaged app's files
match what the Store signed, so it cannot replace its own rclone engine or update itself. Both
arrive with Store updates instead. The package declares one app execution alias, `airclone.exe`,
which its scheduled tasks use; Windows allows only one per application and the Store refuses a
headless second application, so `airclone-cli.exe` is in the package but not on your command line
(run it by its full path in the package folder). Windows also keeps the config that this version makes in the app's own
folder and deletes it when you uninstall, so
[export it first](config-and-devices.md#before-you-uninstall-on-a-computer). Everything else is the same as
the installer.

**The Flatpak runs in a sandbox too.** It can do almost everything the AppImage can. A drive it
mounted inside its own sandbox would be visible only to Airclone, so mounting uses a helper outside
the sandbox, which needs a permission you grant once. A terminal is a program outside the sandbox too,
and needs the same permission. The Flathub build also does not download
engines, because Flathub reviews and delivers what runs.

**macOS Style is not in the iPhone and iPad version.** The `.ipa` is made the same way as the App Store version, so
it is without it too. Everywhere else you can choose it, in the Mac App Store version since 1.3.0.

**Android TV has no camera, and usually no file picker.** QR scanning and the camera-roll backup
have nothing to work with on a television. A stock Android TV also has no file picker, so
`Import File Config` works only on TVs whose maker added a file manager.

**Image subtitles do not show yet, anywhere.** Blu-ray and DVD rips carry subtitles as pictures
(PGS, VobSub), and the player draws subtitles as text. Showing pictures needs the player's own
subtitle renderer turned on, which first has to be measured on a real television for speed and
fonts. Until then those tracks are listed in the subtitle menu as *can't be shown here*, and a film
whose default subtitle is a picture plays with subtitles off rather than showing nothing.

**Drag and drop, and the tree view, are desktop features.** On a touch screen, long-pressing an item
opens its menu, which is the same gesture a drag would need. In Windows Style a mouse attached to
a tablet can drag files inside Airclone, but not to or from other apps. A tree with indentation and three
columns does not fit on a phone.

**Background scheduling on macOS and Linux is not built yet.** Windows uses Task Scheduler and
Android uses WorkManager. The macOS (launchd) and Linux (systemd) versions are planned. Until they
exist, the app says plainly that a schedule runs only while it is open, rather than letting you
close it and expect a backup that never happens. Keeping Airclone in the tray covers most of the
gap: it stays open with no window on screen, so schedules keep running.

**Phones, tablets and the Web UI have no tray.** Android and iOS have no tray area for apps to sit
in, and the Web UI is a browser tab. On Android, a running transfer shows a notification instead.

## Features that need some care

Older versions hid some features behind a switch in Settings. Now everybody has them, and there is no
switch. The list is in [Getting started → Every feature is there](getting-started.md#every-feature-is-there).
Some of them **can delete or overwrite files** (Two-way sync, Sync into a marked folder, commands in the
console); Airclone asks before it runs those. Others **expose your storage beyond the app** (mounting,
serving).

## Related pages

- [Getting started](getting-started.md): installing on each platform and the first launch
- [Mounting a drive and sharing](mount-and-share.md): the mount drivers and the Flatpak permission
- [Running tasks on a schedule](scheduling.md): what "run while Airclone is closed" arranges on each platform
- [Keeping Airclone in the tray](tray.md): close-to-tray, the tray menu and starting at sign-in
- [The Web UI](web-ui.md): hosting Airclone for a browser on another device
- [Your remotes, and moving them between devices](config-and-devices.md): where the config lives, and QR transfer
- [The command line](command-line.md): every command, `--json` and exit codes
- [AI assistants](ai-assistants.md): connecting an assistant, places, permissions, questions and limits
