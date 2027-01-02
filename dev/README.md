# ⚙️ dev — Operational Hub

`dev/` is Airclone's **process and operations** library — how work is planned, logged, built, signed,
released, and submitted to stores — as opposed to [`wiki/`](../wiki/core/00-system-index.md), which
documents **how the code works**.

**When to read this:** you are about to cut a release, submit to a store, build the rclone/librclone
engines by hand, pick up a parked item from the backlog, write or archive a plan, or find out what
actually changed in a shipped version — and you need the exact file rather than a directory to browse.

---

## 🧭 Task router

| I want to… | Go to | Notes |
| :--- | :--- | :--- |
| **Cut a release** | [Release checklist](#-release-checklist) below, then [`.github/workflows/release.yml`](../.github/workflows/release.yml). Shipping to every store: [`store-release-playbook.md`](store-release-playbook.md) (automatic via [`ship.yml`](../.github/workflows/ship.yml), or step by step) | Trigger is a `v*` tag push; a final `vX.Y.Z` tag then ships to every store. Notes must exist *before* the tag. |
| **Write the release notes** | [`releases/`](releases/) — add `releases/vX.Y.Z.md` | CI reads this exact path as `--notes-file` for the **GitHub Release**. The store "what's new" is a different, generic file — see [Release-notes coupling](#-ci-workflows). |
| **Know what changed in a release** | [`releases/vX.Y.Z.md`](releases/) | One curated, user-facing file per shipped tag, `v0.1.0-beta.1` → the latest tag. |
| **Submit to the Microsoft Store** | [`windows-signing-and-store.md`](windows-signing-and-store.md) §2 | Read the dated **PATH DECISION** block first — the product is an **MSIX** again as of 2026-08-08. |
| **Set up / rotate Windows code signing** | [`windows-signing-and-store.md`](windows-signing-and-store.md) §1 | Azure Artifact Signing as-built record + an idempotent `az`/`gh` runbook. |
| **Triage a Windows certification failure** | [`windows-signing-and-store.md`](windows-signing-and-store.md) (2026-07-29 report + uninstall traps) | Expand every collapsed row and download the supporting-files ZIP before starting work. |
| **Submit to Google Play** | [`google-play-store.md`](google-play-store.md) | Per-release runbook. Open testing is [`publish-play.yml`](../.github/workflows/publish-play.yml) and production is [`promote-play.yml`](../.github/workflows/promote-play.yml) — both buttons, neither a tag side-effect (open testing was automatic on every tag until v0.8.3). One-time service-account setup is [`play-ci-setup.md`](play-ci-setup.md) — not the 2026-07 research in `plans/store-automation-plan.md`, which predates the live lane. |
| **Ship macOS (direct download)** | [`apple-appstore-and-macos.md`](apple-appstore-and-macos.md) §1 | Fully automated by the tag — no manual runbook; only confirm the notarized zip/DMG landed. |
| **Submit to the Mac App Store or the iOS App Store** | [`apple-appstore-and-macos.md`](apple-appstore-and-macos.md) §2 | Per-release runbook, every machine step a `gh workflow run` — *Add for Review* included, via [`asc-submit-review.yml`](../.github/workflows/asc-submit-review.yml). By hand, the one human act left is pressing **release** after approval (`releaseType` is MANUAL); [`ship.yml`](../.github/workflows/ship.yml) submits with `AFTER_APPROVAL`, so its versions publish themselves. Real IDs and the App Review contact are in the encrypted vault, not here. |
| **Find out where the Apple track stands right now** | [`apple-handoff.md`](apple-handoff.md) | Per-version state (submitted, in review, for sale), the signing-identity ledger [`apple-revoke-cert.yml`](../.github/workflows/apple-revoke-cert.yml) reads before revoking anything, and the traps already paid for. |
| **Turn on in-app updating** | [`update/signing-key-setup.md`](update/signing-key-setup.md) | Not done yet, and deliberately a person's job: the release signing key is created on a machine you control and never touches this repo. Until it exists, releases publish an UNSIGNED `SHA256SUMS` and the app offers its release page instead of installing anything. The design behind it is [`plans/self-update-plan.md`](plans/self-update-plan.md). |
| **Check listing copy, pricing policy, pre-submission audit** | [`../docs/store/README.md`](../docs/store/README.md) | Owns the store-fee policy and the H-17 truth-audit checklist for every platform. |
| **Build the Android rclone engine locally** | [`android/build-rclone.ps1`](android/build-rclone.ps1) | Cross-compiles per ABI into `app/android/app/src/main/jniLibs/<abi>/librclone.so`. CI equivalent: the `android` job. |
| **Run Android emulator jobs** (setup, soak, functional check, TV D-pad probe) | [`android-emulator.md`](android-emulator.md) | `host` under Xvfb is the default; never `swiftshader` for stability; one emulator at a time; wrapper powers the VM off; pass host/user through variables, never real values. |
| **Build librclone (in-process engine) locally** | [`desktop/build-librclone.ps1`](desktop/build-librclone.ps1) · [`desktop/build-librclone.sh`](desktop/build-librclone.sh) | Verify with [`.github/workflows/librclone.yml`](../.github/workflows/librclone.yml) before depending on it in a release. |
| **Regenerate Play screenshots** | [`store/gen_store_shots.py`](store/gen_store_shots.py) + [`plans/play-screenshots-plan.md`](plans/play-screenshots-plan.md) | Composes raw `adb screencap` PNGs onto Play-legal canvases; `--check` verifies without rewriting. Uploading them is [`play-images.yml`](../.github/workflows/play-images.yml) — no Console file dialog. |
| **Check the backlog / pick up parked work** | [`backlog/backlog-index.md`](backlog/backlog-index.md) → [`backlog/feature-backlog.md`](backlog/feature-backlog.md) | Index is the queue; feature-backlog is the prioritised MoSCoW roadmap with `[D]`/`[M]` platform tags. |
| **Find reliability / hardening work** | [`backlog/hardening-audit-2026-07-15.md`](backlog/hardening-audit-2026-07-15.md) | 18 evidence-linked candidates. Reproduce before implementing — its line numbers have moved. |
| **Start multi-step work** | [`plans/template-plan.md`](plans/template-plan.md), write into [`plans/`](plans/) | Required by rule 6 of [`AGENT.md`](../AGENT.md). |
| **Track Google retiring rclone's shared Drive/Photos sign-in** | [`google-shared-client-id.md`](google-shared-client-id.md) | Upstream forum thread to watch, status timeline, and what to change in Airclone when the 90-day notice lands. |
| **Reply to a bug report** | [`bug-reports.md`](bug-reports.md) | Plain and short: it's fixed, what went wrong in their terms, what to download. The mechanism belongs in the commit, not the reply. Close the issue with the reply. |
| **Run the project day to day** (cold start, daily check, change → PR → merge, Dependabot, outside PRs) | [`coordinator-playbook.md`](coordinator-playbook.md) | Who may do what, NEVER list, numbered steps, traps, report template. Carve-outs (signing, secrets, security review, money) stay with Claude or Jake. |
| **Take the weekly rclone update** | [`rclone-bump-playbook.md`](rclone-bump-playbook.md) | The `rclone-bump.yml` PR only moves the five pins. The checks, the reasoning comment and an advisor's security review are the work. |
| **Cut a test release with a beta of rclone** | [`beta-engine.md`](beta-engine.md) | When to, the steps, how to go back. Never in a final tag or a store. |
| **Make a code change** (find the code, tests, local checks, self-review, PR body) | [`code-change-guide.md`](code-change-guide.md) | Run [`tool/carveout_paths.py`](../tool/carveout_paths.py) before every merge: exit 3 means the change needs a security review (or Jake, for prices) |
| Undo and folder sizes | [Implementation plan](plans/undo-and-folder-sizes.md) | Browser operations, folder size display, and verification |
| **See or drive the real desktop app without a desktop** (pictures, clicks, replayable scripts) | [`headless-lab.md`](headless-lab.md) | Docker only. Builds any checkout for Linux and runs it on a virtual display with sample remotes. Not for the Windows title bar, Mica or macOS. |
| **Fix a red or warning CI run** | [`ci-triage-playbook.md`](ci-triage-playbook.md) | What each required check runs, what its failures mean, the expected reds, and the one-rerun rule |
| **Watch a ship run to the end** | [`tool/ship_watch.py`](../tool/ship_watch.py) | Read-only, polls every 90 s, logs job changes in Pacific time to `--out`. Then the post-release watch, phase 17 of the store playbook. |
| **Close out a task** | [`logs/agent-changelog.md`](logs/agent-changelog.md) + [`archive-plans/README.md`](archive-plans/README.md) | The Wrap-Up Protocol in [`AGENT.md`](../AGENT.md): log the entry, sync `wiki/`, move the finished plan. |

---

## 📂 Directory map

| Path | What lives there |
| :--- | :--- |
| [`microsoft-account-setup.md`](microsoft-account-setup.md) | **Start here for anything Microsoft-identity.** The map: MSA vs work account vs guest, which tenant holds what, Partner Center association and role grants, and the order it must all be created in. Rebuild-from-nothing runbook. |
| [`msstore-ci-setup.md`](msstore-ci-setup.md) | The Store **submission** credential and the manual `submit-msstore.yml` workflow, including why it uses the REST API rather than `msstore publish` (paid products). |
| [`windows-signing-and-store.md`](windows-signing-and-store.md) | Windows code signing (as-built + reproduce) **and** the Microsoft Store per-release runbook, MSIX identity plumbing, and certification post-mortems. The largest process doc in `dev/`. |
| [`google-play-store.md`](google-play-store.md) | Per-release Google Play runbook + a reusable facts table (package name, listing path, CI action, versionCode rule) + gotchas. |
| [`play-ci-setup.md`](play-ci-setup.md) | The Play **credential**, as built: service account in Google Cloud, the grants it needs in Play Console, and `PLAY_SERVICE_ACCOUNT_JSON`. Rebuild-from-nothing runbook — read it to rotate the key, not to cut a release. |
| [`headless-lab.md`](headless-lab.md) | How to use [`tool/headless/`](../tool/headless/run.sh): build a checkout in a container, run it on a virtual display, replay a script, check the files on disk. With measured times and what it cannot show. |
| [`media-support-matrix.md`](media-support-matrix.md) | What the built-in player's libmpv opens on each platform — containers, codecs, subtitles. The source of truth for the extension tables in `media_formats.dart`. **Provisional** until each column is replaced by the in-app capability dump (Settings → Diagnostics → *Media capabilities*). |
| [`android-tv.md`](android-tv.md) | How the one Android bundle also ships to TV: the four manifest lines (`leanback required="false"` is load-bearing), the two banner sizes, the runtime shell switch, and the Play form-factor opt-in that has no API. |
| [`android-emulator.md`](android-emulator.md) | How to use [`dev/android/`](android/) on the KVM VM: setup, soak, functional check, TV D-pad probe and wrapper jobs; `host` under Xvfb (never `swiftshader` for stability), one emulator at a time, VM off after use, and variables instead of real host/user values. |
| [`apple-appstore-and-macos.md`](apple-appstore-and-macos.md) | Two lanes under one roof: macOS direct download (Developer ID, automated by the tag) **and** the Apple App Store — Mac App Store + iOS, **live** since 0.6.8 and driven entirely from CI. Per-version state lives in [`apple-handoff.md`](apple-handoff.md). |
| [`apple-handoff.md`](apple-handoff.md) | Where the Apple track stands right now, plus the signing-identity ledger (which certificate signed which build — [`apple-revoke-cert.yml`](../.github/workflows/apple-revoke-cert.yml) names this file) and the rotation recipe for it. Value-free by design. |
| [`secrets/`](secrets/README.md) | **One developer's real account values** (store publisher identity, signing profiles, release hosting) kept OUT of this public repo. `dev-profile.env` is gitignored; only the schema template and its readme are committed. Clone this repo and it will not exist — copy the template and fill in your own. |
| [`vault/`](vault/README.md) | Encrypted working notes — the **Apple account as-built record** (real IDs, key paths, App Review contact), pricing and unreleased planning. `python tool/vault.py unlock` writes `notes/`, which is gitignored; `vault.enc` is committed on purpose so the notes are versioned and backed up rather than living on one machine. This is the only committed route back to the Apple account setup. |
| [`bug-reports.md`](bug-reports.md) | How to write the reply on a GitHub issue: what the four parts of it are, what to leave out, and the worked example from issue #3. Short doc, read it before answering a reporter. |
| [`backlog/`](backlog/backlog-index.md) | The queue: index, the prioritised feature roadmap, the 2026-07-15 hardening audit, a settings/advanced-config UX review, and one explicitly historical beta-quality review. |
| [`plans/`](plans/) | Implementation plans, live and shipped alike. Two house styles coexist: YAML frontmatter (`status:`) and a prose `**Status:**` line — that line is what says whether a plan is live, so check both. |
| [`archive-plans/`](archive-plans/README.md) | Where finished plans are moved during wrap-up. Read its README before moving one: source files and CI messages cite plans by path *and* by section number, so a bare `git mv` (or a renumber) dangles a pointer. |
| [`logs/`](logs/agent-changelog.md) | `agent-changelog.md` (per-task audit entries, newest first — current, and rule 5 of [`AGENT.md`](../AGENT.md) makes it mandatory reading) plus `version-history.md`, a **closed** log of the pre-beta alpha run — see [Read these with care](#-read-these-with-care). |
| [`releases/`](releases/) | One curated, user-facing release-note file per shipped tag. **Not decorative** — CI consumes them (see below). House style: user-benefit prose plus a `## Notes` section stating signing status and known limitations. |
| [`store/`](store/gen_store_shots.py) | `gen_store_shots.py` — the Play screenshot compositor, kept in-repo so the next re-shoot is not archaeology. |
| [`android/`](android/build-rclone.ps1) | `build-rclone.ps1` — local cross-compile of the Android rclone engine; the emulator setup, soak, check, TV probe and VM wrapper scripts are documented in [`android-emulator.md`](android-emulator.md). |
| [`desktop/`](desktop/build-librclone.ps1) | `build-librclone.ps1` / `build-librclone.sh` — local builds of `librclone.dll` / `.dylib` / `.so` for the FFI engine. |
| [`ios/`](ios/build-librclone-ios.sh) | `build-librclone-ios.sh` + `librclone_ios.go` — the iOS engines: one dynamic framework (and `.xcframework`) per rclone version, linked from a c-archive (iOS has no `c-shared`). `embed-engines.sh` is the Xcode phase that puts them in the app, `check-engines.sh` checks a built one, `clangwrap.sh` is the compiler. |
| [`apple-engines/`](apple-engines/README.md) | The measured proof for the Apple engines: start times, RSS (iPhone/iPad on the simulator), app and framework sizes, and what was not measured. Every platform now carries the two newest rclone versions (1.76.1 and 1.75.2); the 2026-12-30 run had four engines on both Apple platforms. |
| [`fdroid/`](fdroid/com.gigaionllc.airclone.yml) | The draft F-Droid recipe for 1.5.0: builds PDFium, libmpv and the two newest pinned rclone versions from source into every ABI, with the same Settings engine switch as the direct APK and no runtime download. `tool/fdroid_recipe.py check` fails when it drifts from `dev/rclone-versions.json` or `app/pubspec.yaml`; a working copy lives in the shared scratch folder. |
| [`brand/`](brand/make-tv-banner.py) | `make-tv-banner.py` — generates the two Android TV banners from the master icon: the 320×180 launcher tile shipped in the APK and the 1280×720 `tvBanner` uploaded to Play. Both must carry the app name; neither surface draws a label. |

---

## 🤖 CI workflows

Every workflow in [`.github/workflows/`](../.github/workflows/) is listed below — if you add one, add a
row. They fall into four kinds: **build** (make artifacts), **publish on demand** (reach a store; all
`workflow_dispatch`, never a tag side-effect), **verify/utility** (prove something, or perform one
rare irreversible act), and **monitoring** (a scheduled read of what a store, or upstream, is doing to us). Most of
the store lanes are thin wrappers around a script in
[`tool/`](../tool/), named here so you can read what a run will actually do before you start it. All
secrets/variables are named, **never valued** — this repo is public.

**Third-party actions are pinned to a commit**, with the version in a trailing comment
(`subosito/flutter-action@1a449444…  # v2.23.0`). A tag is a movable pointer its owner can
repoint at any time, and several of these run in the same job as the signing keys. First-party
`actions/*` stay on major tags — GitHub owns those namespaces, and a floating major is what
keeps them off a deprecated Node runtime. [`.github/dependabot.yml`](../.github/dependabot.yml)
opens one grouped pull request a month to move the pins forward; `dtolnay/rust-toolchain` is bumped
by hand, because it publishes no releases and its only tag is older than the branch head.

### Build

| Workflow | Trigger | What it does |
| :--- | :--- | :--- |
| [`ci.yml`](../.github/workflows/ci.yml) | push to `main`, every PR, manual, weekly cron (Mondays 06:00 UTC) | `unit-tests`: `flutter test`, with the test files dealt out over eight machines. `analyze`, beside it: `dart format --set-exit-if-changed` → `flutter analyze` → the tests behind the Mac App Store flags → the Web UI compiles. `analyze-test`: green only when both are; it is the name that the rules of `main` ask for. `docs` (no Flutter, seconds): [`tool/check-docs.py`](../tool/check-docs.py) — **hard fail** on a broken relative link (including links into `app/` source) or a control byte in a doc, orphans and doc shape advisory without `--strict` — then [`tool/check_names.py`](../tool/check_names.py) — **hard fail** on what looks like the name of a real person, computer or remote (rule 21) — then `python -m compileall tool/`, then [`tool/check-workflows.py`](../tool/check-workflows.py) — **hard fail** on an empty GitHub expression (which invalidates a whole workflow file, comments included) or a free-form dispatch input interpolated straight into a `run:` block. `package-airclone-rc`: analyze and test the in-repo [`packages/airclone_rc`](../packages/airclone_rc/) package against the same pinned Flutter SDK, so the app and the package are judged by one toolchain — on **ubuntu, windows and macos**, because the package is where the OS shows through (the reaper kills by PID, the object server binds loopback, the spawned engine is a child with pipes), and on each one it downloads the pinned rclone, verifies its checksum and runs the live spawned-engine test against it. The Linux leg also runs the app's `engine_program_test.dart` with that rclone, because its tests with a running archive job skip themselves without one. Format, analyze and the never-imports-the-app guard run on the Linux leg only, being platform-independent. `rclone-pin`: **warn-only** drift check comparing `RCLONE_VERSION` in `release.yml` against the pins in `dev/android/build-rclone.ps1`, both `dev/desktop/build-librclone.*` and `dev/ios/build-librclone-ios.sh`, and against the latest upstream rclone. |
| [`contribution-note.yml`](../.github/workflows/contribution-note.yml) | a new pull request (`pull_request_target`) | One comment for people from outside: who owns a contribution. Asks for nothing, blocks nothing. Has a write token, so it never checks out or runs pull request code. Try a change with a pull request from the branch `trial/contribution-note`. |
| [`release.yml`](../.github/workflows/release.yml) | push of a `v*` tag; manual runs build artifacts only (no Release) | `release` (creates the GitHub Release first, always as a **pre-release**) → `librclone` matrix (Windows, macOS, Linux x64, Linux arm64) → `windows`, `linux` (a matrix: x64 on `ubuntu-24.04`, arm64 on `ubuntu-24.04-arm`, both native), `macos`, `android`, `ios-ipa` (the UNSIGNED `airclone-ios-unsigned.ipa` for sideloading, issue #34: no Apple secret, asserts no signing authority and no profile, and that `_RcloneRPC` is linked) in parallel → `checksums`. **Least privilege:** the workflow token is read-only; only `release` and `checksums` get `contents: write`. The platform jobs (which run pub, cargo, go, gradle and downloaded tools) never upload: each stages its release files as a `release-<platform>` workflow artifact, and `checksums` attaches them to the Release, then hashes and signs what is actually published. No checkout persists credentials. The AppImage tools `dev/linux/build-appimage.sh` downloads are pinned by SHA-256 as well as by tag. `RCLONE_VERSION` is pinned once at workflow level for every engine build. It publishes to **no store**: since v0.8.3 the `android` job builds and attaches the AAB, and sending it to Play open testing is the separate [`publish-play.yml`](../.github/workflows/publish-play.yml). |
| [`promote-release.yml`](../.github/workflows/promote-release.yml) | manual: `tag`, `mode` (`check` \| `promote`), `allow_missing` | Makes a pre-release the normal, Latest release. Refuses unless every platform file is attached and non-empty, and has its rclone engine in it (the list lives in the workflow; update it when a platform artifact is added or dropped), and never promotes an `alpha`/`beta`/`rc` tag. From v0.24.0 it also requires the multi-arch Docker image `:X.Y.Z` (name `docker` in `allow_missing` for an older release), and `promote` moves the image's `:latest` with the release. Store rollout is not checked; that is each store lane. |
| [`docker-image.yml`](../.github/workflows/docker-image.yml) | pull requests touching `docker/`; manual | Builds the image from [`docker/`](../docker/Dockerfile) around the latest published release's Linux tarball (x64 and arm64) and runs [`docker/smoke-test.sh`](../docker/smoke-test.sh): HTTPS login page, `AIRCLONE_WEBUI_PASSWORD` signs in, a wrong one is refused, state lands in `/config`. Pushes nothing. The real images are built by `release.yml`'s `docker` job from the tag's own bundle, smoke-tested the same way, pushed as `:X.Y.Z-<arch>`, joined by `docker-manifest` into `:X.Y.Z` + `:X.Y`; `promote-release.yml` moves `:latest`. **First publish:** GHCR creates the package private; make it public once (org Packages, `airclone`, Package settings). |
| [`librclone.yml`](../.github/workflows/librclone.yml) | manual, or a push touching the build scripts / FFI sources | Per-OS matrix (windows/macos/ubuntu): build librclone → check the artifact is well-formed → run the **live FFI integration test** against the freshly built lib → upload it. The standalone hard gate for the in-process engine. |
| [`publish-airclone-rc.yml`](../.github/workflows/publish-airclone-rc.yml) | push of an `airclone_rc-v*` tag; manual runs validate only | Publishes [`packages/airclone_rc`](../packages/airclone_rc) to pub.dev over OIDC — no API key here or in secrets. The OIDC `id-token: write` permission belongs to the final `publish` job only, which runs nothing but `dart pub publish`; the `verify` job that runs third-party code (pub get, tests, dartdoc) is read-only. Re-runs format, analyze, tests and a **zero-warning** `dart doc` build, checks the tag against the pubspec version, and refuses while `publish_to: none` is still in the pubspec (the guard against an accidental publish). A manual dispatch stops after the dry run, so it is safe to exercise. **Publishing is permanent** — a version can be retracted, never replaced. Two one-time setup steps belong to a person: see [the plan's Milestone C](plans/airclone-rc-package-plan.md). |
| [`librclone-ios.yml`](../.github/workflows/librclone-ios.yml) | manual only | The iOS engine **alone** — builds the framework `.xcframework`s from [`dev/ios/`](ios/build-librclone-ios.sh) and checks its four exported symbols. Touches nothing Flutter. `ios-verify.yml` covers the same ground and then links and runs the app, so reach for this one only when the Go build itself is what broke. |

### Publish on demand

Nothing here happens because you tagged. Each is a button, and each says what it cannot do.

| Workflow | Backing script | What it does, and its limits |
| :--- | :--- | :--- |
| [`publish-play.yml`](../.github/workflows/publish-play.yml) | — (`r0adkll/upload-google-play`) | Downloads the exact `airclone-playstore.aab` already attached to a release tag — it never rebuilds — and uploads it to Play **open testing**, then asks Play whether that version code really landed (`tool/play_tracks.py --expect`). `mode: dry-run` \| `upload`. Was automatic on every tag until v0.8.3; see [What a tag does](#-what-a-tag-does-by-itself-and-what-needs-a-button). |
| [`submit-msstore.yml`](../.github/workflows/submit-msstore.yml) | [`tool/store_submit.py`](../tool/store_submit.py) | Downloads the exact `airclone.msix` already attached to a release tag — it never rebuilds — and puts it in front of Microsoft. `mode: dry-run` \| **`stage`** \| `submit`; see the mode table below. |
| [`promote-play.yml`](../.github/workflows/promote-play.yml) | [`tool/play_promote.py`](../tool/play_promote.py) | Promotes the version code **already in open testing** to production at a chosen rollout percent. A metadata edit on that version code, not a re-upload (Play rejects a version code twice). `dry_run` defaults to **true**. |
| [`play-images.yml`](../.github/workflows/play-images.yml) | [`tool/play_images.py`](../tool/play_images.py) | Uploads listing **images** from `docs/store/play/` — phone, tablet, TV screenshots, TV banner, feature graphic, icon. Cannot change text or attach a build. `apply` sends the images to Google's review. `replace: true` first, or Play appends and you get duplicates. |
| [`play-listing.yml`](../.github/workflows/play-listing.yml) | [`tool/play_listing.py`](../tool/play_listing.py) | Sends the Play **store page** from `docs/store/play/listing-en-US.md`: name, short and full description, contact website, and the phone, 7 inch, 10 inch and TV screenshots, in one edit. `mode: report` \| `validate` \| `apply`. Refuses while another Play workflow runs or something is in review. |
| [`asc-listing.yml`](../.github/workflows/asc-listing.yml) | [`tool/asc_listing.py`](../tool/asc_listing.py) (text) · [`tool/asc_screenshots.py`](../tool/asc_screenshots.py) (screenshots) | Pushes Apple listing copy and the support, website and privacy addresses from `docs/store/apple/listing-en-US.md` (macOS) / `listing-ios-en-US.md` (iOS), or uploads screenshots. Metadata only — cannot attach a build and cannot submit. `replace=true` on screenshots: Apple adds a second asset rather than overwriting by filename. |
| [`asc-version.yml`](../.github/workflows/asc-version.yml) | [`tool/asc_build.py`](../tool/asc_build.py) | Everything between "a build finished uploading" and "submit": `create` the version record, `builds`/`report` (did the upload register? is it `VALID`?), `apply` (attach the build, App Review notes, copyright, MANUAL release type), `audit` (**is it submittable?**). Defaults to a dry run; nothing writes without `apply`. |
| [`asc-submit-review.yml`](../.github/workflows/asc-submit-review.yml) | `asc_build.py` + `asc_listing.py` + `asc_screenshots.py` | The point of no return — re-pushes the listing texts, the addresses and the screenshots that differ (both can be switched off), audits, then **Add for Review**. `confirm_version` must be typed exactly, and it pins both the listing refresh and the submit to that same version. It does **not** release: by default `releaseType` stays MANUAL, so an approved version waits for a human (`ship.yml` passes `release_type=AFTER_APPROVAL`). Export compliance is not asked — it is declared by `ITSAppUsesNonExemptEncryption` in both `Info.plist` files. |
| [`asc-release.yml`](../.github/workflows/asc-release.yml) | [`tool/asc_build.py`](../tool/asc_build.py) `--release` | **Publishes an APPROVED version.** The last step of the Apple lane and the only one that makes the app public. Refuses every state except `PENDING_DEVELOPER_RELEASE`, so it cannot submit, attach, edit metadata or rescue a rejection. `mode: dry-run` \| `release`, and `release` needs the version string typed exactly. No undo — pulling a release back means removing the version from sale. |
| [`ios-release.yml`](../.github/workflows/ios-release.yml) | [`tool/asc_ios_signing.py`](../tool/asc_ios_signing.py) (`ephemeral` path only) | Builds the iOS App Store archive and uploads it as a TestFlight build; submits nothing. `mode: dry-run` (no secrets) \| `validate` \| `upload`. **`signing` defaults to `secrets`** — the stored distribution identity — and that is the path. `ephemeral` mints a certificate per run against Apple's per-team cap; `automatic` does not work at all. |
| [`testflight-public.yml`](../.github/workflows/testflight-public.yml) | [`tool/asc_testflight.py`](../tool/asc_testflight.py) | The **public TestFlight beta** (iOS only; macOS is a free GitHub download). Creates/maintains the external group "Public beta", its public link and tester cap (`tester_limit`, default 1000, rerun to raise), the beta info, and adds the newest iOS build + submits it to Beta App Review. `mode: dry-run` \| `apply`. Rerun after each iOS upload so testers get the new build. |
| [`mas-release.yml`](../.github/workflows/mas-release.yml) | — | Builds the Mac App Store package and uploads it; submits nothing. Same `dry-run`/`validate`/`upload` shape. Archives **unsigned** and signs at export with the stored `APPLE_MAS_*` identity, which is what stopped it minting a throwaway certificate every run. |

### Verify and utility

| Workflow | Trigger | What it does |
| :--- | :--- | :--- |
| [`linux-runner.yml`](../.github/workflows/linux-runner.yml) | manual, or a push/PR touching `app/linux/**`, `dev/linux/**` or `app/pubspec.yaml` | Four jobs, because `ci.yml` never compiles `app/linux/runner/*.cc`: `compile` — which is what would have caught v0.13.4 shipping a call to the private `fl_engine_start` — plus `mount-probe`, `popout` (multi-window behaviour under Xvfb) and `flatpak` (opt-in, slow). **`popout` carries `continue-on-error: true`, so the run badge stays green while it fails.** Read the job result, not the badge. |
| [`macos-runner.yml`](../.github/workflows/macos-runner.yml) | manual, or a push/PR touching `app/macos/**`, `app/lib/main.dart`, the headless/webui sources or `dev/macos/**` | Builds the direct-download macOS app on a real Mac and proves the unattended flags put **nothing on screen**: the window comes from the nib, so AppKit shows it whatever the Dart entrypoint decides. Nobody on this project owns a Mac, so no other surface can answer. The script fails rather than passes when a plain launch shows no window either, so a runner that cannot see windows cannot manufacture a green. |
| [`windows-runner.yml`](../.github/workflows/windows-runner.yml) | manual, or a push/PR touching `app/lib/**`, `app/integration_test/**`, `app/pubspec.yaml` or `packages/airclone_rc/**` | Runs the **real app on a real Windows desktop against a real rclone** — engine start, typed rc calls, app state, rendered widgets. Every other test of the app answers `rpc` with a fake, which is what makes the unit suite run in a minute and also what it cannot tell you. Once the engine layer moved out into `packages/airclone_rc`, nothing else in CI asked whether the app, the package and a real rclone still fit together. |
| [`linux-screenshot.yml`](../.github/workflows/linux-screenshot.yml) | manual only (`seconds` input for settle time) | Runs the Linux build headlessly under Xvfb and uploads a **PNG of the window**, so a Linux visual bug can be looked at instead of reasoned about from a screenshot a user sent. Deliberately not a step in `release.yml`: driving a GUI under Xvfb is the flakiest thing in this repo's CI, and a flaky step must never be able to turn a release red. |
| [`ios-verify.yml`](../.github/workflows/ios-verify.yml) | manual, or a push touching the FFI/iOS sources | Builds for the iOS **simulator** with its engine frameworks, runs it, and reads the engine banner off the screen. Distinguishes the three failures a build error hides: the link (Go skips its `cgo_ldflag` directives for c-archive), the strip (Release would delete the Go exports), and `DynamicLibrary.process()` resolving the symbols. Needs no Apple secret. |
| [`mas-verify.yml`](../.github/workflows/mas-verify.yml) | manual, or a push touching the flavour/policy/native sources | Builds the **Mac App Store** flavour and runs it sandboxed on a runner Mac. The sandbox is enforced by the signature plus the entitlement, not by the store, so a denied read fails here exactly as it would for a customer. Also the only compiler this project has for the macOS Swift. Needs no Apple secret. |
| [`ios-screenshots.yml`](../.github/workflows/ios-screenshots.yml) | manual | Captures App Store screenshots on iPhone **and** iPad simulators — both are mandatory, the app ships `TARGETED_DEVICE_FAMILY = "1,2"` — at native resolution, so no cropping. `mode: diagnose` (what devices does this runner have?) \| `capture` \| `record`. Uploading them is `asc-listing.yml`. |
| [`mas-screenshots.yml`](../.github/workflows/mas-screenshots.yml) | manual | Captures Mac screenshots of the **sandboxed** build. Apple accepts only four exact sizes, hence `mode: diagnose` before `capture`. Demo data is seeded inside the app's own container, because a sandboxed app cannot be handed a folder without someone clicking through `NSOpenPanel`. |
| [`apple-revoke-cert.yml`](../.github/workflows/apple-revoke-cert.yml) | manual ([`tool/asc_ios_signing.py`](../tool/asc_ios_signing.py)) | ⛔ **Irreversible.** Revokes ONE Apple certificate by id and nothing else — its own workflow so it never sits one wrong dropdown away from a build. Double-entry confirmation. **Never revoke the certificate under a build that is submitted but not yet live**: the first iOS submission came back INVALID BINARY minutes after *Add for Review* for exactly that. Which id signed what is tracked in [`apple-handoff.md`](apple-handoff.md). |

### Monitoring

| Workflow | Trigger | What it does |
| :--- | :--- | :--- |
| [`rclone-bump.yml`](../.github/workflows/rclone-bump.yml) | weekly cron (Mondays 07:00 UTC) + manual | Opens a **pull request** when upstream rclone moves ahead of the pin, rather than pushing: resolving `latest` at release time would ship an engine nobody had run, and two builds of one tag could differ. The version is pinned in five places (iOS's `build-librclone-ios.sh` included since 2026-09-29, after it lagged a security release), and `ci.yml`'s `rclone-pin` job only warns — a warning in a CI log is precisely how this repo shipped three releases with no bundled rclone. It deliberately leaves the prose comment above the pin alone: that records *why* a version was chosen, and a person has to redo that reasoning. |
| [`store-feedback.yml`](../.github/workflows/store-feedback.yml) | daily cron (08:00 UTC) + manual | Two jobs, both reading Play with `PLAY_SERVICE_ACCOUNT_JSON` and both writing into the run summary. `serving` — "What Play is serving": every track and the version code it actually holds ([`tool/play_tracks.py`](../tool/play_tracks.py)). `play` — "Google Play reviews" ([`tool/play_reviews.py`](../tool/play_reviews.py)). It is scheduled rather than a button because Play serves roughly the **last week** of reviews: a review nobody fetched in time is a review nobody can ever read. It never goes red on review content unless you set `fail_at_or_below` by hand — a one-star review is not a broken pipeline. |

**Release-notes coupling — two different files.** The `release` job uses `dev/releases/$GITHUB_REF_NAME.md`
as `--notes-file` when it exists and emits a `::warning::` + falls back to `--generate-notes` when it
does not. Tags containing `alpha`, `beta`, or `rc` are marked pre-release. If the Release already exists
the job leaves it alone. The store **"what's new"** is *not* that file: it is
[`docs/store/store-release-notes.txt`](../docs/store/store-release-notes.txt), one short text without a
link to the releases page (no store wants one), copied verbatim to
`distribution/whatsnew/whatsnew-en-US` for Play and read by `tool/asc_listing.py` as Apple's `whatsNew`.
`tool/store_submit.py` sends it to Microsoft too. When `store-release-notes-ios.txt`, `-mac.txt` or
`-windows.txt` is beside it, that store gets it instead ([rules](../docs/store/store-release-notes.md)).
It must stay under **500 bytes** — Play truncates silently past that, so `publish-play.yml` fails loudly
instead. Per-tag distillation was removed on purpose: it shipped a mid-sentence fragment of notes
written for a different audience to every store user.

**Gating — one list per workflow**, because they do not share a set:

| Lane | Secrets | Variables |
| :--- | :--- | :--- |
| `release.yml` | `AZURE_TENANT_ID`, `AZURE_CLIENT_ID`, `AZURE_CLIENT_SECRET`; `APPLE_DEVELOPER_ID_APPLICATION_P12_BASE64`, `APPLE_DEVELOPER_ID_APPLICATION_P12_PASSWORD`, `APPLE_ID`, `APPLE_APP_SPECIFIC_PASSWORD`, `APPLE_TEAM_ID`; `AIRCLONE_KEYSTORE_BASE64`, `AIRCLONE_KEYSTORE_PASSWORD`, `AIRCLONE_KEY_ALIAS`, `AIRCLONE_KEY_PASSWORD`; `PLAY_SERVICE_ACCOUNT_JSON` | `WINDOWS_SIGNING_ENABLED`, `AZURE_SIGNING_ENDPOINT`, `AZURE_SIGNING_ACCOUNT`, `AZURE_SIGNING_PROFILE`, `MSIX_IDENTITY_NAME`, `MSIX_PUBLISHER`, `MSIX_DISPLAY_NAME` |
| `submit-msstore.yml` | `STORE_TENANT_ID`, `STORE_CLIENT_ID`, `STORE_CLIENT_SECRET` | `STORE_APP_ID`, `MSIX_IDENTITY_NAME`, `MSIX_PUBLISHER` |
| Play (`play-listing.yml`, `play-images.yml`, `promote-play.yml`, `store-feedback.yml`) | `PLAY_SERVICE_ACCOUNT_JSON` | — |
| Apple, every lane that talks to App Store Connect | `APPSTORE_ISSUER_ID` (a secret, not a variable — a variable is not masked, and this one appeared verbatim in a public log once), `APPSTORE_API_PRIVATE_KEY` (the `.p8` contents); plus `APPLE_REVIEW_CONTACT` on `asc-version.yml` and `asc-submit-review.yml` | `APPSTORE_API_KEY_ID` |
| Apple build + upload, on top of that | `APPLE_TEAM_ID`; iOS: `APPLE_IOS_DIST_P12_BASE64`, `APPLE_IOS_P12_PASSWORD`, `APPLE_IOS_PROVISIONING_PROFILE_BASE64`. macOS: `APPLE_MAS_APP_P12_BASE64`, `APPLE_MAS_INSTALLER_P12_BASE64`, `APPLE_MAS_P12_PASSWORD`, `APPLE_MAS_PROVISIONING_PROFILE_BASE64` | `APPLE_IOS_PROFILE_NAME` |

This table says which lane needs which name. What each Apple name *is* — which identity, which key,
which file it was downloaded from — is the per-secret table in
[`apple-appstore-and-macos.md`](apple-appstore-and-macos.md), and that is the copy to correct first.

Two names that look live and are not: `STORE_PUBLISH_ENABLED` is retired (Store submission is the manual
`submit-msstore.yml`, not a tag side-effect), and `STORE_SELLER_ID` is consumed by **no** workflow or
script — the REST API takes no seller id. Keep the name recorded: it is Partner Center *account* setup,
documented in [`microsoft-account-setup.md`](microsoft-account-setup.md) and
[`msstore-ci-setup.md`](msstore-ci-setup.md).

**What fails hard vs. what degrades quietly** — worth knowing before you trust a job's colour:

| Behaviour | Where |
| :--- | :--- |
| **Hard fail** — tagged build with no Android keystore secret (refuses to publish a debug-signed APK) | `android` job |
| **Hard fail** — tagged build with no Apple signing-cert secret (never ships an unsigned "release") | `macos` job |
| **Hard fail** — the app-local MSVC runtime (`msvcp140.dll`, `vcruntime140*.dll`) is missing from the Release dir | `windows` job |
| **Hard fail** — rclone not bundled / checksum mismatch (was `continue-on-error` until v0.5.3; see below) | `windows` job |
| **Hard fail** — the platform's `librclone` was not built, or an engine is not in the finished file ([`tool/release_engine.py`](../tool/release_engine.py)). Until 1.3.0 the first was only a `::warning::`. The other platforms go on; **Re-run failed jobs** builds the library and then the platform, and [`promote-release.yml`](../.github/workflows/promote-release.yml) looks into the files again | `windows`, `linux`, `macos`, `android` jobs |
| **Degrades** — MSIX build and MSIX upload are `continue-on-error`; a missing `MSIX_*` variable only warns and still produces a package carrying pubspec **placeholder** identity. (Store *submission* is no longer part of a tagged build at all — it is the manual [`submit-msstore.yml`](../.github/workflows/submit-msstore.yml).) | `windows` job |
| **Degrades** — notarization is best-effort and bounded ([`.github/scripts/notarize.sh`](../.github/scripts/notarize.sh)); the signed zip is uploaded **before** notarizing so an Apple outage cannot block a release | `macos` job |

---

## 🚦 What a tag does by itself, and what needs a button

Publishing is deliberately split: things that are cheap to redo happen automatically, things that
cost days or reach every user need a human. Pushing `vX.Y.Z` does **everything in the first table**
with no further action.

| Automatic on a tag | Where |
| :--- | :--- |
| Build + code-sign Windows (signed installer, bundled rclone), macOS (Developer ID + notarized), Linux, Android (release-signed) | [`release.yml`](../.github/workflows/release.yml) |
| Create the GitHub Release from `dev/releases/vX.Y.Z.md` and attach every artifact | `release` job |
| Build the MSIX with injected Store identity and attach it to the release | `windows` job |

| Needs a human to press it | How | Why not automatic |
| :--- | :--- | :--- |
| **Play → open testing** | Actions → *Publish to Google Play (open testing)*, `mode: upload` | open testing is **public**, so a tag pushed for artifacts or an `-rc` would otherwise reach real testers — and Play burns a version code permanently on upload |
| **Play → production** | Actions → *Promote on Google Play* (default 10% staged) | reaches every user; staged rollout is a judgement call |
| **Microsoft Store submission** | Actions → *Submit to Microsoft Store* | certification takes **days** and a bad submission burns a cycle |
| **Apple: build → App Store Connect** | Actions → *Mac App Store (build + upload)* / *iOS App Store (build + upload)*, `mode: upload` | a tag would upload a build nobody chose to submit, and each one consumes a build number |
| **Apple: Add for Review** | Actions → *Submit to App Review (Apple)*, `mode: submit` | the point of no return — changing a version in review means withdrawing it |
| **Apple: release an approved version** | Actions → *Release an approved version (Apple)*, `mode: release` | `releaseType` is MANUAL on purpose: approval and publication being the same event is how a version ships before anyone looks at it. Still a button someone presses — it just no longer needs a Console visit |

Note the shape of the Apple lanes: every step *is* a workflow, but none is a tag side-effect, and none
of the three Apple rows above will do the next one for you.

**The Microsoft Store workflow has three modes. Use `submit`, after a `dry-run`.**

| Mode | Does |
| :--- | :--- |
| `dry-run` | authenticates, reports pricing, pending state and what would change in the store texts; changes nothing |
| `stage` | the manual route: uploads the package and leaves an editable draft; a human then presses *Submit for certification* in Partner Center |
| **`submit`** | **the normal route** — sends the price as an explicit tier and refuses unless it reads back. Without that, a commit published the app at $0 on 2026-08-17 (AGENT.md rule 10) |

Set `delete_pending: true` to **supersede** a submission still in certification — but note that only
works up to `PendingCommit`; once Microsoft has it in `Certification`, Partner Center's *Cancel
certification* button is the only lever, and once it reaches *Publishing* nothing can stop it.

Details: [`play-ci-setup.md`](play-ci-setup.md) · [`msstore-ci-setup.md`](msstore-ci-setup.md) ·
[`microsoft-account-setup.md`](microsoft-account-setup.md) ·
[`apple-appstore-and-macos.md`](apple-appstore-and-macos.md) · [`apple-handoff.md`](apple-handoff.md).

---

## ✅ Release checklist

Distilled from the store runbooks — Microsoft, Play, Apple — and the release history since v0.5.x.
For the full linear path through every store, with who may press each button and when to stop, follow
[`store-release-playbook.md`](store-release-playbook.md).

Since 2026-11-08 a **final** tag (`vX.Y.Z`) ships itself: once `release.yml` is green,
[`ship.yml`](../.github/workflows/ship.yml) promotes the release and sends it to Google Play (production,
100 %), the Microsoft Store and both Apple stores (Add for Review, `AFTER_APPROVAL`), plus the TestFlight
public beta. So push a final tag only for a release Jake asked for; pre-release tags (`-rc1`) still reach
no one. Steps 1 to 4 below are what has to be true before the tag.

1. **Bump the version** in [`app/pubspec.yaml`](../app/pubspec.yaml) (`version: X.Y.Z+N`). The build
   number `+N` is the Play **versionCode** and must strictly increase — the single most common upload
   failure.
2. **Write `dev/releases/vX.Y.Z.md` before tagging.** No file costs you the curated GitHub Release
   notes and nothing else — the stores do not read it. Follow the house style: user-benefit prose, then
   a `## Notes` section naming signing status and known limitations. While you are here, *check* (do
   not rewrite) [`docs/store/store-release-notes.txt`](../docs/store/store-release-notes.txt) — the
   short text of the stores, under 500 bytes or `publish-play.yml` fails the Play upload. Rewrite or
   delete the files of single stores beside it: one about an older version is refused.
3. **Green the local gates first:** `dart format --output=none --set-exit-if-changed .`,
   `flutter analyze` (CI fails on **any** info-level lint), `flutter test`. Run `dart format` with the
   SDK version CI pins — 3.47.0, the native SDK on the dev machine. The Docker image floats `stable`
   and lags that pin (see the note above its `image:` line in
   [`docker-compose.yml`](../docker-compose.yml)); an older formatter reformats files the gate then
   rejects, which is exactly how the v0.6.3 release broke. Analyze and test from Docker are fine.
   Two more gates need no Flutter and are the easy ones to forget, because a tag never runs them:
   `python tool/check-docs.py` and `python tool/check-workflows.py`. `ci.yml`'s `docs` job runs both on
   pushes to `main` and on pull requests — never on a `v*` tag — so the commit carrying the release
   notes is the last run that will catch a dead link, and a workflow file invalidated in that same push
   stays undispatchable for the whole release (which is exactly what an empty GitHub expression does,
   comments included).
4. **Tag `vX.Y.Z` and push.** Every tag creates the *GitHub Release* as a **pre-release** (since
   v0.23.2), so neither a visitor nor the app's update check (which reads `releases/latest`) is sent
   to it while builds are still attaching. When step 5 checks out, run
   [`promote-release.yml`](../.github/workflows/promote-release.yml) (`mode: check`, then
   `mode: promote`) to make it Latest. It refuses unless every platform file is attached and
   non-empty; `allow_missing` names a file you knowingly ship without. An `alpha`/`beta`/`rc` tag is
   never promoted. A **final** tag then ships to every store via `ship.yml`, which runs steps 4 to 6
   itself (2026-11-08); an `-rc` tag publishes to no store. Before v0.8.3 there was no pre-release gate
   and an `-rc` tag reached public open testing like any other, which is the hole the gate closes.
5. **Verify the artifacts — see the rule below.** Do not move on because the run is green.
6. **Store lanes** (by hand; `ship.yml` does this for a final tag, and the playbook is the current
   order). Nothing has been published yet — the tag only built and attached artifacts. Start with
   the pre-submission truth audit in [`../docs/store/README.md`](../docs/store/README.md), then:
   - **Microsoft** — Actions → *Submit to Microsoft Store*, `mode: dry-run`, then `mode: submit`.
     [`tool/store_submit.py`](../tool/store_submit.py) sends the price as an explicit tier and refuses
     to commit unless it reads back (an API commit without one published this app at **$0** on
     2026-08-17); afterwards `tool/msstore_price.py --version X.Y.Z` checks the live price.
     ([`msstore-ci-setup.md`](msstore-ci-setup.md))
   - **Apple (Mac App Store + iOS)** — the ordered runbook is
     [`apple-appstore-and-macos.md`](apple-appstore-and-macos.md) §2, one `gh workflow run` per step:
     `asc-version.yml -f mode=create` if the version record does not exist yet → `asc-listing.yml`
     (`what=text`, then `what=screenshots` per device) → `mas-release.yml -f mode=upload` and
     `ios-release.yml -f mode=upload -f signing=secrets` (the stored identity; **never**
     `signing=ephemeral`, which mints a certificate per run against Apple's per-team cap) →
     `asc-version.yml -f mode=builds` until a `VALID` build of the right platform appears
     (`mode=builds`, not `mode=report` — it reaches the build list without an editable
     version, which is exactly the window right after an upload) →
     `-f mode=apply` → `-f mode=audit` until it prints *No gaps* → `asc-submit-review.yml -f mode=submit
     -f confirm_version=X.Y.Z`. Run each platform separately. By hand, approval does not publish: `releaseType`
     is MANUAL, so a human presses release (`ship.yml` uses `AFTER_APPROVAL`). Apple's `whatsNew` is required on every update and is
     **per-version** — it starts empty each release and never carries forward, which is what got both
     0.7.5 submissions refused minutes after an audit printed *No gaps*. `asc-submit-review.yml`'s
     listing refresh is what fills it, and the audit checks it now. Current state:
     [`apple-handoff.md`](apple-handoff.md).
   - **Play production** when you want it — Actions → *Promote on Google Play*, at the rollout percent
     you want; `dry_run` defaults to true, and re-running with a larger percent widens the same
     rollout. Narrowing a live rollout (or going backwards) is refused unless you pass the override
     ([`tool/play_promote.py`](../tool/play_promote.py), [`google-play-store.md`](google-play-store.md)).
   - **macOS direct download** needs nothing — it is [fully automated](apple-appstore-and-macos.md) by
     the tag; just confirm the notarized zip/DMG landed.
7. **Wrap up:** changelog entry in [`logs/agent-changelog.md`](logs/agent-changelog.md), sync any
   `wiki/` doc whose described behaviour changed, and move any finished plan to
   [`archive-plans/`](archive-plans/README.md).

### 🔍 Verify BY INSPECTING THE ARTIFACT, not by trusting a green check

**Three releases (v0.5.0 – v0.5.2) shipped with no rclone engine behind green CI checks**, because the
bundling step was `continue-on-error` and its failure was invisible in the run summary. The step is
fatal now (v0.5.3), but `continue-on-error` still guards the librclone download and the entire MSIX
lane, so a green run still does not prove an artifact is complete. A second instance of the same class:
the **v0.6.0 MSIX shipped with placeholder identity** — Partner Center rejected it four times, and
v0.6.1 exists only to fix that.

One result is confirmed by asking the system that holds it rather than by a step reporting its own
success: after a Play upload, `publish-play.yml` asks Play whether the version code it just uploaded
is really in open testing ([`tool/play_tracks.py`](../tool/play_tracks.py) `--expect`) and fails the
run when it is not. The tag's `android` job uploads nothing. The rest is on you — download the assets and check:

| Asset | Confirm |
| :--- | :--- |
| The Release page itself | The body is the curated `dev/releases/vX.Y.Z.md` and not GitHub's generated commit list — a missing notes file is only a `::warning::`, and the job falls back to `--generate-notes`. Pre-release flag set only for an `alpha`/`beta`/`rc` tag. |
| `airclone-windows-x64.zip` / `airclone-setup-x64.exe` | `rclone.exe` is inside; `msvcp140.dll` + `vcruntime140.dll` + `vcruntime140_1.dll` sit next to `airclone.exe`; `Get-AuthenticodeSignature` returns **Valid**, timestamped, for the installer, `airclone.exe` and `rclone.exe`. |
| `airclone.msix` | Only submittable when the `MSIX_*` variables were set for that run — otherwise it carries placeholder identity and Partner Center rejects it before certification starts. Cheapest way to know: *Submit to Microsoft Store* with `mode: dry-run`. Its identity check runs **before** the mode branch, so it downloads that release's MSIX, compares Name and Publisher against the repo variables, fails on a `PLACEHOLDER` identity — and creates nothing. |
| `airclone-macos.zip` / `airclone-macos.dmg` | The **notarized, stapled** zip replaced the pre-notarization upload; the DMG is present only when notarization succeeded. |
| `airclone-android-<abi>.apk` / `airclone-playstore.aab` | Install on a real device or emulator, launch, browse a remote. (`airclone-android-universal.apk` is the single-APK convenience build.) |
| `airclone-linux-x64.tar.gz` | Extracts and runs; `librclone.so` present if the in-process engine was expected. |

---

## ⚠️ Read these with care

Two files in `dev/` mislead a skim. Anything else found to be out of date belongs here — and comes
straight back out once it is repaired, because a staleness list naming files somebody already fixed
teaches the next reader to skip the section.

- [`logs/version-history.md`](logs/version-history.md) is a **closed** log of the pre-beta alpha run,
  v0.0.0 → `v0.1.0-beta.1`, and nothing after it. The record since is [`releases/`](releases/) plus
  `git tag`; a new release is written there, never appended here. Its `Level` column is a leftover from
  a three-part numbering idea this repo never used — every Airclone tag is plain semver.
- [`archive-plans/`](archive-plans/README.md) lags what has shipped, because plans are moved there
  during wrap-up rather than when the code lands. A plan still sitting in [`plans/`](plans/) is
  therefore not evidence that it has not shipped: read the plan's own status line, not the directory
  it sits in.

Per-store *status* is deliberately not kept here or in [`../docs/store/README.md`](../docs/store/README.md)
— two hubs both claiming it is how the Apple rows there fell two platforms behind. Each store's runbook
owns its own state, and [`apple-handoff.md`](apple-handoff.md) owns Apple's.

---

## 🔒 Public-repo rule

This repository is **public**. Never commit GUIDs of any kind (Partner Center publisher/tenant/seller/
app ids, Azure subscription ids), D-U-N-S numbers, physical addresses, personal email addresses, or
infrastructure hostnames. Use `<placeholder>` tokens in these docs and say where the real value lives —
e.g. "in repo variable `MSIX_PUBLISHER`", "in [`vault/`](vault/README.md)", "in `dev/secrets/`". Signing
secrets live only in GitHub Secrets, which are write-only and cannot be read back; account as-built
records live in the encrypted vault, which is committed as ciphertext and never as plaintext.

---

## Related

- [`../wiki/core/00-system-index.md`](../wiki/core/00-system-index.md) — the architecture library's
  master router (this hub is its operational counterpart).
- [`../docs/store/README.md`](../docs/store/README.md) — store submission index: pricing policy, the
  pre-submission truth audit, and per-platform listing assets.
- [`../AGENT.md`](../AGENT.md) — agent entry point: mandatory reading order, core development rules,
  and the Wrap-Up Protocol that feeds `logs/` and `archive-plans/`.
- [`../wiki/core/17-docs-blueprint.md`](../wiki/core/17-docs-blueprint.md) — how this documentation
  library is organised and extended.
- [`../wiki/core/18-knowledge-capture.md`](../wiki/core/18-knowledge-capture.md) — where decisions and
  gotchas get recorded.
- [`../wiki/core/14-performance-standards.md`](../wiki/core/14-performance-standards.md) — the
  concurrency budgets and reliability invariants a release is expected to hold.
