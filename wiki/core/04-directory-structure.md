---
type: "core"
name: "Directory Structure & Build"
status: "stable"
dependencies: ["08-core-architecture"]
description: "Physical repo layout, where things live, and how to build/dev/release (Docker + GitHub Actions)."
---

# 📁 Directory Structure & Build

**When to read this:** you are about to create a file and need to know which folder owns it, you are
hunting for an existing file and only know what it does, or you are about to run the local Docker
checks, cut a `v*` tag, or install a local test build.

## Repo layout

> The Flutter package itself has its own short readme at
> [`app/README.md`](../../app/README.md) (run/build commands for the app in isolation). This page is
> the repo-wide map; for the operational side of the tree — `dev/`, `docs/`, `.github/workflows/` —
> see the [operational hub](../../dev/README.md).

```
Airclone/
├─ packages/
│  └─ airclone_rc/          # the rclone engine layer, a PURE DART package
│     │                     #   (AGPLv3, path dependency; pub.dev when the
│     │                     #   typed API lands — see wiki/core/08 §3.0)
│     ├─ lib/airclone_rc.dart      # the barrel: what a host may import
│     └─ lib/src/                  # RcloneClient + ObjectUploader,
│                                  #   HttpRcloneClient (spawns `rclone rcd`),
│                                  #   FfiRcloneClient (in-process librclone),
│                                  #   the object server, WindowsChildJob and
│                                  #   the RC wire models
├─ app/                     # The Flutter application (the product)
│  ├─ lib/
│  │  ├─ main.dart          # entry: ProviderScope → AircloneApp
│  │  └─ src/
│  │     ├─ rclone/         # what the APP keeps of the engine layer; the
│  │     │  │                #   rest is the airclone_rc package above
│  │     │  ├─ rclone_engine.dart        # locate / download+verify the rclone binary
│  │     │  ├─ beta_engine.dart          # a beta of rclone, chosen in Settings
│  │     │  ├─ rclone_version.dart       # order and names of rclone's versions
│  │     │  ├─ web_rclone_client.dart    # the Web UI client, talks to OUR server
│  │     │  └─ models/                   # the app's own: Remote, Job, MountOptions
│  │     ├─ state/          # Riverpod controllers (engine, remotes, browser) + pure modules
│  │     │  └─ console/                   # the command console: argv→RC translation,
│  │     │                                #   autocomplete, redaction
│  │     ├─ headless/       # `--run-task` / `--run-due`: no widget tree, no runApp
│  │     └─ ui/             # app shell, home screen, TV shell, format helpers
│  │        ├─ commands/                  # file actions, and the one list of commands and menus built on them
│  │        ├─ shell/                     # the desktop shell, one region per file
│  │        ├─ explorer/                  # the Explorer layout (Windows Style), one region per file
│  │        ├─ layout_kit/                # what every layout with its own file views shares, without a look
│  │        ├─ layouts/                   # what each layout registers, and going from one to another
│  │        ├─ mac/, linux/               # macOS Style and Linux Style: shell, spec and keys; each has its window, one region per file, and its forms for fingers and televisions (`mac_touch_*`, `mac_compact_*` for phones, `*_tv`)
│  │        ├─ icons/                     # our own icon set, drawn in code: AppGlyph and AppArt
│  │        └─ theme/                     # design tokens + AppTheme / the OS skins
│  ├─ test/                 # unit tests (run in the Linux container / CI)
│  ├─ integration_test/ + test_driver/    # the `flutter drive` store-screenshot
│  │                        #   harness, driven by the *-screenshots workflows
│  ├─ windows/ macos/ linux/ android/ ios/   # platform runners + the native handlers
│  └─ pubspec.yaml          # name: airclone · version: <semver>+<build>
├─ wiki/                    # architecture knowledge (source of truth)
├─ dev/                     # plans, backlog, logs, releases, platform + store runbooks
├─ docs/                    # published assets: brand, screenshots, store listing copy
├─ Skills/                  # GITIGNORED agentic dev/doc skill library, one copy per machine
├─ reference/               # GITIGNORED competitive research (never committed)
├─ tool/                    # dev helpers (flutter.ps1/.sh, scaffold.ps1,
│                           #   install/run-windows.ps1) + the store-automation Python
│                           #   scripts (App Store Connect, Play, Microsoft Store) and
│                           #   the CI linters check-docs.py / check-workflows.py —
│                           #   inventory in dev/README.md
├─ .github/                 # workflows/ — build & verify, release, the Apple / Play /
│                           #   Microsoft submission lanes, the librclone builders;
│                           #   actions/ — composite actions the workflows call
│                           #   (ensure-mingw, the cgo setup the Windows librclone
│                           #   build needs); scripts/ — notarize.sh —
│                           #   inventory in dev/README.md
└─ docker-compose.yml       # the `flutter` dev container
```

