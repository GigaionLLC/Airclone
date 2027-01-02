# Which download to pick

Every platform has a download, and most have a store version too. This page helps you choose, explains
the three Linux files, and lists the systems Airclone is known to work on. The links to the files are in
the [README](../../README.md#downloads-and-price).

## Store or direct download

It is the same app. They differ in three ways:

- **Price.** A direct download is free. A store version has a small fee, which helps pay for the signing
  certificates and the store fees that come with publishing Airclone. It buys convenience, not features.
  You can also build Airclone from source yourself. There are no accounts and no locked features.
- **Updates.** A store installs new versions for you. With a direct download you do it yourself: see
  [Keeping Airclone up to date](getting-started.md#keeping-airclone-up-to-date).
- **Older rclone program.** Direct Windows, macOS and Linux downloads fetch rclone 1.75.2 from rclone.org
  (about 30 MB) the first time you choose it in program mode; the Microsoft Store and marked Flathub
  packages carry it inside, and Google Play downloads the older engine when you choose it.

On a Mac there is one more difference. The App Store version runs in Apple's sandbox, so it cannot
mount drives, show files in Finder or work with archives. The direct download can.
[What works on each platform](platforms.md) compares every build.

Which file to take:

- **Windows:** the installer (`airclone-setup-x64.exe`). The portable `.zip` runs from any folder without
  installing. The `.msix` is the package the Microsoft Store uses.
- **macOS:** the `.dmg`. The `.zip` holds the same app. If you use Homebrew, see [below](#with-homebrew-on-a-mac).
- **Linux:** the AppImage. [More about the three files](#linux) is below.
- **Android:** the universal `.apk`. The others are the same app for one kind of processor each, and
  smaller. It runs on phones, tablets and Android TV, from Android 8.
- **iPhone and iPad:** the App Store or the free
  [TestFlight beta](https://testflight.apple.com/join/kHRBzZnc). The unsigned `.ipa` on the Releases page
  is for AltStore, SideStore or Sideloadly, which sign it with your own Apple ID.
- **A server:** the [Docker image](docker.md).

**Signatures.** The Windows app and installer are code-signed (Azure Artifact Signing, "Gigaion, LLC").
The macOS download is signed with a Developer ID and notarized by Apple, so macOS opens it without a
warning.

**The rclone engine**, the part that talks to the clouds, comes in the two newest rclone
versions, 1.76.1 and 1.75.2, on every platform. The direct Windows, macOS and Linux downloads,
and the `.flatpak` from the Releases page, carry both versions' in-process libraries and the
current program. When you choose 1.75.2 in program mode (Auto or Binary), Airclone downloads its
program from rclone.org (about 30 MB) the first time and checks it before using it. The Microsoft
Store `.msix`, the Flathub build and the Docker image carry both programs inside. On Google Play
the older one is downloaded when you choose it: see
[First launch: the engine](getting-started.md#first-launch-the-engine).

**Test versions** have `-rc` in their name and are marked *pre-release* on the Releases page. The stores
only get final versions.

## With Homebrew on a Mac

```
brew install --cask gigaionllc/tap/airclone
```

This installs the same app as the direct download, and puts the command
[`airclone-cli`](command-line.md) on your command line. `brew update` and then `brew upgrade --cask airclone` bring
it up to date, and `brew uninstall --cask airclone` removes it. The list that Homebrew reads is
[GigaionLLC/homebrew-tap](https://github.com/GigaionLLC/homebrew-tap).

## Linux

Three ways, all on the Releases page. Pick by how your desktop likes to install things:

Each comes for **x86_64** (most PCs) and **ARM64** (Raspberry Pi 4/5 on a 64-bit OS, ARM servers and laptops; file names with `aarch64` / `arm64`). Run `uname -m` if unsure: `x86_64` or `aarch64`.

| Download | What it is |
| :--- | :--- |
| `Airclone-x86_64.AppImage` | One file. `chmod +x` it and run it — it carries its own libraries, so nothing needs installing. **Start here if you are not sure.** |
| `airclone.flatpak` | `flatpak install --user ./airclone.flatpak`. Integrates with your software centre, but **does not update itself**: it is a single file, so `flatpak update` refreshes the GNOME runtime it uses and not Airclone. **Settings → Updates** tells you whether there is a newer release; install the new `.flatpak` over the old one. **Mounting needs one extra permission** you grant yourself, because it lets Airclone run commands outside the sandbox — see [mounting from the Flatpak](mount-and-share.md#mounting-from-the-flatpak-needs-one-permission). Everything else works without it. |
| `airclone-linux-x64.tar.gz` | The raw files, for packaging it yourself or putting it where you want. Needs `libmpv`, `libsecret-1`, `libasound2` and `libayatana-appindicator3` (the tray icon) installed already — the other two carry their own. |

All three include both rclone engine libraries and the current program. Choosing rclone 1.75.2
in program mode downloads its program from rclone.org (about 30 MB) the first time; after that it
works offline. The Flathub build carries both programs inside. The
AppImage uses your system's ALSA (`libasound2`) when you have one — replacing a working
one would break your machine's own sound setup — and carries a last-resort copy so it
still starts on a slim system that has none. It does the same for OpenGL ES
(`libGLESv2`), used only when your system has a graphics driver but not that one library,
which is the usual case on WSL.

**Mounting** a remote as a drive works from the AppImage and the tar.gz, into a folder such
as `~/Airclone/gdrive`, once FUSE is installed (`sudo apt install fuse3`). It did not work on
Linux before v0.13.6.

## Where it is known to work

What we know, and how we know it:

- ✅ **Confirmed by users:** someone ran it there and told us. Usually that was a problem report, which we fixed.
- 🧪 **Tested by us:** every release build, or our own machines.
- ❔ **Expected to work:** inside the supported range, but not confirmed yet.
- ❌ **Not supported.**

Running it somewhere not listed? [Tell us](https://github.com/GigaionLLC/Airclone/issues) and we'll add it.

**Windows** (x64; minimum Windows 10)

| System | Status | Notes |
| :--- | :--- | :--- |
| Windows 11 | ✅ 🧪 | Our development machines. Installer verified end to end in v0.5.7. Every build is also tested on GitHub's Windows Server runners. |
| Windows 10 | ✅ | Confirmed by a user. Their blank-window startup bug (an empty card reader) was fixed in v0.8.3. |
| Windows on ARM (Windows 11) | ❔ | No ARM build. The x64 build should run under Windows' built-in emulation. |
| Windows 8.1 and older | ❌ | The installer requires Windows 10. |

**macOS** (one universal app for Apple Silicon and Intel; minimum macOS 13 Ventura, which rclone needs)

| System | Status | Notes |
| :--- | :--- | :--- |
| Current macOS, Apple Silicon | 🧪 | Every build runs on GitHub's latest macOS runner. Each Mac App Store release also passes Apple's review. |
| Intel Macs | ❔ | Included in the universal app, but not confirmed yet. |
| macOS 13 | ❔ | Within the stated minimum, but not confirmed yet. |
| macOS 12 and older | ❌ | Below the minimum. |

**Linux** (x86_64 and ARM64)

The AppImage and the tar.gz need glibc 2.38 or newer, which means Ubuntu 24.04 or newer. The Flatpak brings its own runtime, so it's the one to try on older systems.

| Distribution | Desktop / display | Status | Notes |
| :--- | :--- | :--- | :--- |
| Arch Linux (rolling) | niri (Wayland), 4K, Intel graphics | ✅ 🧪 | Confirmed by a user with the tar.gz. The too-small UI on 4K is fixed in v0.24.0 (`Interface size`, #32). The AppImage crash on Mesa 26.2 is fixed in v0.25.1 (#38). Every build starts the AppImage on Arch; the old v0.24.1 crashes there, so the check is known to catch it. |
| Ubuntu 24.04 LTS | — | ✅ 🧪 | Confirmed by a user. Startup problems on a clean install were fixed in v0.8.x. Every build is made and tested here, on x86_64 and ARM64. |
| Windows WSL2 (Ubuntu) | WSLg | ✅ | Confirmed by a user. Startup (v0.13.6) and typing (v0.13.7) fixed. |
| Fedora (current) | — | 🧪 | Every build starts the AppImage on Fedora. |
| Debian 13 (trixie) | — | 🧪 | Every build starts the AppImage on Debian 13. |
| Linux Mint 22+, Pop!_OS 24.04, Kubuntu / Xubuntu 24.04+, elementary OS 8, Zorin OS 18 | — | ❔ | Built on Ubuntu 24.04, which these share. |
| openSUSE Tumbleweed, Manjaro, EndeavourOS, CachyOS | — | ❔ | Rolling releases, like Arch. |
| Raspberry Pi OS (64-bit, Trixie) | — | ❔ | Use the ARM64 build. |
| Ubuntu 22.04, Debian 12, Raspberry Pi OS Bookworm, RHEL / Rocky / Alma 9 | — | ❌ AppImage, tar.gz · ❔ Flatpak | glibc is too old for the AppImage and tar.gz. The Flatpak should work, but isn't confirmed yet. |

## What the version numbers mean

Airclone has been stable since 1.0, which followed more than 70 beta releases. Version numbers follow
[semantic versioning](https://semver.org/):

- **1.2.1 after 1.2.0** would only fix things.
- **1.3.0 after 1.2.0** adds features.
- **2.0.0** would be for a change to how your saved remotes, tasks or settings work. The release notes
  would say so.

## Related pages

- [Getting started](getting-started.md): the first launch and your first cloud
- [What works on each platform](platforms.md): every feature on every build
- [The command line](command-line.md): where `airclone-cli` is in each download
- [AI assistants](ai-assistants.md): connecting an AI program to Airclone
- [When something goes wrong](troubleshooting.md)
