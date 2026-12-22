<h1 align="center">Airclone</h1>

<p align="center">
  <b>A modern, intuitive, cross-platform GUI for <a href="https://rclone.org/">rclone</a>.</b><br>
  <i>Make every cloud feel like a local folder — on every device.</i>
</p>

<p align="center">
  <i>Windows · macOS · Linux · Android · iOS — one codebase</i>
</p>

<p align="center">
  <b>Get it from a store</b> (auto-updating, signed by the platform) —<br>
  <a href="https://apps.apple.com/app/id6790176897">App Store</a> · iPhone, iPad &amp; Mac &nbsp;|&nbsp;
  <a href="https://play.google.com/store/apps/details?id=com.gigaionllc.airclone">Google Play</a> · Android &nbsp;|&nbsp;
  <a href="https://apps.microsoft.com/detail/9PJ6LRTS2B8X">Microsoft Store</a> · Windows<br>
  <sub>or download a free build from <a href="https://github.com/GigaionLLC/Airclone/releases">Releases</a> — same app, see <a href="#-pricing">Pricing</a></sub>
</p>

<p align="center">
  <b>👉 <a href="docs/guide/platforms.md">See what works on your platform</a></b> — a feature checklist for every build and store
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/explorer-hero-dark.png">
    <img alt="Airclone dual-pane cloud file explorer — dragging a file from Google Drive to OneDrive" src="docs/screenshots/explorer-hero.png" width="860">
  </picture>
</p>

---

## ✅ Stable since 1.0

