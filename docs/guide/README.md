# Airclone user guide

Airclone is a file manager for cloud storage. It connects straight from your own device to the
storage accounts you tell it about — Google Drive, OneDrive, Dropbox, S3, SFTP, WebDAV and dozens
more — and lets you browse them, copy files between them, and keep folders backed up. Underneath it
uses [rclone](https://rclone.org/), so anything rclone can reach, Airclone can show you.

There is no Airclone account and nothing is reported back to us. You sign in to your own storage
providers, those connections are stored on your device, and every transfer runs between your device
and the provider.

**Start here:** [Getting started](getting-started.md) — installing it, the first launch, and adding
your first cloud connection.

## The pages

| Page | What it covers |
| :--- | :--- |
| **[What works on each platform](platforms.md)** | A checklist of every feature on every build (Windows, Microsoft Store, macOS, Mac App Store, Linux, Flatpak, Android, Android TV, iPhone and iPad), and why some are missing. |
| [Which download to pick](installing.md) | Store or direct download, the three Linux files, the systems Airclone is known to work on, and what the version numbers mean. |
| [Getting started](getting-started.md) | Installing Airclone on each platform, the first-launch engine setup, what a remote is, adding and testing your first one, and where the features for more experienced users are. |
| [Choose the rclone version](engine-versions.md) | The two newest rclone versions, where each program and library comes from, what the older one cannot do, and how a fallback works. |
| [Your own Google sign-in](google-drive.md) | Why Google Drive and Google Photos get slow from April 1, 2027, and how to avoid it. |
| [Browsing your files](browsing.md) | Panes, tabs, view modes, sorting, filter versus search, selection, the details panel, Quick Look, thumbnails and drag-and-drop. |
| [Copying, moving and syncing](transferring.md) | The four transfer modes and why only Sync can lose data, dry runs and the preview, the conflict prompt, and the transfers list — including what pause really does. |
| [Backing up a folder](backup.md) | The Back up a folder wizard, where the files land, why a backup only ever copies, how replaced files are kept as versions, the retention window, and how to restore. |
| [Running tasks on a schedule](scheduling.md) | Saved tasks, the schedule kinds, what "run while Airclone is closed" arranges on each platform, and the delete cap and pause that protect a repeating sync. |
| [Keeping Airclone in the tray](tray.md) | Desktop only: closing the window to the tray (off by default), what keeps running there, the tray menu (pause or resume all, bandwidth limit, quit), starting in the tray when you sign in, `--tray`, and the tray host Linux needs. |
| [Backing up your photos (Android)](photos-android.md) | Android-only camera-roll backup: setting it up, what it copies, where it lands, the Wi-Fi and charging constraints, and the permissions Airclone asks for. |
| [Mounting a drive and sharing](mount-and-share.md) | Mounting a remote as a drive, serving it over HTTP, WebDAV, FTP, SFTP or DLNA on your network, and asking a provider for a public link. |
| [Your remotes, and moving them between devices](config-and-devices.md) | Where your rclone config lives on each platform, how to lock it with a password, and the three ways to carry your remotes to another device. |
| [The Web UI](web-ui.md) | Opening Airclone in a browser on another device: starting it from Settings or with `--webui`, who can reach it, the generated password, and why every mount and every transfer still happens on the machine running Airclone. |
| [Running Airclone in Docker](docker.md) | The GHCR image for x86_64 and ARM64: the compose file, signing in over HTTPS, setting your own password with `AIRCLONE_WEBUI_PASSWORD`, where `/config` and `/data` go, updating, and what not to expose. |
| [The command console](console.md) | The built-in rclone command console, below the files or in a tab: how to open it, how it uses the open folder, what it runs, what it refuses and why, and how it differs between the two engines. |
| [The command line](command-line.md) | The `airclone-cli` program on Windows, macOS and Linux: where it is, every command, `--json`, exit codes, and the switch that lets terminal commands use Airclone. |
| [AI assistants](ai-assistants.md) | Airclone has no AI of its own; this is about letting an AI program on your computer use it: turning it on, choosing places and permissions, what is asked each time, what it can never do or see, the list of what was done, connecting the common programs, and known limits. |
| [When something goes wrong](troubleshooting.md) | Symptom-to-cause troubleshooting, and where the local Problem report lives. |

## Which platform are you on?

Airclone is one application on Windows, macOS, Linux, Android (phone, tablet and TV) and iOS, but
the platforms genuinely differ. These are the differences worth knowing before you plan anything
around them.

**You choose the style, on any system.** Windows Style, macOS Style and Linux Style each have a form for
computers, phones, tablets and television, and the size of the window decides which form you see. Only the
iPhone and iPad version is without macOS Style. [Getting started](getting-started.md#choosing-how-airclone-looks)
shows how to choose.

**Every style** fits the screen: it has a form for computers, phones, tablets and television, and the size
of the window decides which one you see. The older Airclone look has been removed; if you used it, Airclone opens
once in Windows Style and says so, and nothing else in your settings changes. What each style has is under
[Browsing your files](browsing.md).

**The full platform-by-platform checklist is on its own page: [What works on each
platform](platforms.md).** It covers every build, including the Microsoft Store, Mac App Store,
Flatpak, Google Play and Android TV builds, and explains why each missing feature is missing.

Two more differences that catch people out: both rclone libraries ship inside the app everywhere,
and the current program on Windows, direct macOS, Linux and Android APKs; choosing rclone 1.75.2
in program mode downloads its program on direct desktop downloads and the Release-page Flatpak,
while the Microsoft Store package, marked Flathub build and Docker image carry it inside (on Google
Play an older engine is downloaded when you choose it). On iPhone, iPad and the Mac App Store build
the engines run inside the app itself
([Getting started](getting-started.md)); and your rclone config sits in an ordinary folder on
most computers, but in the app's own storage on Android, on iOS and in the Microsoft Store version, where
uninstalling the app deletes it
([Your remotes, and moving them between devices](config-and-devices.md)).

## What this guide is not

- **Bug reports, feature requests and contributing.** This guide explains how to use the app. The
  project [README](../../README.md) is where the repository, the releases and the development
  documentation are.
- **Privacy and data handling.** The full statement — what stays on your device, what network
  connections Airclone makes, and what it never collects — is in [PRIVACY](../../PRIVACY.md).
  [When something goes wrong](troubleshooting.md) covers the local Problem report, which leaves your
  device only when you send it.
- **rclone itself.** Airclone drives rclone but does not document it. For what a particular backend
  supports, or what a flag does, see [rclone.org](https://rclone.org/).
