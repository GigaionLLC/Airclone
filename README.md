<h1 align="center">Airclone</h1>

<p align="center">
  <b>All your clouds in one file manager.</b><br>
  Open Google Drive, OneDrive, Dropbox and many others next to the files on your own computer,<br>
  and copy between them as if they were ordinary folders.
</p>

<p align="center">
  <b><a href="#downloads-and-price">Download</a></b> for Windows, macOS, Linux, Android, iPhone and iPad
  &nbsp;·&nbsp; <a href="#first-steps">First steps</a>
  &nbsp;·&nbsp; <a href="docs/guide/README.md">User guide</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/two-folders-dark.png">
    <img alt="Airclone with folders of two clouds side by side" src="docs/screenshots/two-folders-light.png" width="860">
  </picture>
</p>

Airclone is free and open source. There is no Airclone account, and your files never pass through us:
they go directly between your device and the clouds you use.

The work underneath is done by [rclone](https://rclone.org/), a well-known free program that is normally
used by typing commands. With Airclone you don't need to know any of them.

## Pick the style you know

Airclone can look and work like the file manager you are used to. You pick a style the first time you
open it. Any style runs on any computer, and you can change it any time in **Settings → Appearance**.

### Windows Style, like Windows Explorer

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/style-windows-dark.png">
  <img alt="A folder in Windows Style: tabs on top, a command bar, and a navigation pane on the left" src="docs/screenshots/style-windows-light.png" width="860">
</picture>

### macOS Style, like Finder

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/style-macos-dark.png">
  <img alt="The same folder in macOS Style: a toolbar on top and a side bar on the left" src="docs/screenshots/style-macos-light.png" width="860">
</picture>

### Linux Style, like Nautilus

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/style-linux-dark.png">
  <img alt="The same folder in Linux Style: one header bar and a side bar on the left" src="docs/screenshots/style-linux-light.png" width="860">
</picture>

Every style has a light and a dark version, and follows your system by default. See both: Windows [light](docs/screenshots/style-windows-light.png) and
[dark](docs/screenshots/style-windows-dark.png), macOS [light](docs/screenshots/style-macos-light.png) and
[dark](docs/screenshots/style-macos-dark.png), Linux [light](docs/screenshots/style-linux-light.png) and
[dark](docs/screenshots/style-linux-dark.png).

The Windows, macOS and Linux [downloads from this page](#downloads-and-price) have all three styles. For
the store versions, see [what works on each platform](docs/guide/platforms.md#browsing-and-files).

<sub>Airclone is made by Gigaion, LLC. It is not made by, or connected with, Microsoft, Apple or the GNOME project.</sub>

## What you can do with it

- **See everything in one place.** Google Drive, OneDrive, Dropbox, Amazon S3, your own server, the disks of your
  computer: [rclone](https://rclone.org/) knows more than 70 kinds of storage.
- **Copy from one cloud to another.** Drag files across, or copy and paste them.
- **Look before you download.** Pictures, PDFs, videos and music open inside Airclone.
- **Back up a folder.** Choose what, where and how often. Older versions of changed files are kept.
- **Keep two folders the same.** This is called *sync*. You can do a trial run first, which changes nothing.
- **Save your phone's photos** to a cloud by themselves (Android).
- **Use a cloud like a drive** on your computer, so that other programs can open its files. This is
  called *mounting*, and it needs [a small extra driver](docs/guide/mount-and-share.md#where-mounting-works).
- **Encrypt your files** and their names before they are uploaded, so that they can't be read without your password.

## A small tour

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/transfers-dark.png">
  <img alt="The list of transfers, with progress and speed" src="docs/screenshots/transfers-light.png" width="860">
</picture>

**You see what is happening.** Every copy is in the list of transfers, with its progress, speed and time
left. You can stop it there.

**It asks before it replaces.** When you paste or drop a file and one with that name is already there, you
choose: skip it, replace it, or keep both. [More about copying](docs/guide/transferring.md#when-a-name-already-exists)

**It warns you about sync.** Sync makes one folder match another, so it also deletes what the other one
doesn't have. Airclone says so when you start one, and offers a trial run. [How sync works](docs/guide/transferring.md#the-four-modes)

**It can work on a schedule.** On Windows and Android, that also works while Airclone is closed. On
macOS and Linux, Airclone has to be open, but it can stay out of the way
[in the tray](docs/guide/tray.md). [More about schedules](docs/guide/scheduling.md)

## On a phone, tablet or TV

<p align="center">
  <img src="docs/screenshots/android-files.png" alt="Airclone on an Android phone: folders on the phone, and clouds" width="230">
  &nbsp;&nbsp;
  <img src="docs/screenshots/android-browser.png" alt="Airclone on an Android phone: photos in a cloud" width="230">
  &nbsp;&nbsp;
  <img src="docs/screenshots/android-automation.png" alt="Airclone on an Android phone: a backup on a schedule" width="230">
</p>

Airclone runs on Android phones and tablets, iPhone, iPad and Android TV. A tablet has room for the larger
layout, and on a TV you use the remote control. On Android, transfers continue
while you use other apps. An iPhone or iPad gives them about 30 seconds, then they wait until you come back.

## In a browser

A computer or home server that runs Airclone can show it in the browser of any other device. Turn this on in
**Settings → Remote access**. It always asks for a password, and other devices can only reach it
if you allow that. The work is done by the computer Airclone runs on, so a long copy goes on after you close
the browser. See the [Web UI guide](docs/guide/web-ui.md), or [run it with Docker](docs/guide/docker.md).

## What works on each platform

Most features are everywhere. These are the big differences:

- **Phones, tablets and TVs** can't use a cloud as a drive, and can't show Airclone to other browsers.
- **The Mac App Store version** can't use a cloud as a drive, and can't pack or unpack archives
  such as `.zip`. The download from this page can.
- **iPhone and iPad** run schedules in the background only when iOS allows it.

The [full comparison](docs/guide/platforms.md) lists every feature on every version, with the reasons.

<a id="-downloads"></a><a id="-pricing"></a>

## Downloads and price

**The downloads are free.** The store versions have a small fee. It pays only for the certificates and
memberships that the stores require, and it buys no extra features. A store also installs updates for you.

| Your device | Free download | Store version (small fee) |
| :--- | :--- | :--- |
| **Windows** 10 or 11 | **[Installer](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-setup-x64.exe)** · [portable .zip](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-windows-x64.zip) · [.msix](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone.msix) | [Microsoft Store](https://apps.microsoft.com/detail/9PJ6LRTS2B8X) |
| **Mac** (macOS 10.15 or newer) | **[.dmg](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-macos.dmg)** · [.zip](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-macos.zip) | [App Store](https://apps.apple.com/app/id6790176897) |
| **Linux** (most PCs) | **[AppImage](https://github.com/GigaionLLC/Airclone/releases/latest/download/Airclone-x86_64.AppImage)** · [Flatpak](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone.flatpak) · [.tar.gz](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-linux-x64.tar.gz) | |
| **Linux on ARM** (such as Raspberry Pi 4 or 5) | **[AppImage](https://github.com/GigaionLLC/Airclone/releases/latest/download/Airclone-aarch64.AppImage)** · [Flatpak](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-aarch64.flatpak) · [.tar.gz](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-linux-arm64.tar.gz) | |
| **Android** phone, tablet, TV | **[.apk](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-android-universal.apk)** · smaller: [arm64](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-android-arm64-v8a.apk), [arm32](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-android-armeabi-v7a.apk), [x86_64](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-android-x86_64.apk) | [Google Play](https://play.google.com/store/apps/details?id=com.gigaionllc.airclone) |
| **iPhone and iPad** (iOS 13 or newer) | [TestFlight beta](https://testflight.apple.com/join/kHRBzZnc) · [.ipa to sideload](https://github.com/GigaionLLC/Airclone/releases) | [App Store](https://apps.apple.com/app/id6790176897), one purchase with the Mac |
| **Server** | [Docker image](docs/guide/docker.md) `ghcr.io/gigaionllc/airclone` | |

Not sure? Take the one in bold. [Which download to pick](docs/guide/installing.md) explains the
others and lists the [Linux systems it is known to work on](docs/guide/installing.md#where-it-is-known-to-work).
Older versions, release notes and checksums are on the [Releases](https://github.com/GigaionLLC/Airclone/releases) page.

## First steps

1. **Install and open Airclone.** On a Mac, the free download may ask to fetch rclone. Press **Download rclone engine**.
2. **Pick a style.** You can change it later.
3. **Add your first cloud.** Choose **Add a remote**, pick your service and sign in. *Remote* is
   rclone's word for a storage place you have connected.
4. **Open it and copy something.** Use copy and paste, or drag a file to another folder.

[Getting started](docs/guide/getting-started.md) goes through this in detail.

## Help and questions

- **How do I…?** Look in the [user guide](docs/guide/README.md) or ask in [Discussions](https://github.com/GigaionLLC/Airclone/discussions).
- **Something is broken?** See [When something goes wrong](docs/guide/troubleshooting.md), then
  [open an issue](https://github.com/GigaionLLC/Airclone/issues). It helps to attach the report from
  **Settings → Diagnostics → Problem report**. Passwords and keys are removed from it.
- **Found a security problem?** Please don't open an issue. Use **Report a vulnerability** on the
  [Security page](https://github.com/GigaionLLC/Airclone/security).
- **What about my data?** Airclone collects nothing. See [Privacy](PRIVACY.md).

## 🤖 Built by AI

Airclone is AI-authored under Gigaion, LLC's direction. Review it with the same judgment you would
apply to any production tool you trust with your files.

The name can be read two ways: **(AI)rclone**, a companion to rclone built by AI, and **air + clone**,
copying your files through the air from cloud to cloud.

## Contributing

Bug reports help the most. Code is welcome too: please read [CONTRIBUTING.md](CONTRIBUTING.md) first.
Everyone who contributes code signs the [Contributor Agreement](CLA.md) once. It transfers the copyright in the
contribution to Gigaion, LLC, and gives you a license back to use your own work however you like.

For developers: [how the code is organized and built](wiki/core/04-directory-structure.md),
[architecture](wiki/core/08-core-architecture.md), [all technical pages](wiki/core/00-system-index.md),
[roadmap](dev/backlog/feature-backlog.md). For IT departments:
[enterprise readiness](wiki/core/19-enterprise-readiness.md) and [security](wiki/core/15-security.md).
AI agents start at [AGENT.md](AGENT.md).

If Airclone is useful to you, a star helps other people find it.

<a href="https://star-history.com/#GigaionLLC/Airclone&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=GigaionLLC/Airclone&type=Date&theme=dark">
    <img alt="Airclone star history" src="https://api.star-history.com/svg?repos=GigaionLLC/Airclone&type=Date" width="480">
  </picture>
</a>

## License

[GNU Affero General Public License v3.0](LICENSE) (AGPLv3). Copyright © 2026 Gigaion, LLC. Built on rclone.
