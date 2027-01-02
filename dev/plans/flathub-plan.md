# 📦 Parcel Plan: Flathub submission

## 📊 State Dashboard
| Metric | Value |
| :--- | :--- |
| **Status** | `OWN SOURCE RECIPE — not submitted while Flathub does not accept AI-assisted packaging` |
| **Version** | `v1.5.0 recipe` |
| **Active Persona** | `Architect` |
| **Last Updated** | 2026-12-30 |

---

## 1️⃣ Phase 1: Expansion & Scoping

* **Intent:** maintain Airclone's own source Flatpak recipe in this repo, and record what a Flathub
  submission would still need, without submitting while Flathub does not accept AI-assisted packaging.
* **In scope:** our own offline source recipe under `app/linux/flathub/`, its renewal script and cheap
  CI check, the app ID, and the work list for a future submission.
* **Out of scope:** submitting anything while Flathub does not accept AI-assisted packaging, and every
  Flathub-facing action (fork, PR, contacting reviewers). Nothing in this document authorises that.

> **Changed since (checked 2026-12-30).** Airclone's own source recipe lives in `app/linux/flathub/`:
> flatpak-flutter builds it from source and offline for x86_64 and aarch64, with all four pinned rclone
> versions as program and as in-process librclone. It is separate from the direct-download release
> manifest `app/linux/packaging/com.gigaionllc.airclone.yml`. **It is not submitted while Flathub does not
> accept AI-assisted packaging.** Flathub's policy forbids AI-made or AI-assisted content in the
> manifest, also when disclosed, and AI-made submission text or reviews; so the recipe stays in our repo
> and is not copied into a submission. A person would handle any future Flathub submission if that
> changes. AI work in this repo stays allowed and is disclosed.

> **Re-read the policy before resuming.** Flathub's AI rule changed several times — a blanket ban in
> May 2026, disclosure from 2026-09-04, and a ban on AI-assisted manifest content checked 2026-12-27.
> Everything below records the requirements as checked, not permission to submit while the current rule
> stands.

## 2️⃣ Phase 2: Requirements & Context

### The rule that decides whether this happens: the Generative AI policy