**This map names categories, not counts.** `tool/` and `.github/workflows/` both grow; an enumeration
here would be wrong within a release. [`dev/README.md`](../../dev/README.md) is the one place that
lists each script and workflow with what it does, and
[`docs/store/README.md`](../../docs/store/README.md) is the one place that maps the store-facing side.

Version strings carry no prerelease suffix: the `-alpha.N` / `-beta.N` scheme was dropped at v0.3.0,
and `pubspec.yaml` reads `<semver>+<build>` (the `+N` is the Android version code and the iOS build
number, and it must increase on every store upload).

The **shared core** (`lib/src/rclone` interface, `models`, `state`, `ui`) is platform-agnostic;
Windows is the reference implementation. Only the engine **transport** and OS-integration bits are
platform-specific — see [08-core-architecture.md](08-core-architecture.md).

## Build & dev workflow

This machine has **no native Flutter/Visual Studio** — we use **Docker (linux/amd64) for local
checks** and **GitHub Actions for the OS-native binaries** (a Linux container cannot build a Windows
or macOS desktop app).

A native **desktop** build also needs a **Rust toolchain** on `PATH`: `super_native_extensions`
compiles a crate through cargokit.

### Building without internet

A build with no network during the build needs three inputs ready beforehand. Prepare them on a
machine that has internet:

- **Flutter 3.47.0 with its web files.** The SDK itself comes from Flutter's release archive. Its
  web files — the web engine and the files that draw the app in the browser — come from Flutter's
  download server when you run `flutter precache --web` (or any `flutter build web`) once.
- **The Dart packages.** Run `flutter pub get` in `app/` and `dart pub get` in
  `packages/airclone_wire/`; the packages come from `pub.dev` and stay in the pub cache. The two
  packages inside this repository (`packages/airclone_rc`, `packages/airclone_ipc`) need no
  download.
- **The web fonts.** They are the files listed in `app/tool/web_fonts.sha256`, which
  `dart tool/web_fonts.dart fetch` normally downloads from `fonts.gstatic.com`. Keep a copy in one
  folder at the same relative paths as that file lists (for example `notosans/v37/...woff2`); a
  connected build leaves exactly that folder in `app/.dart_tool/web_fonts/`.

Then, with no network:

1. In `app/`, `flutter pub get --offline` writes the package links from the pub cache.
2. `flutter build web --release --no-web-resources-cdn --no-pub` builds the Web UI into
   `app/build/web`. `--no-pub` stops Flutter from asking `pub.dev` again.
3. `dart tool/web_fonts.dart fetch --from <fonts-folder>` (still in `app/`) takes the fonts from
   your folder into `app/build/web/fallback-fonts` and checks every one against
   `app/tool/web_fonts.sha256`. A missing or different font stops the build. Copy `app/build/web`
   to `webui/` beside the program.
4. From the repository root, `dart tool/build_cli.dart --out <folder>` builds `airclone-cli` (or
   `airclone-cli.exe` on Windows) from the packages already in the pub cache, without the network.

### Local (Docker) — analyze, test, codegen
```powershell
# Run docker via PowerShell (Git-Bash mangles `-w /work`). Pub cache is a named volume.
docker compose run --rm flutter flutter pub get
docker compose run --rm flutter flutter analyze
docker compose run --rm flutter flutter test
# or the wrapper:
./tool/flutter.ps1 analyze
```
First-time project scaffold (already done): `./tool/scaffold.ps1`.

**Do not run `dart format` from the container.** Its image is
`ghcr.io/cirruslabs/flutter:stable`, which **lags the version CI pins**, and an older formatter
reformats files the `--set-exit-if-changed` gate then rejects — which is exactly how the v0.6.3
release broke. Format with the native SDK on the dev machine, which is kept in step with the pin.
The warning lives with the service definition in
[`docker-compose.yml`](../../docker-compose.yml).

### CI / releases (GitHub Actions — free on the public repo)
- **`ci.yml`** — on push/PR (and a weekly canary `schedule`, so upstream drift surfaces while the repo
  is quiet): `dart format` check, `flutter analyze`, `flutter test --coverage` (ubuntu, coverage
  uploaded as an artifact). It fails on **any** info-level lint and on a single unformatted file, so
  run both before pushing. A separate `docs` job runs `python tool/check-docs.py` (a broken relative
  link fails the build; orphans and doc-shape findings stay advisory), `python -m compileall -q tool/`
  (an unparseable store script must not first be discovered half way through a release) and
  `python tool/check-workflows.py` — run all three locally rather than learning from a red check. A
  third job, `rclone-pin`, **warns and never fails** when the rclone version pin drifts between its
  definition sites or falls behind upstream. A fourth, `package-airclone-rc`, holds
  [`packages/airclone_rc`](../../packages/airclone_rc) to the same three gates from inside its own
  directory (`dart format`, `dart analyze --fatal-infos`, `dart test`), then downloads the pinned
  rclone, verifies its checksum and runs the package's spawned-engine integration test against it —
  and fails the build if the package ever imports the app.
