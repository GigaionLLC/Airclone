<h1 align="center">Airclone</h1>

<p align="center">
  <b>All your clouds in one file manager.</b><br>
  Open Google Drive, OneDrive, Dropbox and many others next to your own files, and copy from one to another.
</p>

<p align="center">
  Official website: <b><a href="https://airclone.app/">airclone.app</a></b>
</p>

<p align="center">
  <b><a href="#downloads-and-price">Download</a></b> for Windows, macOS, Linux, Android, iPhone and iPad
  &nbsp;·&nbsp; <a href="#first-steps">First steps</a>
  &nbsp;·&nbsp; <a href="#use-it-from-any-browser-on-your-network">In a browser</a>
  &nbsp;·&nbsp; <a href="docs/guide/README.md">User guide</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/two-folders-dark.png">
    <img alt="Two folders from two clouds, side by side in one window" src="docs/screenshots/two-folders-light.png" width="860">
  </picture>
</p>

Airclone is free and open source. There is no Airclone account, and your files never pass through us: they go
directly between your device and the clouds you use. The work underneath is done by [rclone](https://rclone.org/),
a well-known free program that is normally used by typing commands. With Airclone you don't need to know any of them.

## Pick the style you know

Airclone can look and work like the file manager you are used to. You pick a style the first time you open it. Any style
runs on any computer, and you can change it any time in **Settings → Appearance**. Here is the same folder in all three.
The older Airclone look was removed in 1.5.0; if you used it, Airclone opens in Windows Style and nothing else in your
settings changes.

### Windows Style, like Windows Explorer

Tabs at the top, the usual buttons below them, and your folders and clouds on the left.

<p><picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/style-windows-dark.png">
  <img alt="A folder with photos in Windows Style: tabs, a row of buttons, and a list of places on the left" src="docs/screenshots/style-windows-light.png" width="860">
</picture></p>

### macOS Style, like Finder

A side bar, round buttons, and views as icons, list, columns or gallery. Enter renames a file, as it does in Finder.

<p><picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/style-macos-dark.png">
  <img alt="The same folder in macOS Style: a gray side bar and one bar with round buttons" src="docs/screenshots/style-macos-light.png" width="860">
</picture></p>

### Linux Style, like Nautilus (GNOME Files)

One slim bar with the path in the middle, and little else in the way.

<p><picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/style-linux-dark.png">
  <img alt="The same folder in Linux Style: one slim bar with the path, and a plain side bar" src="docs/screenshots/style-linux-light.png" width="860">
</picture></p>

Every style has a light and a dark version, and follows your system unless you choose one. See both:
Windows [light](docs/screenshots/style-windows-light.png), [dark](docs/screenshots/style-windows-dark.png) · macOS [light](docs/screenshots/style-macos-light.png), [dark](docs/screenshots/style-macos-dark.png) · Linux [light](docs/screenshots/style-linux-light.png), [dark](docs/screenshots/style-linux-dark.png).
The free [downloads](#downloads-and-price) for Windows, Mac and Linux have all three styles. For the store versions, see
[what works on each platform](docs/guide/platforms.md#browsing-and-files).

<sub>Airclone is made by Gigaion, LLC. It is not made by, or connected with, Microsoft, Apple or the GNOME project.</sub>

## What you can do with it

- **See everything in one place.** Google Drive, OneDrive, Dropbox, Amazon S3, your own server, the disks of your
  computer, and [more than 70 kinds of storage](https://rclone.org/overview/) in all.
- **Copy from one cloud to another.** Drag files across, or copy and paste them.
- **Look before you download.** Pictures, PDFs, videos and music open inside Airclone.
- **Back up a folder.** Choose what, where and how often. Every replaced version of a changed file is kept, until you clean up.
- **Save your phone's photos** to a cloud automatically (Android).
- **Keep two folders the same.** This is called *sync*.
- **Choose the rclone version.** Every platform offers the two newest rclone versions, 1.76.1 and 1.75.2. Choose in Settings. On direct desktop downloads and the Release-page Flatpak, the older program downloads from rclone.org (about 30 MB) when you choose it; the Microsoft Store package, marked Flathub build and Docker image carry it inside. (Google Play downloads the older engine when you choose it.) [More](docs/guide/engine-versions.md)
- **Use a cloud like a drive**, so that other programs on your computer can open its files. This is called *mounting*.
  It needs [a small extra driver](docs/guide/mount-and-share.md#where-mounting-works), and on a Mac it is not fully tested yet.
- **Encrypt your files** and their names before they are uploaded, so that they can't be read without your password.
- **Use it from a terminal or from your own AI program**, on Windows, Linux and with the Mac download. [The command line](docs/guide/command-line.md) works even while Airclone is closed (in the Microsoft Store version it is inside the app package, not on your PATH). Airclone has no AI in it, but [an AI program you already use](docs/guide/ai-assistants.md) can work with it: only in the places and with the rights you give it, and it asks you before deleting, replacing or syncing.

## A small tour

<p><picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/transfers-dark.png">
  <img alt="The list of transfers, with progress and speed" src="docs/screenshots/transfers-light.png" width="860">
</picture></p>

**You see what is happening.** The list of transfers shows progress, speed and time left. You can stop a copy there.

**It asks before it replaces.** When you paste or drop a file and one with that name is already there, you
choose: skip it, replace it, or keep both. [More about copying](docs/guide/transferring.md#when-a-name-already-exists)

**It warns you about sync.** Sync makes one folder match another, so it also deletes what the other one
doesn't have. Airclone says so before it starts, and offers a *dry run*: a trial that changes nothing.
[How sync works](docs/guide/transferring.md#the-four-modes)

**It uses the bin.** Files you delete on your computer go to the Recycle Bin or Trash. In a cloud or on a phone
they are deleted for good, so there Airclone asks first. [More about deleting](docs/guide/browsing.md#the-item-menu)

**It can work on a schedule.** On Windows and Android, that also works while Airclone is closed. On a Mac and on Linux
Airclone has to be running, but it can do that [without a window](docs/guide/tray.md). [More about schedules](docs/guide/scheduling.md)

## Use it from any browser on your network

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/any-browser-dark.png">
    <img alt="Airclone of a home server, open in the browser of a laptop and of a phone" src="docs/screenshots/any-browser-light.png" width="860">
  </picture>
</p>

Run Airclone on one computer or home server, and open it in the browser of your laptop, phone or tablet. From there
you manage the files and clouds of that computer. The other devices need nothing but a browser.

- **It is off until you turn it on**, in **Settings → Remote access**. To let other devices in, choose **Any network** there.
- **It always asks for a password.** It is made for your own network at home or at work, not for the open internet.
- **The computer does the work**, so a long copy goes on after you close the browser.
- **No screen on your server?** Start it with `airclone --webui`, or [run it with Docker](docs/guide/docker.md).

The [Web UI guide](docs/guide/web-ui.md) shows how, and explains the warning your browser gives the first time.

## On a phone, tablet or TV

<p align="center">
  <img src="docs/screenshots/android-files.png" alt="Airclone on an Android phone: folders on the phone, and a cloud" width="230"> &nbsp;&nbsp;
  <img src="docs/screenshots/android-browser.png" alt="Airclone on an Android phone: photos on a home server" width="230"> &nbsp;&nbsp;
  <img src="docs/screenshots/android-backup-wizard.png" alt="Airclone on an Android phone: setting up a daily backup" width="230">
</p>

The pictures show Windows Style. macOS Style and Linux Style have a form for small screens and for TVs too.

Airclone runs on Android phones and tablets, iPhone, iPad and Android TV. On Android, transfers continue while you
use other apps. An iPhone or iPad gives them about 30 seconds, then they wait until you come back.

## What works on each platform

Most features are everywhere. These are the big differences:

- **Phones, tablets and TVs** can't use a cloud as a drive, and can't show Airclone to other browsers.
- **The Mac App Store version** can't use a cloud as a drive, and can't pack or unpack archives such as `.zip`.
- **iPhone and iPad** run schedules in the background only when iOS allows it.

The [full comparison](docs/guide/platforms.md) lists every feature on every version, with the reasons.

<a id="-downloads"></a><a id="-pricing"></a><a id="-on-linux"></a><a id="-where-its-known-to-work"></a>

## Downloads and price

**The downloads are free.** The store versions have a small fee. It helps pay for the signing certificates
and the store fees that come with publishing Airclone, and it buys no extra features. A store also installs updates
for you.

| Your device | Free download | Store version (small fee) |
| :--- | :--- | :--- |
| **Windows** 10 or 11 | **[Installer](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-setup-x64.exe)** · [portable .zip](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-windows-x64.zip) · [.msix](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone.msix) | [Microsoft Store](https://apps.microsoft.com/detail/9PJ6LRTS2B8X) |
| **Mac** (macOS 13 or newer) | **[.dmg](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-macos.dmg)** · [.zip](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-macos.zip) · [Homebrew](docs/guide/installing.md#with-homebrew-on-a-mac) | [App Store](https://apps.apple.com/app/id6790176897) |
| **Linux** (most PCs) | **[AppImage](https://github.com/GigaionLLC/Airclone/releases/latest/download/Airclone-x86_64.AppImage)** · [Flatpak](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone.flatpak) · [.tar.gz](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-linux-x64.tar.gz) | |
| **Linux on ARM** (such as Raspberry Pi 4 or 5) | **[AppImage](https://github.com/GigaionLLC/Airclone/releases/latest/download/Airclone-aarch64.AppImage)** · [Flatpak](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-aarch64.flatpak) · [.tar.gz](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-linux-arm64.tar.gz) | |
| **Android** phone, tablet, TV | **[.apk](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-android-universal.apk)** · smaller: [arm64](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-android-arm64-v8a.apk), [arm32](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-android-armeabi-v7a.apk), [x86_64](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-android-x86_64.apk) | [Google Play](https://play.google.com/store/apps/details?id=com.gigaionllc.airclone) |
| **iPhone and iPad** (iOS 15 or newer) | [TestFlight beta](https://testflight.apple.com/join/kHRBzZnc) · [.ipa to sideload](https://github.com/GigaionLLC/Airclone/releases) | [App Store](https://apps.apple.com/app/id6790176897), one purchase with the Mac |
| **Server** | [Docker image](docs/guide/docker.md) `ghcr.io/gigaionllc/airclone` | |

Not sure? Take the one in bold. [Which download to pick](docs/guide/installing.md) explains the
others and lists the [Linux systems it is known to work on](docs/guide/installing.md#where-it-is-known-to-work).
Older versions, release notes and checksums are on the [Releases](https://github.com/GigaionLLC/Airclone/releases) page.

## First steps

1. **Install and open Airclone.** rclone is included; there is nothing else to install.
2. **Pick a style.** You can change it later.
3. **Add your first cloud.** Choose **Add a remote**, pick your service and sign in. (*Remote* is rclone's word for a
   storage place you have connected.)
4. **Open it and copy something.** Use copy and paste, or drag a file to another folder.

[Getting started](docs/guide/getting-started.md) goes through this in detail.

**Do you use Google Drive or Google Photos?** From April 1, 2027, Google will strongly limit the sign-in that all apps
with rclone share, so it will be slow and often fail. Airclone can't change that, but
[a sign-in of your own](docs/guide/google-drive.md) avoids it. Making one takes about ten minutes, once.

## Help and questions

- **How do I…?** Look in the [user guide](docs/guide/README.md), search it on [airclone.app](https://airclone.app/guide/), or ask in [Discussions](https://github.com/GigaionLLC/Airclone/discussions).
- **Something is broken?** See [When something goes wrong](docs/guide/troubleshooting.md), then
  [open an issue](https://github.com/GigaionLLC/Airclone/issues). It helps to attach the report from **Settings →
  Diagnostics → Problem report**. Passwords and keys are removed from it.
- **Found a security problem?** Please use **Report a vulnerability** on the
  [Security page](https://github.com/GigaionLLC/Airclone/security), not an issue.
- **What about my data?** Airclone collects nothing. See [Privacy](PRIVACY.md).

## 🤖 Built by AI

Airclone is AI-authored under Gigaion, LLC's direction. Review it with the same judgment you would
apply to any production tool you trust with your files. The name can be read two ways: **(AI)rclone**, a companion
to rclone built by AI, and **air + clone**, copying your files through the air from cloud to cloud.

## Contributing

Bug reports help the most. Code is welcome too: please read [CONTRIBUTING.md](CONTRIBUTING.md) first.
There is nothing to sign: your contribution becomes the property of Gigaion, LLC, which may publish it under any license, and you may
go on using your own work however you like. [The exact terms](CONTRIBUTING.md#your-contribution-and-its-rights)

For developers: [how the code is organized and built](wiki/core/04-directory-structure.md),
[architecture](wiki/core/08-core-architecture.md), [all technical pages](wiki/core/00-system-index.md) and the
[roadmap](dev/backlog/feature-backlog.md). For IT departments: [enterprise readiness](wiki/core/19-enterprise-readiness.md)
and [security](wiki/core/15-security.md). AI agents start at [AGENT.md](AGENT.md).

If Airclone is useful to you, a star helps other people find it.

<a href="https://star-history.com/#GigaionLLC/Airclone&Date"><picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=GigaionLLC/Airclone&type=Date&theme=dark">
  <img alt="Airclone star history" src="https://api.star-history.com/svg?repos=GigaionLLC/Airclone&type=Date" width="480">
</picture></a>

## License

[GNU Affero General Public License v3.0](LICENSE) (AGPLv3). Copyright © 2026 Gigaion, LLC. Built on rclone.
The licenses of everything inside Airclone are in the app, under **Settings → About → Licenses**.