Source: [Requirements → Generative AI policy](https://docs.flathub.org/docs/for-app-authors/requirements#generative-ai-policy),
changed from a ban to disclosure by flathub-infra/documentation#641 on 2026-09-04.

* **Disclose** AI-generated material in the application *and* in its Flathub packaging, naming the
  affected parts and the approximate extent. Reviewers decide at their discretion, may reject without
  further review, and disclosure is no presumption of acceptance.
* **AI must not open or automate the submission pull request**, nor generate its commit messages,
  description, review comments or replies, and the submitter must not request AI-agent reviews. The
  PR template makes the submitter tick a box saying so.
* Undisclosed AI material, or AI-generated submission interactions, may mean rejection; repeated
  violations may mean a permanent ban from Flathub.

**What this means for Airclone.** The README's "Built by AI" section states Airclone is AI-authored
under Gigaion, LLC's direction, so the honest extent is essentially the whole codebase — plus any
manifest an AI helps write. Flathub's current rule rejects AI-assisted manifest content even when
disclosed, which is why our own source recipe is **not submitted while Flathub does not accept
AI-assisted packaging**.

**The boundary for AI agents working in this repo (Claude Code included).** Agents may maintain the
upstream recipe in `app/linux/flathub/`, its tooling and tests here. **No agent** submits it to Flathub,
forks or edits `flathub/flathub`, drafts submission text or reviewer replies, or contacts Flathub while
the policy bans AI-assisted packaging. If that changes, a human handles the whole submission and any
disclosures.

### The other gates that apply

| Requirement | Airclone on 2026-09-13 |
| :--- | :--- |
| **Development history** — sustained commits, tagged releases, real-world use; apps that have existed only briefly are generally rejected | First commit 2026-06-28; 565 commits and 43 tags (v0.3.3 → v0.13.3). Live on the Microsoft Store, App Store and Google Play. **Too young today.** |
| **File managers are accepted only from upstream** (sandbox trade-offs) | ✅ Gigaion, LLC is upstream |
| **Built entirely from source, offline** — no `--share=network` in `build-args`, no binaries in the PR | ✅ our own source recipe in `app/linux/flathub/` builds from source and offline for x86_64 and aarch64, with all four rclone versions as program and in-process. The direct-download release manifest still repackages the CI bundle and stays separate |
| **Latest runtime at submission**; nothing end-of-life | ✅ our source recipe uses Freedesktop 26.08 with llvm22 and golang; the release manifest uses GNOME 50 |
| **Stable releases only**; new submissions cannot use the beta repo | ✅ clean semver releases |
| **Every module's license installed** to `$FLATPAK_DEST/share/licenses/$FLATPAK_ID` | ⚠️ our recipe installs the app LICENSE and all four rclone licences; libass, libplacebo, mpv and tray modules still need licence installs before a future submission |
| **Metadata lives upstream** — desktop file, MetaInfo and icons in this repo, not copied into the PR | ✅ `app/linux/packaging/` |
| **Complete English localisation** | ✅ |
| **Minimal static permissions**; a portal is mandatory where one covers the use case | ⚠️ see [Permissions](#permissions-expect-review-questions) |
| **Builds on x86_64 and aarch64** unless `flathub.json` restricts it | Decision: both (Phase 3) |

### App ID: `com.gigaionllc.airclone`, and it stays that

* **Valid under the [ID rules](https://docs.flathub.org/docs/for-app-authors/requirements#application-id):**
  three components, a lowercase domain portion, and not ending in `.desktop`, `.app` or `.linux`. The
  domain is **gigaionllc.com**, which Gigaion, LLC controls. It is also the Android `applicationId` and the
  macOS and iOS bundle ID.
* **It cannot be renamed** after acceptance without a resubmission, so it is chosen once.
  `io.github.GigaionLLC.Airclone` would also be valid, but would make Linux the only platform with a
  different ID.
* **Verification** (the "verified" badge, done in the developer portal after publication): use the
  **DNS TXT** method at `_flathub.gigaionllc.com`. The website-token method fails today, because
  `https://gigaionllc.com/.well-known/org.flathub.VerifiedApps.txt` 307-redirects to
  `http://gigaion.com` and drops the path. Flathub also prefers the website to visibly link the app
  to the domain.
* **Already consistent end to end** (checked 2026-09-13), and `app/test/linux_app_id_test.dart` fails
  if any of these drift:
  * `APPLICATION_ID` in `app/linux/CMakeLists.txt:10`, which `app/linux/runner/my_application.cc`
    passes to `g_set_prgname` and to the GApplication `application-id` — so the X11 WM_CLASS and the
    Wayland app_id both match the desktop file;
  * the `.desktop` file name, `Icon=` and `StartupWMClass=`;
  * the MetaInfo `<id>` and `<launchable>`;
  * the manifest `app-id` and installed icon names;
  * `APP_ID` in `dev/linux/build-flatpak.sh`.
* `<developer id="com.gigaion">` in the MetaInfo is a separate, free-form developer ID and does not
  need to match.

### What exists today

* **`app/linux/flathub/`** — our own offline source recipe, built for x86_64 and aarch64 with
  flatpak-flutter and all four rclone versions (program and in-process librclone) from their pinned
  tags. `tool/flathub_recipe.py` renews it and runs the cheap check; the `flathub` CI job runs that
  check and Flathub's manifest linter. It is **not submitted while Flathub does not accept AI-assisted packaging**.
  See `app/linux/flathub/README.md`.
* **`app/linux/packaging/com.gigaionllc.airclone.yml`** — the manifest for the **direct-download**
  `.flatpak` that `release.yml` attaches to every GitHub release, kept separate from the source recipe.
  It stages the already-built Flutter bundle (`type: dir`), builds libass 0.17.3, libplacebo v7.349.0
  and mpv 0.39.0 for media_kit, and installs Jinja2 with pip **with network enabled** during the build.
* **`dev/linux/build-flatpak.sh`** — stages the bundle and builds the single-file release `.flatpak`.
* **`.desktop`, `metainfo.xml`**, and PNG icons from 64 to 512 px.
* **`app/lib/src/state/build_flavor.dart` and `install_source.dart`** — detect a Flatpak by
  `FLATPAK_ID`, hide mounting inside one, and suppress the app's own update check.

### Blocker history for a future Flathub submission

**Our own source recipe now exists in `app/linux/flathub/`** with offline sources and all four rclone
versions. The list below is the history of what a future Flathub submission would still need to
revisit; none of it authorises submission while Flathub does not accept AI-assisted packaging.

1. **A source build — done for our own recipe.** Flathub rejects both `type: dir` and network access
   during the build. Flutter apps on Flathub use [flatpak-flutter](https://github.com/TheAppgineer/flatpak-flutter),
   which turns a git Flutter SDK source (our pin is 3.47.0) plus `pubspec.lock` into offline sources.
   **Since v0.20.0 that lockfile contains `source: path` entries** for the in-repo packages
   (`airclone_rc`, `airclone_ipc`, camera stubs; see
   [airclone-rc-package-plan.md](airclone-rc-package-plan.md)). They need no download — the packages
   are inside the git source flatpak-flutter is already given — and the generated pubspec source
   list skips them (confirmed 2026-12-30). Every remote pub dependency is `source: hosted`, so there
   are no git dependencies to fetch. The closest reference is
   [nl.jknaapen.fladder](https://github.com/flathub/nl.jknaapen.fladder), a Flutter + media_kit app
   that also builds mpv, libass and libplacebo.
2. **Plugins that download during the build — handled in our recipe:**
   * `media_kit_libs_linux` 1.2.1 fetches mimalloc with CMake `file(DOWNLOAD)`. flatpak-flutter's
     foreign-deps registry supplies the offline archive.
   * `pdfium_dart` 0.2.5 (through `pdfrx` 2.4.7) has a Dart build hook that downloads a **prebuilt**
     pdfium from bblanchon/pdfium-binaries with no checksum. `app/linux/flathub/foreign.json`
     supplies both pinned archives with SHA-256 hashes, and the checker pins that version. A future
     submission would still need reviewers to accept a prebuilt pdfium or it must be built too.
   * `super_native_extensions` 0.9.1 builds a Rust crate through cargokit; the generated sources
     include its cargo sources, the rustup module and the cargokit offline patch.
3. **rclone from source — done in our recipe.** `app/linux/flathub/` builds all four versions pinned
   in `dev/rclone-versions.json` from their upstream tags with the Go SDK extension and vendored
   modules generated by flatpak-go-mod, each as the program and as the in-process `librclone.so`,
   and checks `engines.json` and the licences during the build. The release jobs still bundle the
   downloaded programs into the direct-download packages.
4. ~~**The rclone runtime download is live inside a Flatpak.**~~ **Fixed upstream, 2026-09-13.**
   `RcloneEngine.isStoreManaged()` now returns true for a *marked* Flathub build
   (`kFlathubChannel`, `app/lib/src/state/build_flavor.dart`) as well as the MSIX, so a Flathub
   build never downloads and executes rclone, and never offers "Update to vX". The "Download
   rclone engine" button in `engine_gate.dart` is also hidden for any store-managed build — it
   was previously shown on the Microsoft Store build too, where it could only throw. The
   **unmarked** GitHub-release bundle is deliberately unchanged: it is a direct download and may
   update its engine.
5. ~~**`FLATPAK_ID` cannot tell a Flathub install from the GitHub-release bundle.**~~ **Fixed
   upstream, 2026-09-13.** `linuxInstallSource` keys on `flathubChannelMarked`, which needs BOTH
   `FLATPAK_ID` and `AIRCLONE_INSTALL_CHANNEL=flathub` — the marker alone does not count, so a stray
   environment variable cannot switch off updates on an unsandboxed install. An unmarked Flatpak is
   a direct download: the GitHub update check runs, and no "Flathub" wording appears. Sandbox
   *limits* (mounting) still key on `FLATPAK_ID`, since they apply to both builds.
   **What the Flathub manifest must do:** set `--env=AIRCLONE_INSTALL_CHANNEL=flathub` in
   `finish-args`. The manifest in `app/linux/packaging/` must NOT — it builds the direct-download
   bundle, and `flatpak_policy_test.dart` fails if it ever gains the marker. The README also claimed
   the release `.flatpak` "updates like any other app"; it does not (the bundle is built with
   `--runtime-repo` only, so `flatpak update` refreshes the runtime and not Airclone), and now says
   so.
6. **Runtime — current in our recipe.** The source recipe uses Freedesktop 26.08 with the llvm22 and
   golang SDK extensions. libsecret is in the runtime; libmpv/libass/libplacebo are built as modules,
   and libplacebo v7.387.0 carries its own glad/jinja/markupsafe so there is no pip or network step.
   The direct-download release manifest stays on GNOME 50.
7. **The MetaInfo failed the [quality guidelines](https://docs.flathub.org/docs/for-app-authors/metainfo-guidelines/quality-guidelines)
   (updated 2026-12-30):** `app/linux/packaging/` now has screenshots, a short summary, release
   notes up to 1.5.0 and branding; re-check against current guidelines before any future submission.
8. **Screenshots and the PR video need a real Linux desktop** (still a human task for a future
   submission).
   * Screenshots must be taken on Linux: just the app window with its native decorations and shadow
     (not maximised), 1000×700 or smaller (2000×1400 HiDPI), default desktop settings, real content,
     one caption each, and image URLs pinned to a tag or commit.
   * The PR template also requires a video of the Flatpak running on Linux.
   * `.github/workflows/linux-screenshot.yml` captures an undecorated Xvfb root window, so it does not
     qualify.
   * The GTK header bar title is the lowercase binary name `airclone` (`my_application.cc`), which
     would show in every screenshot.

### Permissions (expect review questions)

| finish-arg | Position |
| :--- | :--- |
| `--filesystem=host` | Keep, with a written justification: a file manager whose folders are chosen at run time. Precedent: [io.github.pieterdd.RcloneShuttle](https://github.com/flathub/io.github.pieterdd.RcloneShuttle) ships with it. Rclone Manager and RcloneUI use `xdg-download` and `xdg-documents` instead, so a reviewer may push for narrower access. |
| `--talk-name=org.freedesktop.secrets` | Accepted elsewhere (Rclone Manager has it). Inside a sandbox libsecret can use the Secret portal instead, so we may be asked to drop it — test `flutter_secure_storage_linux` without it first. |
| `--share=network`, `--socket=pulseaudio`, `--socket=wayland`, `--socket=fallback-x11`, `--device=dri`, `--share=ipc` | Standard. |
| `--device=all` (not requested) | Correct as is: FUSE mounting is hidden inside a Flatpak (`app/lib/src/state/mount_policy.dart`). |

"Reveal in file manager" (`app/lib/src/state/os_integration.dart`) calls
`org.freedesktop.FileManager1` without a talk-name, so inside the sandbox it falls back to `xdg-open`.
The OpenURI portal's `OpenDirectory` is the sandbox-native route.

### Precedents on Flathub (checked 2026-09-13)

* **rclone front ends already listed:** Rclone Shuttle, Rclone Manager
  (`io.github.zarestia_dev.rclone-manager`) and RcloneUI (`com.rcloneui.RcloneUI`). A competitor is not
  a "duplicate submission" — that rule covers the *same* app — but the listing should make clear how
  Airclone differs.
* **Flutter apps built with flatpak-flutter:** Fladder, Saber, Gopeed, Brisk, Passy and twenty-odd
  more.

## 3️⃣ Phase 3: User Clarification

* `[x]` Submit now? -> **Answer:** No. Not submitted while Flathub does not accept AI-assisted
  packaging. We maintain our own source recipe in `app/linux/flathub/` and do not contact Flathub.
* `[x]` Which architectures? -> **Answer:** x86_64 **and** aarch64 — Flathub's default, so no
  `flathub.json` restriction. GitHub's `ubuntu-24.04-arm` runners can build and test aarch64 natively.
* `[x]` Linux environment? -> **Answer:** none locally; CI only.
* `[x]` App ID? -> **Answer:** keep `com.gigaionllc.airclone`.
* `[ ]` How do we get compliant screenshots and the PR video with no Linux desktop — a Linux VM on the
  Windows dev machine (simplest), or a headless GNOME Shell session in CI (unproven)?
* `[ ]` `--filesystem=host`, or narrower access?
* `[ ]` GNOME runtime, or freedesktop plus libsecret from shared-modules?

## 4️⃣ Phase 4: Detailed Execution Plan (sketch, not committed)

### A. Upstream, in this repo — our own recipe, not a Flathub submission

1. ~~Add an explicit install-channel marker for Flathub builds~~ **Done 2026-09-13 — see blockers 4 and 5.** Key both "updates through Flathub"
   and the rclone runtime download (blockers 4 and 5) on it. Mount gating stays on `FLATPAK_ID`.
2. Fix the MetaInfo (blocker 7) and the lowercase window title. Add `<screenshots>` once real images
   exist, with URLs pinned to a release tag.
3. ~~Add a flatpak-flutter input manifest~~ **Done 2026-12-30 in `app/linux/flathub/`**, separate from
   the release Flatpak. It builds from source and offline for x86_64 and aarch64, with all four pinned
   rclone versions as program and in-process library; `foreign.json` supplies the pdfium archives and
   the console program's extra pubspec; `tool/flathub_recipe.py renew` renews the pins and sources.
4. Add a cheap CI check (the `flathub` job in `.github/workflows/ci.yml`):
   it checks the recipe against `dev/rclone-versions.json` and the pubspec locks, runs
   `tool/test_flathub_recipe.py`, and lints the manifest with
   `flatpak-builder-lint manifest com.gigaionllc.airclone.yaml`. A full build is a manual step in
   [dev/store-release-playbook.md](../store-release-playbook.md).
5. Tag a release for the recipe source pin to point at; then run `tool/flathub_recipe.py renew`.

### B. A future submission — not performed while Flathub does not accept AI-assisted packaging

If Flathub's policy changes, a human does all of it, with no AI involvement:

1. Re-read the [requirements](https://docs.flathub.org/docs/for-app-authors/requirements) and the AI
   policy, and confirm the runtime is still the latest. Do not proceed while Flathub does not accept
   AI-assisted packaging, and do not copy our AI-assisted recipe into a submission under the current rule.
2. Record the screenshots and the video on a Linux desktop.
3. Enable GitHub 2FA. Fork [flathub/flathub](https://github.com/flathub/flathub/fork) with **"Copy the
   master branch only" unchecked**, clone with `--branch=new-pr`, and branch from `new-pr`.
4. Add the manifest at the top level, named `com.gigaionllc.airclone.yml`, plus the generated source
   files and patches — no MetaInfo copies, no source code, no binaries. Commit with your own message.
5. Open the PR against **`new-pr`** (never `master`), titled `Add com.gigaionllc.airclone`. Keep the
   template and complete every item yourself, including the AI disclosure: the parts and the extent.
6. When a reviewer is ready, comment `bot, build` to start a test build. Answer reviewers yourself and
   push fixes to the same PR; do not close it.
7. After merge, accept the invite to `flathub/com.gigaionllc.airclone` within a week, then verify the
   app with DNS TXT in the developer portal. From then on, updates are PRs to that repo, not new
   submissions.

## 5️⃣ Phase 5: Product Owner Review
* **Status:** `PENDING`

## 6️⃣ Phase 6: Senior Dev Hygiene Review
* **Status:** `PENDING`

## 7️⃣ Phase 7: Implementation Checklist (Execution)
- `[x]` Keep the Linux app ID consistent: stale IDs fixed in `build_flavor.dart`,
  `flatpak_policy_test.dart`, `install_source_test.dart` and `build-flatpak.sh`, and
  `app/test/linux_app_id_test.dart` added (2026-09-13).
- `[x]` Own offline source recipe in `app/linux/flathub/` with all four rclone versions, renewal
  script and cheap CI check (2026-12-30). Not submitted while Flathub does not accept AI-assisted
  packaging; no Flathub-facing action is authorised from this document.

## 8️⃣ Phase 8: Verification Dashboard
* **Verification Status:** Cheap check and manifest linter pass in CI; a full build is a manual
  release step (`dev/store-release-playbook.md`). Not submitted to Flathub.

## 📚 Sources
* [Flathub — Submission](https://docs.flathub.org/docs/for-app-authors/submission)
* [Flathub — Requirements](https://docs.flathub.org/docs/for-app-authors/requirements)
* [Flathub — MetaInfo guidelines](https://docs.flathub.org/docs/for-app-authors/metainfo-guidelines)
  and [quality guidelines](https://docs.flathub.org/docs/for-app-authors/metainfo-guidelines/quality-guidelines)
* [Flathub — Linter](https://docs.flathub.org/docs/for-app-authors/linter)
* [Flathub — Verification](https://docs.flathub.org/docs/for-app-authors/verification)
* [flathub/flathub PR template](https://github.com/flathub/flathub/blob/master/.github/pull_request_template.md)
* [flatpak-flutter](https://github.com/TheAppgineer/flatpak-flutter)
* [org.gnome.DejaDup manifest](https://github.com/flathub/org.gnome.DejaDup) (rclone from source)
* [nl.jknaapen.fladder manifest](https://github.com/flathub/nl.jknaapen.fladder) (Flutter + mpv)