- **`windows-runner.yml`** — on pushes to `main` and PRs that touch `app/lib/`,
  `app/integration_test/` or the package: builds the app on a windows-latest runner and runs
  `integration_test/typed_engine_smoke_test.dart`, which starts the **real** engine and asserts the
  typed rc calls, the app's state and the rendered listing. Every other test of the app answers
  `rpc` with a fake, which is what makes them fast and what they cannot tell you; the Linux and
  macOS runners launch the app to see whether a window appears, but this is the one that drives its
  widgets and its engine together. The pinned rclone goes on `PATH`, because that is the last place
  the app looks for an engine and the only one a fresh runner can have.
- **`release.yml`** — on a `v*` tag: builds **Windows** (windows-latest/MSVC), **macOS**
  (macos-latest/Xcode), **Linux**, **Android**, and publishes a **GitHub Release** with the binaries
  attached (marked pre-release when the tag contains `alpha`/`beta`/`rc`).
- The store lanes — Apple, Google Play, Microsoft — are **separate, mostly manually-dispatched**
  workflows, several of them irreversible. They are documented, with their backing `tool/` scripts,
  in [dev/README.md](../../dev/README.md). Do not run one from this page.

### Cutting a release
```bash
git tag vX.Y.Z
git push origin vX.Y.Z   # → release.yml builds + publishes downloadable binaries
```
Write `dev/releases/<tag>.md` **before** pushing the tag — CI publishes that file verbatim as the
release body and only warns when it is missing.

### Running the Windows app
Download the `airclone-windows-x64.zip` from the GitHub Release (built on a Windows runner), or —
for fast local iteration — install Flutter + Visual Studio (Desktop C++) natively and
`flutter run -d windows` from `app/`.

### Install / upgrade a local test copy
`tool/install-windows.ps1` installs to `%LOCALAPPDATA%\Programs\Airclone` (Start-Menu shortcut,
pre-seeded rclone engine). Re-running it with a newer tag performs a **proper in-place upgrade** —
it stops the running app, swaps the binaries, and relaunches, while **keeping your rclone config and
engine**:
```powershell
./tool/install-windows.ps1 -Tag v0.7.4   # install
./tool/install-windows.ps1 -Tag v0.7.5   # upgrade in place
```
`tool/run-windows.ps1` is the throwaway screenshot harness (download → launch → capture → clean up).

**In-app update checking ships, and it is channel-aware.** A store-managed install makes **no** GitHub
request at all — the check is short-circuited before the network call, because offering an
out-of-store download failed Microsoft Store certification once already. See
[10-external-integrations.md §5.1](10-external-integrations.md) and
[state/install_source.dart](../../app/lib/src/state/install_source.dart). Replacing the *rclone
binary* is a different mechanism — the stage-then-swap flow in
[14-performance-standards.md §5](14-performance-standards.md).

> **Engine note:** on first launch the app locates `rclone` (PATH / app-managed dir) and, if missing,
> offers to download + SHA256-verify the latest official build into the app-support dir. No separate
> install needed.

---

## 🔗 Related

- [08-core-architecture.md](08-core-architecture.md) — why the tree splits into a platform-agnostic
  core and per-platform engine transports.
- [05-app-structure.md](05-app-structure.md) — what the code under `lib/src/ui/` actually renders:
  shell, panes, navigation.
- [07-state-context.md](07-state-context.md) — which controller under `lib/src/state/` owns which
  piece of state, so you can find the file by behaviour.
- [10-external-integrations.md](10-external-integrations.md) — the bundled native code and OS seams
  that live in the generated `android/`, `windows/`, `macos/` runners.
- [17-docs-blueprint.md](17-docs-blueprint.md) — the placement test for a new document, and which
  tree (`wiki/`, `dev/`, `docs/`) it belongs in.
- [dev/README.md](../../dev/README.md) — the operational half of the tree: release checklist,
  signing, store submission, build scripts.
- [AGENT.md](../../AGENT.md) — mandatory reading order and the Task Lookup table.
- [00-system-index.md](00-system-index.md) — the master router.