Airclone 1.0 is the first stable release. More than 70 beta releases across Windows,
macOS, Linux, Android and iOS are behind it, and it now ships on every store from one automated
release process. From 1.0 on, version numbers follow [semantic versioning](https://semver.org/):
a patch release only fixes things, a minor release adds features, and anything that changes how
your saved remotes, tasks or settings work waits for a major version and is called out in the
release notes.

**Issues are welcome, and encouraged** — [open one
here](https://github.com/GigaionLLC/Airclone/issues). If you can, attach a problem report
(**Settings → Diagnostics → Problem report → Copy report**): it names your version, platform and
package, and secrets are stripped as it is recorded. For a security problem, please use **Report a
vulnerability** under the [Security tab](https://github.com/GigaionLLC/Airclone/security) instead of
a public issue.

**Questions, ideas and how-tos** go in
[Discussions](https://github.com/GigaionLLC/Airclone/discussions) — ask how to set up a remote,
suggest a feature, or show what you built with it. Issues stay for things that are broken.

---

## What is Airclone?

[rclone](https://rclone.org/) is an extraordinarily capable tool for moving files across 70+ cloud
storage systems — but it's a command-line program. **Airclone turns that power into a point-and-click
experience**, and brings it to the desktop *and* the phone:

- 🗂️ **One UI for every backend** — S3, Google Drive, Dropbox, SFTP, WebDAV, local disks… all appear
  as peers in a single list, with the same rows, gestures, and context menu.
- 🖐️ **Direct manipulation** — drag a folder from one cloud to another to copy it; the transfer runs
  as a live job. Easy one-click sync, and a dry-run mode that runs a job without writing anything.
- ⏰ **Sync & schedule** — Copy, Move, Sync (make the destination match) or Two-way; mark a folder as
  the sync source, then later sync it INTO wherever you are standing. Save a job and run it on a
  schedule *(on **Windows** and **Android** a schedule also fires with Airclone closed — Task
  Scheduler, or a WorkManager poll on the phone; on macOS and Linux it runs while Airclone is open,
  and iOS has no scheduling yet — see [Scheduling](wiki/features/feat-scheduling.md))*. A repeating
  Sync always carries a delete cap, and tripping it pauses every schedule until you look.
- 🗄️ **Back up & restore** — *Back up a folder* asks three things (what, where, how often) and
  creates a copy-only task that keeps overwritten files as versions, with a retention window and a
  cleanup that shows what it would delete before it does. Restore is the file browser opened at the
  backup, so copying back goes through the same overwrite guard as everything else. Desktop and
  Android — see [Backup & Restore](wiki/features/feat-backup.md).
- 📷 **Camera-roll backup** *(Android)* — DCIM, plus any folders you add, mirrored to a remote on
  the background schedule: Wi-Fi-only by default, videos on their own toggle, never deleting from
  the phone.
- 🌲 **Tree view** *(desktop)* — a fourth view mode beside list, grid and media: expand folders in
  place, several at once, with the Details columns; selection and every right-click action work
  from a node.
- 💽 **Make it local** — mount a remote as a drive on desktop, or hand any file straight to another
  app from your phone with **Open in another app** and the share sheet.
- 🔒 **Free, open-source, and private** — local-only, no telemetry. All manual power stays free.
- 🏢 **Designed for IT, without phoning home** — what ships today is the immovable part: no account,
  no telemetry, no Airclone-operated endpoint, and mount, serve, reveal-in-file-manager and
  archive each behind a single kill-switch provider — the seam a policy source would flip, and the one the Mac App Store
  build already flips. The wider surface — MDM policy, Vault/KMS
  secrets, on-prem audit, an optional self-hosted control plane — is a specified, phased posture, not
  a shipped feature: [Enterprise Readiness](wiki/core/19-enterprise-readiness.md). Any enterprise
  control that lands flows only through customer-owned channels.

> **Status: 1.x, stable** — the free Windows, macOS, Linux and Android builds ship on the
> [Releases](https://github.com/GigaionLLC/Airclone/releases) page: **Windows** builds are code-signed
> (Azure Artifact Signing, "Gigaion, LLC") and **macOS** builds are Developer ID **signed +
> notarized**. Airclone is also listed on the **App Store** (iOS and macOS), the **Microsoft Store**
> (Windows), and **Google Play** (Android); each release reaches every store at about the same time.
> Windows and Android builds bundle the rclone engine (no first-run download). Stack:
> **Flutter** over a single `RcloneClient` seam — see [Architecture at a glance](#-architecture-at-a-glance).

## ✅ What works on each platform

**Not every feature is on every platform.** Some operating systems and stores do not allow certain
things, and a few features are not built yet on every platform. The big ones:

- 📱 **Phones and tablets cannot mount a drive, serve to your network, or host the Web UI.** Android
  and iOS do not let an app add a filesystem driver, and they stop apps running in the background.
  You can still *open* a computer's Web UI from your phone's browser.
- 🍎 **The Mac App Store build runs in Apple's sandbox**, so it cannot mount, show files in Finder,
  or work with archives. The signed download from Releases can.
- 🪟 **The Microsoft Store build** is the same as the installer, except that the app and its rclone
  engine update only through the Store.
- ⏰ **Scheduled tasks run with Airclone closed only on Windows and Android.** On macOS and Linux they
  run while it is open, which includes sitting in the tray with the window closed. iOS runs them
  only when iOS allows.
- 🔧 **Some features stay hidden until you turn on Advanced mode** in Settings: mounting, serving,
  two-way sync and the command console among them.

### 👉 **[Open the full platform comparison →](docs/guide/platforms.md)**

It is a checklist of every feature on every build: Windows, Microsoft Store, macOS, Mac App Store,
Linux, Flatpak, Android (Google Play and APK), Android TV, iPhone and iPad. It marks which features
need Advanced mode and explains why each missing feature is missing. **Check it before you choose
which build to install.**

## 📸 A tour

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/transfer-running.png" alt="Live transfer job with speed and ETA"><br><sub><b>Live transfers</b> — every copy is an observable job: progress, speed, ETA, pause/cancel.</sub></td>
    <td width="50%"><img src="docs/screenshots/sync-dry-run.png" alt="Sync dialog with Copy/Move/Sync/Two-way modes and a Dry run button"><br><sub><b>Safe sync</b> — Copy / Move / Sync / Two-way, with filters, an rclone-command preview, and one-click <b>dry-run</b>.</sub></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/native-skins.png" alt="Settings in the colors and shapes of the system, with the choice of light or dark"><br><sub><b>Native skins + dark mode</b> — Explorer, Finder, or GNOME looks, light and dark.</sub></td>
    <td><img src="docs/screenshots/thumbnails-grid.png" alt="Grid view with image thumbnails over a cloud remote"><br><sub><b>Thumbnails everywhere</b> — image/video previews over any remote, cached encrypted (AES-256-GCM).</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><img src="docs/screenshots/conflict-guard.png" alt="Conflict dialog offering Skip, Replace, Keep both" width="720"><br><sub><b>Nothing overwrites silently</b> — paste, Copy/Move to…, download, a drag in from Explorer or Finder, or a hand-off to the other pane: a name collision prompts Skip / Replace / Keep both, and a destination that can't be read transfers nothing rather than assuming it's empty.</sub></td>
  </tr>
</table>

### 🌐 In a browser, from anywhere

<table>
  <tr>
    <td width="62%"><img src="docs/screenshots/webui-desktop.png" alt="Airclone's full desktop interface running in a web browser"><br><sub><b>The whole app, served over HTTPS</b> — <code>airclone --webui</code>, or Settings → Remote access. Not a cut-down web client: the same panes, the same remotes, the same transfers.</sub></td>
    <td width="38%"><img src="docs/screenshots/webui-phone.png" alt="The same Web UI at phone width, showing the touch interface"><br><sub><b>One address, either layout</b> — a narrow screen gets the phone interface automatically. Note the heading: <b>Host computer</b>. Those are the server's disks, not the phone's.</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><img src="docs/screenshots/webui-login.png" alt="The Web UI sign-in page" width="620"><br><sub><b>There is always a password</b> — generated on first launch, no way to turn it off. It listens on <code>127.0.0.1</code> until you say otherwise, and says so loudly when you do. An unauthenticated visitor gets this 4 KB page and nothing else.</sub></td>
  </tr>
</table>

**Everything happens on the machine running Airclone.** Mount a drive from your phone and it mounts on
the server. Start a 200 GB sync and the server does it, at its network speed, and it keeps going after
you close the tab. Full details in [the Web UI guide](docs/guide/web-ui.md).

### 📱 On your phone

<p align="center">
  <img src="docs/screenshots/android-files.png" alt="Airclone on Android — local locations and cloud remotes" width="250">
  &nbsp;&nbsp;
  <img src="docs/screenshots/android-browser.png" alt="Airclone on Android — cloud photos with thumbnails" width="250">
  &nbsp;&nbsp;
  <img src="docs/screenshots/android-automation.png" alt="Airclone on Android — a scheduled backup in Settings → Automation" width="250">
</p>

<p align="center">
  <sub>The full rclone engine ships <b>inside the APK</b> — browse every remote with a touch-first UI,
  run transfers in the background with a live notification, and hand any file to another app with
  <b>Open in another app</b> or the share sheet. Scheduled tasks and backups keep running with
  Airclone closed.</sub>
</p>

### 🗄️ Back up a folder, on a schedule

<p align="center">
  <img src="docs/screenshots/android-backup-wizard.png" alt="The backup wizard: what to back up, where to keep it, how often — and the exact destination path shown before anything is created" width="300">
</p>

<p align="center">
  <sub>Three answers — what, where, how often — and it shows you the folder your files will land in
  <b>before</b> creating anything. A backup only ever <b>copies</b>: never a sync, never a move, never
  a dry run, and a file it replaces is kept beside the new one as a version you can restore.</sub>
</p>

### 📐 The same app on a tablet

<p align="center">
  <img src="docs/screenshots/tablet-shell.png" alt="Airclone on an Android tablet, running the full desktop shell" width="860">
</p>

<p align="center">
  <sub>Above 700dp Airclone switches to the desktop shell — sidebar, dual panes, transfers dock — so a
  tablet gets the same app a PC does rather than a stretched phone layout.</sub>
</p>

## 📚 Documentation

This repo follows a structured documentation methodology. **Agents and contributors start at
[`AGENT.md`](AGENT.md).**

| You want to… | Read |
| :--- | :--- |
| **Check what works on your platform** | **[What works on each platform](docs/guide/platforms.md)**: every feature on every build and store, what needs Advanced mode, and why |
| **Use the app** | [User guide](docs/guide/README.md) — browsing, transferring, backup, scheduling, mounting, the console, and [the Web UI](docs/guide/web-ui.md) |
| Understand the product | [Vision & North Star](wiki/core/01-vision-north-star.md) · [Product Context](wiki/core/02-product-context.md) |
| Understand the architecture | [Core Architecture](wiki/core/08-core-architecture.md) *(framework choice + the `RcloneClient` seam)* |
| Deploy / govern in an org | [Enterprise Readiness](wiki/core/19-enterprise-readiness.md) · [Security](wiki/core/15-security.md) |
| See the layouts | [App Structure & Layouts](wiki/core/05-app-structure.md) *(desktop + mobile wireframes)* |
| Build UI | [Design System](wiki/core/06-design-system.md) · [`DESIGN.md`](DESIGN.md) |
| See the plan | [Feature Backlog](dev/backlog/feature-backlog.md) · [Cross-Platform Plan](dev/plans/cross-platform-architecture-plan.md) |
| Navigate everything | [System Index](wiki/core/00-system-index.md) |

- `wiki/` — long-lived architecture knowledge (the source of truth).
- `dev/` — operational tooling (plans, backlog, logs).
- `Skills/` — the agentic development & documentation skill library. **Gitignored** — vendored per
  machine, not part of a clone.
- `reference/` — **gitignored** competitive research and notes (never committed).

## 🧱 Architecture at a glance

```
UI (Flutter, shared)  →  State (Dart, shared)  →  RcloneClient interface  →  engine
                                     ├─ desktop:  spawn `rclone rcd` + RC HTTP API
                                     │            (or in-process librclone via dart:ffi)
                                     ├─ Android:  the bundled rclone binary as a jniLib,
                                     │            spawned as a loopback `rcd`
                                     └─ iOS / Mac App Store:  in-process librclone via dart:ffi,
                                                  because neither may spawn a subprocess
```

The whole app talks to one `RcloneClient` interface, so ~95% of the code is platform-agnostic, and
one function — `_resolveEngineMode` in `app/lib/src/state/engine_controller.dart` — decides which
engine runs. See [Core Architecture](wiki/core/08-core-architecture.md).

## 🔧 Building & running

The app lives in [`app/`](app/) (Flutter). This machine builds with **Docker locally** (analyze/test)
and **GitHub Actions for the OS-native binaries**. Desktop builds also need a **Rust toolchain** on
PATH (`super_native_extensions` compiles a crate via cargokit). Full details:
[Directory Structure & Build](wiki/core/04-directory-structure.md).

```powershell
docker compose run --rm flutter flutter analyze   # static analysis
docker compose run --rm flutter flutter test      # unit tests
```

**Downloads:** see [Downloads](#-downloads) for every platform and both routes.

**About the rclone engine:** **Windows and Android** builds bundle it, so there is nothing to
download on first launch. Other desktop builds fetch and verify it the first time they run, and can
update it later from Settings — except the Microsoft Store package, which updates its engine only
when the app itself updates, through the Store. Any test build on the Releases page (an `-rc` tag)
is marked pre-release; the stores only ever get final releases.

## ⬇️ Downloads

Every platform, both routes, in one place. **The store column installs and updates itself. The direct
column is the same app, free, installed by you.** They are the same builds from the same CI — the
store fee funds the code-signing certificates those stores require, nothing else.

Direct links always resolve to the **newest release**, so they stay correct as versions move.

| Platform | Store | Direct download | Notes |
| :--- | :--- | :--- | :--- |
| **Windows 10/11** | [Microsoft Store](https://apps.microsoft.com/detail/9PJ6LRTS2B8X) | [Installer `.exe`](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-setup-x64.exe) · [Portable `.zip`](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-windows-x64.zip) · [`.msix`](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone.msix) | Code-signed. rclone engine included. |
| **macOS 10.15+** | [App Store](https://apps.apple.com/app/id6790176897) | [`.dmg`](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-macos.dmg) · [`.zip`](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-macos.zip) | Signed **and notarized** — no Gatekeeper warning. |
| **Linux (x86_64)** | — | [`.AppImage`](https://github.com/GigaionLLC/Airclone/releases/latest/download/Airclone-x86_64.AppImage) · [`.flatpak`](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone.flatpak) · [`.tar.gz`](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-linux-x64.tar.gz) | Start with the AppImage. See [which Linux build](#-on-linux). |
| **Linux (ARM64)** | — | [`.AppImage`](https://github.com/GigaionLLC/Airclone/releases/latest/download/Airclone-aarch64.AppImage) · [`.flatpak`](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-aarch64.flatpak) · [`.tar.gz`](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-linux-arm64.tar.gz) | Raspberry Pi 4/5 (64-bit OS), ARM servers and ARM laptops. From v0.24.0. |
| **Android** | [Google Play](https://play.google.com/store/apps/details?id=com.gigaionllc.airclone) | [Universal `.apk`](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-android-universal.apk) · [arm64](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-android-arm64-v8a.apk) · [arm32](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-android-armeabi-v7a.apk) · [x86_64](https://github.com/GigaionLLC/Airclone/releases/latest/download/airclone-android-x86_64.apk) | Phone, tablet **and Android TV**. rclone engine included. Take the universal APK if unsure. |
| **iPhone / iPad** | [App Store](https://apps.apple.com/app/id6790176897) · [TestFlight beta](https://testflight.apple.com/join/kHRBzZnc) | [Unsigned `.ipa`](https://github.com/GigaionLLC/Airclone/releases) for sideloading (from v0.24.1) | One purchase also covers the Mac app. The `.ipa` is for AltStore, SideStore or Sideloadly, which sign it with your own Apple ID; it does not update itself, and tells you when a new version is out. |
| **In a browser** | — | — | Not a download — the **[Web UI](docs/guide/web-ui.md)** is built into the desktop builds above. |
| **Docker** (server) | — | `ghcr.io/gigaionllc/airclone` | The Web UI on a server, x86_64 and ARM64. **[Docker guide](docs/guide/docker.md)**. From v0.24.0. |

**All releases, with notes and checksums:** [github.com/GigaionLLC/Airclone/releases](https://github.com/GigaionLLC/Airclone/releases)
· [latest](https://github.com/GigaionLLC/Airclone/releases/latest)

> **Which one should I pick?** If your platform has a store listing and you want it to update itself,
> use the store. Otherwise take the first direct link for your platform. Both are the same app.
> The one exception is the Mac: the App Store build is sandboxed and cannot mount drives. Compare
> every build in **[What works on each platform](docs/guide/platforms.md)**.

### Reaching it from another device

You do not need to install anything on the device you are *browsing from*. Turn on the
**[Web UI](docs/guide/web-ui.md)** on the machine that has your remotes — `airclone --webui`, or
Settings → Remote access — and open it in any browser. The layout follows the screen, so a phone gets
the phone interface and a laptop gets the desktop one.

Every mount, every listing and every transfer still happens on the machine running Airclone. The
browser draws the picture.

## 💸 Pricing

**Airclone is free.** Every build on the [Releases](https://github.com/GigaionLLC/Airclone/releases)
page is free to download and install (ad-hoc / sideload), and you can always build it from source
yourself — no fees, no feature gates, no accounts.

The one exception: the store listings carry a small fee. That fee exists solely to fund the
code-signing certificates and developer-program memberships those stores require — it buys
convenience, not features. The store builds and the free builds are the same app.

| Store | Platforms | Listing |
| :--- | :--- | :--- |
| **Apple App Store** | iPhone, iPad (iOS 13+) and Mac (macOS 10.15+) — one purchase covers all three | [apps.apple.com](https://apps.apple.com/app/id6790176897) |
| **Google Play** | Android (phone, tablet, Android TV) | [play.google.com](https://play.google.com/store/apps/details?id=com.gigaionllc.airclone) |
| **Microsoft Store** | Windows 10/11 | [apps.microsoft.com](https://apps.microsoft.com/detail/9PJ6LRTS2B8X) |

What the fee buys is the managed path: the store installs it, keeps it updated, and vouches for the
signature. Everything else — Linux, and any platform you would rather install by hand — is on the
[Releases](https://github.com/GigaionLLC/Airclone/releases) page for free, forever. Both routes are
side by side in [Downloads](#-downloads).

### 🐧 On Linux

Three ways, all on the Releases page. Pick by how your desktop likes to install things:

Each comes for **x86_64** (most PCs) and **ARM64** (Raspberry Pi 4/5 on a 64-bit OS, ARM servers and laptops; file names with `aarch64` / `arm64`). Run `uname -m` if unsure: `x86_64` or `aarch64`.

| Download | What it is |
| :--- | :--- |
| `Airclone-x86_64.AppImage` | One file. `chmod +x` it and run it — it carries its own libraries, so nothing needs installing. **Start here if you are not sure.** |
| `airclone.flatpak` | `flatpak install --user ./airclone.flatpak`. Integrates with your software centre, but **does not update itself**: it is a single file, so `flatpak update` refreshes the GNOME runtime it uses and not Airclone. Airclone checks for new releases and tells you; install the new `.flatpak` over the old one. **Mounting needs one extra permission** you grant yourself, because it lets Airclone run commands outside the sandbox — see [mounting from the Flatpak](docs/guide/mount-and-share.md#mounting-from-the-flatpak-needs-one-permission). Everything else works without it. |
| `airclone-linux-x64.tar.gz` | The raw files, for packaging it yourself or putting it where you want. Needs `libmpv`, `libsecret-1`, `libasound2` and `libayatana-appindicator3` (the tray icon) installed already — the other two carry their own. |

The rclone engine is included in all three; there is nothing else to download. The
AppImage uses your system's ALSA (`libasound2`) when you have one — replacing a working
one would break your machine's own sound setup — and carries a last-resort copy so it
still starts on a slim system that has none. It does the same for OpenGL ES
(`libGLESv2`), used only when your system has a graphics driver but not that one library,
which is the usual case on WSL.

**Mounting** a remote as a drive works from the AppImage and the tar.gz, into a folder such
as `~/Airclone/gdrive`, once FUSE is installed (`sudo apt install fuse3`). It did not work on
Linux before v0.13.6.

### ✅ Where it's known to work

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

**macOS** (one universal app for Apple Silicon and Intel; minimum macOS 10.15 Catalina)

| System | Status | Notes |
| :--- | :--- | :--- |
| Current macOS, Apple Silicon | 🧪 | Every build runs on GitHub's latest macOS runner. Each Mac App Store release also passes Apple's review. |
| Intel Macs | ❔ | Included in the universal app, but not confirmed yet. |
| macOS 10.15 Catalina to macOS 13 | ❔ | Within the stated minimum, but not confirmed yet. |
| macOS 10.14 and older | ❌ | Below the minimum. |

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

## 🗺️ Roadmap

**Phase 0** spikes → **Phase 1** desktop MVP → **Phase 2** mobile are **shipped**, iOS included; most
of **Phase 3** advanced (bisync, crypt, scheduling) landed during the alphas. The big remaining item is
the *automatic* half of cross-device profile sync — an encrypted blob kept on one of your own remotes;
the manual half already ships (encrypted config export/import and an offline QR handoff between a
desktop and a phone). Live queue: [Feature Backlog](dev/backlog/feature-backlog.md) · details in the
[Cross-Platform Plan](dev/plans/cross-platform-architecture-plan.md).

## 🤖 Built by AI

Airclone is AI-authored under Gigaion, LLC's direction. Review it with the same judgment you would
apply to any production tool you trust with your files.

> 🥚 *The name is a double wink:* **Airclone** reads as **(AI)rclone** *— an AI‑built companion to
> [rclone](https://rclone.org/) —* and as **air + clone**, *cloning your files through the "air" across
> the clouds rclone reaches.*

## 🤝 Contributing

Bug reports are the most useful thing right now, so [open an
issue](https://github.com/GigaionLLC/Airclone/issues). Pull requests are welcome too; read
[CONTRIBUTING.md](CONTRIBUTING.md) first. Everyone who contributes code signs the
[Contributor Agreement](CLA.md) once, by posting a comment on their first pull request. It
transfers the copyright in the contribution to Gigaion, LLC, and gives the contributor a license
back to use their own work however they like.

## ⭐ Star history

If Airclone is useful to you, a star helps other people find it — and tells us which parts are worth
the effort.

<a href="https://star-history.com/#GigaionLLC/Airclone&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=GigaionLLC/Airclone&type=Date&theme=dark">
    <img alt="Airclone star history" src="https://api.star-history.com/svg?repos=GigaionLLC/Airclone&type=Date" width="620">
  </picture>
</a>

## License

Airclone is licensed under the **GNU Affero General Public License v3.0** (AGPLv3) — see
[`LICENSE`](LICENSE). Copyright © 2026 Gigaion, LLC. Built on rclone. Contributions are accepted
under the [Contributor Agreement](CLA.md), which assigns their copyright to Gigaion, LLC.
