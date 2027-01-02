# 📝 Agent Changelog

All changes made by AI agents are tracked chronologically below (most recent first).

Coverage has two holes, so treat a missing date as "not written down" rather than "nothing
happened": nothing was logged between 2026-07-02 and 2026-07-15, or between 2026-07-15 and
2026-08-11 — that span is v0.2.0-beta.1 through v0.6.1, some two dozen releases, recorded only in
[`dev/releases/`](../releases/).

---

<!-- New entries go immediately BELOW this comment, most recent first. Keep this comment where
     it is: it used to say ABOVE, which pushed it further down the file with every entry until
     it sat hundreds of lines under the newest one and pointed writers at the wrong place. -->

## [2027-01-02 16:16] - Keep CLI welcome immediate without a chosen older engine

**Agent:** DeepSeek (V4.1 Flash)

**Files Modified:**
- `app/lib/src/assistant/host.dart`, `app/test/assistant_host_test.dart`, `dev/logs/agent-changelog.md`

**Database/API Changes:** none

**Summary:** `_engineWarning` now reads the saved engine choice before touching the engine: no chosen older series and no untold fallback returns at once, so settings/status CLI calls do not wait for a stuck or locked engine; only a chosen older series waits at most 3 s for the engine to settle, with no warning if it does not. Tests cover the fast no-choice welcome, chosen + settled warning, and chosen + never-ready welcome after the limit.

## [2027-01-02 15:40] - Repair active older-program download and CLI fallback warning

**Agent:** DeepSeek (V4.1 Flash)

**Files Modified:**
- `app/lib/src/rclone/beta_engine.dart`, `app/lib/src/ui/beta_engine_section.dart`, `app/lib/src/assistant/{core,host,bridge_server}.dart`
- `app/test/{beta_engine,beta_engine_section,engine_choice_library,older_program_real_download,assistant_bridge,assistant_rig}.dart`
- `packages/airclone_ipc/lib/src/frames.dart`, `packages/airclone_wire/lib/src/bridge/bridge_client.dart`, `packages/airclone_wire/lib/src/cli/runner.dart` and tests
- `docs/guide/{command-line,engine-versions}.md`, `wiki/core/10-external-integrations.md`, `dev/logs/agent-changelog.md`

**Database/API Changes:** none; optional `warning` field on the bridge welcome frame.

**Summary:** Fixed the active Settings older-program (and beta) download isolate failure: `Isolate.run` now runs through a static helper taking only the archive bytes and entry name, keeping UI callbacks out of its captured context; unknown errors in `BetaEngineSection._run` still show the plain message but log the real error and stack to diagnostics. CLI welcome frames now carry the missing-program reason and `airclone-cli` prints it as one `airclone: ...` line on stderr (stdout and `--json` stay clean). Tests cover unsendable `onStatus`/`BetaDownloadControl` closures in unit, real-download, and real Settings widget flows in Binary and Auto, plus diagnostics logging and CLI stderr/JSON behavior.

## [2027-01-02 10:40] - Real older-program download test on real runners

**Agent:** DeepSeek (V4.1 Flash)

**Files Modified:**
- `app/test/older_program_real_download_test.dart` (new), `.github/workflows/{macos-runner,windows-runner,linux-runner}.yml`, `dev/logs/agent-changelog.md`

**Database/API Changes:** none

**Summary:** Opt-in `AIRCLONE_REAL_DOWNLOAD=1` test downloads the real older rclone program from downloads.rclone.org with the app's real pinned archive/program SHA-256 checks into a temporary folder, checks its bytes, version and that a second call makes no request, then starts it as rcd and asks `core/version`. Retries up to 3 attempts only on network/rclone.org availability failures with a clear third-party/network message; checksum/pin errors fail immediately. One timeout-bounded step runs it in macos-runner, windows-runner and linux-runner's compile job; on macOS it also prints `uname -m`, `xattr -l` and `codesign -dv` of the downloaded file via expanded test output.

## [2027-01-02 10:05] - Repair unattended engine restarts and background-download restart note

**Agent:** DeepSeek (V4.1 Flash)

**Files Modified:**
- `app/lib/main.dart`, `app/lib/src/headless/headless_runner.dart`, `app/lib/src/webui/webui_runner.dart`, `app/lib/src/state/{engine_controller,jobs_controller}.dart`
- `app/test/{engine_choice_library,headless_breaker,headless_first_run,settings_copy,windows_task_lease}_test.dart`
- `docs/guide/{engine-versions,getting-started,platforms}.md`, `wiki/core/10-external-integrations.md`

**Database/API Changes:** none; removes `activeJobCountProvider`.

**Summary:** `EngineController.unattended` is now set once at each unattended process entry (main for assistant host, `--webui` and headless, plus `runHeadlessInProcess`, `runWebUi` and `startEngineUnattended`) and never reset, so a long headless/Web UI process that later restarts its engine cannot start a download; tests reset the static in tearDown and check an engine death/restart/bootstrap makes no download request. The automatic engine switch after a background older-program download is gone: the running engine stays untouched, `clearDeferred` removes the deferred reason, the existing `engineRestartNoteProvider` says `rclone v1.75.2 will be used after Airclone restarts` for the next start, and the next start uses the downloaded program. Removed `_engineIdleForSwitch`, `_waitForResolve`, `_waitForStartSettled`, `_resolveSettled`, `activeJobCountProvider` and its job-controller hook, and moved background fetch scheduling to after the bootstrap engine has started. Updated guide and wiki wording.

## [2027-01-02 09:37] - Older rclone program downloads on direct desktop builds

**Agent:** DeepSeek (V4.1 Flash)

**Files Modified:**
- `tool/{desktop_engines,release_engine,flathub_recipe}.py`, `tool/test_{desktop_engines,release_engine,packaging}.py`
- `.github/workflows/{release,ci}.yml`, `app/linux/flathub/{flatpak-flutter.yaml,com.gigaionllc.airclone.yaml,README.md}`
- `app/lib/src/rclone/{beta_engine,engine_version_source,bundled_engine_source,android_engine_source}.dart`, `app/lib/src/state/{engine_controller,jobs_controller}.dart`, `app/lib/src/ui/beta_engine_section.dart`, `app/lib/src/headless/headless_runner.dart`, `app/lib/main.dart`
- `app/test/{older_program_test,beta_engine_section_test,engine_choice_library_test,bundled_engine_source_test}.dart`, `app/test/support/older_download_harness.dart`
- `README.md`, `docs/guide/{installing,engine-versions,platforms,getting-started,README}.md`, `wiki/core/{10-external-integrations,14-performance-standards,15-security}.md`, `dev/windows-signing-and-store.md`, `dev/store-release-playbook.md`

**Database/API Changes:** none; `EngineVersionSource` gains `downloadsProgram` and `includesProgram(pin)`.

**Summary:** Direct desktop downloads (Windows installer/zip, macOS dmg/zip, Linux tar/AppImage, GitHub-release Flatpak) now carry the current rclone program and both libraries, and no older 1.75.2 program. Choosing 1.75.2 in Auto or Binary explains the ~30 MB rclone.org download, checks the pinned archive and program SHA-256 values, shows MB progress with Cancel, stages under `engine-beta/stable-v1.75.2.part`, and only renames after the version probe; failures/cancel/offline/wrong checksum/full disk leave the running engine and choice untouched and no half-written program. Once downloaded it runs offline and is checked against the pinned program hash before each start. MSIX (added to the same Windows build before packing and rewriting `engines.json`), the marked Flathub build, Android, iOS and the Docker/Web UI image keep the older program inside; `desktop_engines.py` exact file/manifest verification, `release_engine.py` per-channel sets and `verify --store` enforce that. A saved 1.5.0 1.75.2 program choice on direct builds fetches in the background of a foreground start online and switches when no job/mount/serve is active; offline Auto uses the in-process 1.75.2 library, otherwise 1.76.1 runs with a one-time deferred reason that keeps `series` in `choice.json` and adds a Settings retry button; headless/scheduled/CLI/Web UI/assistant-host runs never download or wait on a question. Measured savings from removing the older program (compressed contribution in the existing two-engine packages): Windows zip 29,965,024 bytes (28.58 MiB), macOS zip 63,131,965 bytes (60.21 MiB), Linux x64 tar.gz 29,214,975 bytes (27.86 MiB), Linux arm64 tar.gz 26,330,767 bytes (25.11 MiB); installer/DMG/AppImage/Flatpak save the same removed binary's compressed size, while MSIX/Flathub/Docker save none. Tests cover fake server success/progress/cancel/stalled cancel/offline/wrong archive/program/version/full disk, mixed source trust, per-channel workflow ordering and UI dialogs/fallback/retry; docs and wiki updated, macOS proof notes the same engine-beta download path as a beta with arch zip (not universal), no quarantine xattr from Dart HTTP, and official signed/notarized rclone binaries.

## [2027-01-02 06:30] - Review repairs: installer sweep, verify-only extras, recipe texts

**Agent:** DeepSeek (V4.1 Flash)

**Files Modified:**
- `app/windows/installer/airclone.iss`, `.github/workflows/release.yml`, `tool/test_packaging.py`
- `tool/desktop_engines.py`, `tool/build_desktop_libraries.py`, `tool/test_desktop_engines.py`, `dev/desktop/build-librclone-older.sh`
- `dev/fdroid/com.gigaionllc.airclone.yml`, `app/linux/flathub/{README.md,flatpak-flutter.yaml}`, `tool/flathub_recipe.py`

**Database/API Changes:** none

**Summary:** Restored the v1.5.0 `[InstallDelete]` engines-folder sweep in the Windows installer, its release test and packaging test. Removed the fixed retired-version cleanup from desktop build tools and scripts; `desktop_engines.py verify` already fails on any unpinned file under `engines/` and now has a test proving it does not delete the extra file. Restored the F-Droid recipe text to the 508b1dee version (it is pinned to the four-engine 1.5.0 commit); the recipe check validates the current pin list and does not read the pinned commit's list. Reworded the Flathub recipe README/header to say the rclone modules are prepared for the two newest versions but the pinned 1.5.0 source has not been built or tested as a two-engine recipe; `flathub_recipe.py` still renews the old pin comment to the new wording.

## [2027-01-02 05:54] - Every platform carries the two newest rclone engines

**Agent:** DeepSeek (V4.1 Flash)

**Files Modified:**
- `dev/rclone-versions.json`, `tool/engine_versions.py`, `app/lib/src/rclone/engine_versions.dart`, `tool/desktop_engines.py`, `tool/release_engine.py`, `tool/build_desktop_libraries.py`, `tool/build_android_engines.py`, `tool/check_engine_version.py`, `tool/flathub_recipe.py`, `tool/fdroid_recipe.py`, `tool/fdroid_hooks.py`
- `app/lib/src/rclone/{beta_engine,engine_version_source,android_engine_source}.dart`, `app/lib/src/state/{engine_controller,host_platform,s3_pager,build_flavor}.dart`, `app/lib/src/ui/{beta_engine_section,add_remote/sign_in_step}.dart`
- `app/windows/installer/airclone.iss`, `dev/ios/*`, `dev/desktop/build-librclone-older.sh`, `dev/macos/check-engines.sh`, `dev/fdroid/com.gigaionllc.airclone.yml`, `app/linux/flathub/*` (dropped the two old Go module lists), `.github/workflows/{ci,librclone,release,rclone-bump,engine-versions-proof}.yml`, `dev/apple-engines/check-proof.py`
- Docs/store/wiki: `README.md`, `docs/guide/*`, `docs/store/{apple,play,windows,store-release-notes-*}` , `fastlane/metadata/android/en-US/full_description.txt`, `wiki/core/{08-core-architecture,10-external-integrations}.md`, `dev/README.md`, `dev/apple-engines/README.md`, `dev/windows-signing-and-store.md`, `dev/store-release-playbook.md`, `app/linux/packaging/com.gigaionllc.airclone.{metainfo.xml,yml}`
- Tests: `app/test/{engine_choice_library,bundled_engine_source,beta_engine_section,beta_engine,engine_texts,startup_heal}_test.dart`, `tool/test_{packaging,desktop_engines,release_engine,flathub_recipe,fdroid_recipe,check_engine_version}.py`

**Database/API Changes:** none

**Summary:** One pin list now defines the two newest rclone versions (`v1.76.1` and `v1.75.2`) for every platform; the `platforms` map, generated platform list, `HostPlatform.enginePlatform` and `versions --platform` are gone, and the tool requires exactly two pins. `refresh` selects the newest upstream series and the series before it. Builds, libraries, Android APKs/AAB, Apple frameworks, Flatpak/F-Droid recipes, Docker/Web UI, checks, proofs and workflows carry those two. A saved 1.5.0 choice of 1.74.4 or 1.73.5, or a choice file from another device naming an unavailable series, starts 1.76.1 in both engine modes and in background/scheduled runs, leaves settings and remotes untouched, and says why once; desktop runs also fall back when the saved program path is gone. The Windows installer removes the six exact files of the two dropped engines by full name (build tools clean those same names from reused build folders); AppImage replaces its single file atomically and the portable zip has no self-updater over a folder. The iOS raw-size guard stays. Docs and store listings now say "the two newest rclone versions"; `dev/releases/v1.5.0.md` and older release notes stay history.

## [2027-01-02 05:35] - iPhone and iPad carry two rclone engines

**Agent:** DeepSeek (V4.1 Flash)

**Files Modified:**
- `dev/rclone-versions.json`, `tool/engine_versions.py`, `app/lib/src/rclone/engine_versions.dart`
- `dev/ios/build-librclone-ios.sh`, `dev/ios/check-engines.sh`, `dev/apple-engines/check-proof.py`, `.github/workflows/engine-versions-proof.yml`, `.github/workflows/release.yml`
- `app/lib/src/rclone/beta_engine.dart`, `app/lib/src/rclone/engine_version_source.dart`, `app/lib/src/state/engine_controller.dart`, `app/lib/src/state/host_platform.dart`, `app/lib/src/ui/beta_engine_section.dart` and their tests
- `README.md`, `docs/guide/`, `docs/store/apple/listing-ios-en-US.md`, `docs/store/store-release-notes-ios.txt`, `wiki/core/`, `dev/README.md`, `dev/apple-engines/README.md`, `tool/test_packaging.py`

**Database/API Changes:** none

**Summary:** The one pin file now has a `platforms` map: iPhone and iPad carry rclone 1.76.1 and 1.75.2, while Windows, macOS, Linux, Android and the Mac App Store keep all four. iOS builds, checks, app library lists and Settings use that list; an iPhone choice of 1.74.4 or 1.73.5 from 1.5.0, or a choice file from another device naming a version this platform lacks, starts 1.76.1 with settings and remotes untouched and says why once in plain words. The iOS check rejects missing and extra engine frameworks and fails over 220,000,000 raw bytes (Apple processed 1.5.0 at 0.906 x 329.6 MB raw; two engines estimate 203 MB raw and 184-196 MB processed). The engine size audit found `-s -w`, `-trimpath`, dead-strip, exported-symbol list and device `strip -x` already in place, dSYMs outside the app and only tiny plist resources; no risk-free material reduction beyond removing the two engines, so no build flag changed. Docs and iOS store texts now say two on iPhone and iPad.

## [2027-01-01 03:41] - Four load-flaky tests wait for their conditions

**Agent:** DeepSeek (V4.1 Flash)

**Files Modified:**
- `app/test/transfer_may_not_start_test.dart`
- `app/test/beta_engine_switch_test.dart`
- `app/test/quick_connect_ui_test.dart`
- `app/test/assistant_engine_test.dart`

**Database/API Changes:** none

**Summary:** Tests only. Wait for the user transfer to start before teardown, wait for the beta restart and give-up states instead of fixed delays, wait for Quick Connect dialogs/actions to reach their expected state instead of a fixed `_settle` loop, and give the real-engine privacy test a 3-minute timeout instead of the 30-second default.

## [2027-01-01 02:07] - Final 1.5.0 preflight corrections

**Agent:** DeepSeek (V4.1 Flash)

**Files Modified:**
- `app/pubspec.yaml`, `dev/fdroid/com.gigaionllc.airclone.yml`, `tool/test_fdroid_recipe.py`, `fastlane/metadata/android/en-US/changelogs/{1189,2189,4189}.txt`
- `app/linux/packaging/com.gigaionllc.airclone.metainfo.xml`, `dev/releases/v1.5.0.md`, `website/site.json`, `docs/guide/README.md`, `dev/archive-plans/keep-file-details-plan.md`
- `tool/flathub_recipe.py`, `tool/test_flathub_recipe.py`

**Database/API Changes:** none

**Summary:** Build number 189 across pubspec, F-Droid recipe, recipe test and changelog filenames; MetaInfo date 2027-01-01; release-note sizes with "about" and the Settings live theme and quick S3 folder delete notes; engine-versions chapter placed in site.json and the guide index; owner name removed from the archived plan; `flathub_recipe.py renew` now updates the Flatpak pin header comment.

## [2026-12-31 02:12] - Merge release/v1.5.0 (833f1edc) into lane/old-look-words

**Agent:** DeepSeek (V4.1 Flash)

**Files Modified:**
- Merged `833f1edc` (large S3 folders): S3 paging/state/UI files and tests; resolved conflicts in `app/lib/src/ui/{big_folder_notice,commands/file_actions,home_screen}.dart`
- Ported deleted-file changes into present styles: `app/lib/src/ui/media_view.dart`, `app/lib/src/ui/big_folder_notice.dart`; kept `browser_pane.dart` and `shell/status_bar.dart` deleted
- Tests: `app/test/big_folder_paging_test.dart` (style paths), new `app/test/big_folder_styles_test.dart`
- Texts: `dev/releases/v1.5.0.md`, `docs/guide/{browsing,platforms}.md`, store release notes; `docs/store/store-release-notes*.txt`

**Database/API Changes:** none

**Summary:** All S3 behaviour from the release branch is present in Windows, macOS and Linux Style on desktop, phone/tablet and TV: the notice bar and controls, partial counts, loaded-only sort/search/select-all wording, drop/rename/new-folder/paste guards and the three guards ported from deleted `browser_pane.dart` to `media_view.dart`. `big_folder_notice.dart` uses `AircloneTheme.of(context)` (no `AircloneColors.light` fallback), 48px Android touch targets and screen-reader names. Store notes still carry both large S3 folders and old look, each under 500 bytes; the old-look notice wording now says the notice is in the file area. Note: the one-time page still suggests Windows Style on every system (`suggestLook`), so the release note says that instead of the requested "style of your system".

## [2026-12-31 01:37] - Old-look wording removed; public texts state the three styles

**Agent:** DeepSeek (V4.1 Flash)

**Files Modified:**
- `README.md`, `website/index.html`, `dev/releases/v1.5.0.md`, `app/linux/packaging/com.gigaionllc.airclone.metainfo.xml`
- `docs/guide/{README,getting-started,platforms}.md`, `wiki/core/20-explorer-design.md`
- `docs/store/store-release-notes{,-ios,-mac,-windows}.txt`, `docs/store/{play,windows,apple}/listing*.md`
- `fastlane/metadata/android/en-US/{full_description.txt,changelogs/1188.txt,changelogs/2188.txt,changelogs/4188.txt}`
- Comments and test names in `app/lib/src/{state,ui}/…`, `app/test/…` (including rename `classic_and_mac_targets_test.dart` to `windows_and_mac_targets_test.dart`)

**Database/API Changes:** none

**Summary:** All public texts now say the older Airclone look is gone, Airclone looks like Windows, macOS or Linux (Windows and Linux on iPhone/iPad), and old-look users open in Windows Style with nothing else in their settings changed; old release notes, changelogs and history were left untouched. Code comments and test names no longer call the removed layout "Airclone design/layout/style" or "classic". The picture audit is recorded in the lane's `task/pictures-todo.md`: 14 raw captures in `docs/store/play/{phone,tablet-10in}` still show the old look; all other picture sets checked are current. Note: code at this commit migrates old-look users to Windows Style on every system (not the system's own style); no code was changed by this text task.

## [2026-12-31 00:38] - Texts for the four rclone versions and very large S3 folders

**Agent:** DeepSeek (V4.1 Flash)

**Files Modified:**
- `README.md`, `dev/releases/v1.5.0.md`, `app/linux/packaging/com.gigaionllc.airclone.metainfo.xml`, `website/index.html`
- `docs/guide/README.md`, `engine-versions.md`, `platforms.md`, `getting-started.md`, `installing.md`, `browsing.md`
- `docs/store/store-release-notes.txt`, `-ios.txt`, `-mac.txt`, `-windows.txt`, `store-release-notes.md`
- `docs/store/play/listing-en-US.md`, `docs/store/windows/listing-en-US.md`, `docs/store/apple/listing-en-US.md`, `listing-ios-en-US.md`
- `fastlane/metadata/android/en-US/full_description.txt`, `changelogs/1188.txt`, `2188.txt`, `4188.txt`
- `dev/windows-signing-and-store.md`, `dev/fdroid/com.gigaionllc.airclone.yml`

**Database/API Changes:** none

**Summary:** Every user and store text now says every build offers the current rclone version and three earlier series, with Google Play's older engines downloaded on demand when chosen, restart on iPhone/iPad/Mac App Store, beta only in direct desktop downloads, and measured package sizes; Flathub/Flatpak has the choice and old no-choice lines are gone. Very large S3 folders are described as S3-only paged loading (first 5,000, +5,000, up to 100,000, Stop, Name starts with) with sorting, search and Select all covering only loaded files until complete. Play common notes avoid claiming all four are installed; Microsoft tester notes and F-Droid metadata say all engine versions ship inside and no program code is downloaded, with F-Droid built from source.

## [2026-12-31 00:26] - F-Droid recipe builds all four rclone engines and checks them against the pins

**Agent:** DeepSeek (V4.1 Flash)

**Files Modified:**
- `dev/fdroid/com.gigaionllc.airclone.yml` (new), `tool/fdroid_recipe.py` (new), `tool/test_fdroid_recipe.py` (new), `tool/test_packaging.py`, `.github/workflows/ci.yml`
- `README.md`, `dev/README.md`, `docs/guide/engine-versions.md`, `docs/guide/platforms.md`, `dev/releases/v1.5.0.md`
- `app/lib/src/state/build_flavor.dart`, `app/lib/src/rclone/android_engine_source.dart`, `app/android/app/build.gradle.kts`, `app/test/release_lanes_test.dart`
- `fastlane/metadata/android/en-US/changelogs/1188.txt`, `2188.txt`, `4188.txt`

**Database/API Changes:** none

**Summary:** The F-Droid recipe now builds all four rclone versions from source per ABI with one Go 1.27.5 pin and passes `AIRCLONE_OLDER_ENGINES=true`, so Settings offers the same engine switch as the direct APK with no runtime download; `tool/fdroid_recipe.py check` fails on drift from `dev/rclone-versions.json` or `app/pubspec.yaml`, and the checks run in CI. The arm64-v8a 1.5.0 build (versionCode 2188) passed `fdroid lint` and `fdroid scanner` in `fdroidserver:buildserver-trixie` under a 12 GB memory limit (26 min 40 s, APK 133,251,377 bytes, all four engines report v1.76.1/v1.75.2/v1.74.4/v1.73.5, no Play/GMS/ML Kit classes); the other two ABIs were not rebuilt with four engines. The bundled older engines' advisories and possible `KnownVulnerabilities` are documented in the draft recipe notes.

## [2026-12-30 23:05] - Apple engine proof numbers recorded

**Agent:** DeepSeek (V4.1 Flash)

**Files Modified:**
- `dev/apple-engines/README.md` (new), `dev/README.md`, `wiki/core/08-core-architecture.md`, `docs/guide/engine-versions.md`

**Database/API Changes:** none

**Summary:** The passed Apple proof (run 52840983838, commit 2237d226) is written down per version: five Mac App Store starts took 5.06-6.18 s and added 42-46 MB RSS (mean 43.2 MB; current-only copy 5.58 s and +49 MB); five iPhone simulator starts took 0.23-0.34 s, and simulator memory is labelled as not comparable with a phone. The unsigned iPhone/iPad IPA grew by 66,342,471 bytes (114,976,211 vs 48,633,740 bytes), cross-checked against the three older engine binaries' gzip sizes; the Mac app is 159.0 MB larger zipped.

## [2026-12-30 22:05] - Background engine starts on iOS do not leave false start markers

**Agent:** DeepSeek (V4.1 Flash)

**Files Modified:**
- `app/lib/src/state/engine_controller.dart`, `app/lib/src/headless/headless_runner.dart`, `app/lib/src/state/android_work_entrypoint.dart`
- `app/test/engine_choice_library_test.dart`

**Database/API Changes:** none

**Summary:** A background task start (iOS BGProcessingTask / Android WorkManager) now writes its start-attempt marker only after the engine has really opened, and does not count or clear another start's leftover markers; foreground starts keep the pre-open marker. Opening the engine adds 41-45 MB RSS per version on the Mac proof (mean 42.6 MB), 1-2 MB apart across versions.

## [2026-12-30 21:37] - Apple builds choose one of four rclone versions; older engines packaged for the Mac App Store

**Agent:** DeepSeek (V4.1 Flash)

**Files Modified:**
- `app/lib/src/rclone/bundled_engine_source.dart`, `engine_version_source.dart`, `app/test/bundled_engine_source_test.dart`
- `dev/macos/check-engines.sh` (new), `.github/workflows/mas-release.yml`, `mas-verify.yml`, `release.yml`
- `docs/store/apple/listing-en-US.md`, `listing-ios-en-US.md`, `docs/store/store-release-notes-mac.txt`, `-ios.txt`
- `docs/guide/engine-versions.md`, `platforms.md`, `getting-started.md`, `wiki/core/08-core-architecture.md`

**Database/API Changes:** none

**Summary:** The Mac App Store, iPhone and iPad builds list the pinned current and three older engine libraries as `BundledEngineSource.libraries` with no byte hash: the list is compiled into the signed app, Apple re-signs the frameworks on upload, and the system signature plus the version reported at start replace the hash. MAS release builds, copies and signs the older dylibs and copies dSYMs into the archive; verification checks all four libraries and exports; release notes, review notes and guide pages name the included versions and their warning.

## [2026-12-30 12:00] - Old Airclone layout removed; three styles remain

**Agent:** OpenCode

**Files Modified:**
- `app/lib/src/ui/` — old-look shell, pane, row, tab, mobile and tree widgets deleted; Linux Style's photos-by-date view moved to `media_view.dart` with `thumb_request.dart`; shared split, menu, command and start-page pieces kept in the three styles and `layout_kit/`.
- `app/lib/src/state/{app_layout,look_intro,pane_layout,split_sides}.dart`, `app/lib/src/ui/{home_screen,look_intro,look_intro_preview,popout_image_app}.dart`, `app/lib/src/ui/theme/`, command tables, tests, `docs/guide/`, `wiki/`, `dev/releases/v1.5.0.md`.
- Old store and guide captures are listed in the task results; no new store pictures were made.

**Database/API Changes:** Stored `layout_<form>=airclone` is rewritten to `explorer` at start, old `airclone_*` session keys are copied to `explorer_*` where absent, and `look_intro_old_gone_<form>` keeps the one-time old-look question open until answered or closed.

**Summary:** Windows Style, macOS Style and Linux Style are the only styles; Windows Style is the default and fallback on every system, and old-look users get one page saying the older Airclone look is gone. Stored preferences migrate without losing tabs, folders, sort, views or sizes. Split orientation (Adaptive / Side by side / Stacked) works in all three styles through the shared split command tables and `KitSides`; start-page search filters in all styles and Recent is opt-in under Settings → Advanced and reachable from every style. The old Airclone skin and its tokens/chrome are deleted; each style wears its own skin, default themes use Windows, and the pop-out image window follows the chosen style or Windows. Guide, wiki, README references and the v1.5.0 note describe the three styles.

## [2026-12-30 11:00] - Older engine: two-way sync says it is off before a first sync
**Agent:** Claude Code (Claude Sonnet 5.6)
**Files Modified:**
- `app/lib/src/ui/two_way_off_dialog.dart` (new), `tasks_panel.dart`, `transfer_options_dialog.dart`, `sync_here_action.dart`, `commands/file_actions.dart`
- `app/test/two_way_off_dialog_test.dart`
**Database/API Changes:** None
**Summary:** With rclone before 1.76.1, a two-way run started by hand now says that two-way sync is off before any first-sync window, the transfer window says it when Two-way is chosen, and a dry run stays possible.

## [2026-12-30 09:40] - Clean up leaves names without a time; Edit says Save

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `backup_prune.dart`, `backup_actions.dart`, `transfer_options_dialog.dart`, `tasks_panel.dart`, tests, `backup.md`, `scheduling.md`, `feat-backup.md`, release notes

**Database/API Changes:** none

**Summary:** A cleanup takes files without a time in their name only when ticked; making or editing a task says Save and Edit offers no dry run; the empty task list reads right on a phone.

## [2026-12-30 08:45] - Saved tasks title with large text

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `tasks_panel.dart`

**Database/API Changes:** none

**Summary:** On a narrow phone with large text the list icon stays on the title's line when New task moves under it.

## [2026-12-30 08:35] - Clean up takes the 500 oldest instead of refusing

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `backup_prune.dart`, `backup_actions.dart`, `feat-backup.md`, clean-up tests

**Database/API Changes:** none

**Summary:** Above 500 old versions a cleanup now deletes the oldest 500, says the total before the confirm, can be run again and stops between files; the age rule is judged over all versions.

## [2026-12-30 08:10] - Edit on a saved task keeps the folders of the device

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `task_places.dart`, `from_to_picker.dart`, `tasks_panel.dart`, `edit_task_places_test.dart`

**Database/API Changes:** none

**Summary:** Edit looked for a task's places among the remotes only, so a folder of the phone came up empty; both places are now filled in, shown with their saved names, and an unchanged save leaves the task as it was.

## [2026-12-30 07:45] - First sync again reads plainly on a phone

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `bisync_confirm.dart`, `tasks_panel.dart`, `jobs_panel.dart`, `explorer_transfers_parts.dart`, `file_times.dart`, `task_row_narrow_test.dart`, `job_row_narrow_test.dart`

**Database/API Changes:** none

**Summary:** Wording of the first sync window, task rows and size-only notes is plainer; a finished transfer and the Transfers header can be read on a narrow phone with large text.

## [2026-12-30 07:40] - Copies kept by older versions keep their names

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `old_copies.dart`, `transfer_options.dart`, `transfer_service.dart`, `sync_preview.dart`, `task_actions.dart`, three engine tests, `feat-backup.md`

**Database/API Changes:** none

**Summary:** A Sync with "Keep replaced files" leaves `name.replaced.ext` copies that are only in the destination alone, so it no longer renames them; a file of that pattern which is in the source is synced as before.

## [2026-12-30 05:55] - The time step leaves no changed file looking unchanged

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `transfer_service.dart`, `two_way_first_sync_again_engine_test.dart`

**Database/API Changes:** none

**Summary:** Files written in the last 10 minutes are left alone, set files have their checksums asked for again (unconfirmed ones get the present time), and links are never followed.

## [2026-12-30 05:10] - Every replaced version is kept, with its time

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `task_kind.dart`, `backup_retention.dart`, `transfer_options.dart`, `transfer_service.dart`, `sync_preview.dart`, `task_actions.dart`, `tasks_panel.dart`, `transfer_options_dialog.dart`, `sync_preview_dialog.dart`, tests, `dev/releases/v1.5.0.md`, `wiki/features/feat-backup.md`

**Database/API Changes:** none; new names are `name.replaced-YYYYMMDD-HHMMSSmmm.ext`

**Summary:** The fixed `.replaced` suffix let each replacement overwrite the one before. Each attempt now has its own suffix, Sync leaves stamped names alone, and cleanup counts from the stamp.

## [2026-12-30 05:00] - Fixes after review of the first sync again

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `transfer_service.dart`, `task_runner.dart`, `tasks_controller.dart`, `tasks_panel.dart`, `two_way_first_sync_again_engine_test.dart`, `dev/releases/v1.5.0.md`

**Database/API Changes:** none

**Summary:** The kept folder's name is saved before anything is replaced, or the run is refused. The time step sets only the file time (no copy, so nothing can be overwritten), and Stop ends it before the task is free again. An old size-only task says so in its row and keeps what it replaces when made anew.

## [2026-12-30 03:30] - Saved tasks row on a phone
**Agent:** Claude Code (Claude Sonnet 5.6)
**Files Modified:**
- `app/lib/src/ui/tasks_panel.dart`
- `app/test/task_row_narrow_test.dart`
**Database/API Changes:** None
**Summary:** Where a saved task's controls would squeeze its name and places, they now sit under the text, and on a short screen the notes under the list scroll with it.

## [2026-12-30 00:40] - Android: files are compared by time or checksum, not by size alone

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `file_times.dart` (new), `engine_controller.dart`, `transfer_options.dart`, `transfer_service.dart`, `task_runner.dart`, `scheduler_controller.dart`, `headless_runner.dart`, `task_actions.dart`, `console_controller.dart`, `tasks_panel.dart`, `transfer_options_dialog.dart`, `sync_here_action.dart`, `file_actions.dart`, `http_rclone_client.dart`, tests

**Database/API Changes:** saved tasks gain `baselineHasTimes`, `keptFolders`, `comparesContents` (absent = empty/false), and a run record may carry `notice`

**Review fixes:** a new kept folder for every attempt; only the task's own folders are left out; a good Retry records the baseline; the result names the folders.

**Summary:** `RCLONE_LOCAL_NO_SET_MODTIME` is set only where a probe of the storage fails. Two-way tasks baselined before must make their first sync again (bisync names its listings after the setting). Refusing storage: checksum compare, or a plain "size only" note; "Keep file details" left out. rclone's "xattrs not supported" line is a notice.

## [2026-12-29 22:45] - A selected file in "Copy / Move / Sync selection…" is transferred as a file

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `transfer_service.dart`, `transfer_options.dart`, `transfer_options_dialog.dart`, `file_actions.dart`, `tasks_panel.dart`, `sync_here_action.dart`, `selected_file_transfer_engine_test.dart` (new), `transfer_options_dialog_test.dart`

**Database/API Changes:** none

**Summary:** Since alpha.15 each selected file went to `sync/*` as a folder and failed. It now goes as its folder with filters that leave only that name (Sync runs as Copy). The "rclone cmd" tab shows commands made of the engine's paths.

## [2026-12-29 23:30] - Choose the rclone engine version (current, three earlier series, beta)

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `dev/rclone-versions.json` and `tool/engine_versions.py` (new), `engine_versions.dart`, `engine_version_source.dart`, `beta_engine.dart`, `engine_controller.dart`, `beta_engine_section.dart`, settings and home screens, headless, web UI and Assistant status, `server_links.dart`, `archive_service.dart`, `rclone_engine.dart`, their tests, the rclone bump and CI workflows, the guide (`engine-versions.md`, new) and the release note

**Database/API Changes:** `engine-beta/choice.json` gains `series`; Assistant status gains `engine`

**Summary:** Below 1.76.1 `OldEngineGuard`, in front of the engine, refuses two-way sync and whatever acts on a local link or on a folder that holds one. Of commands in rclone's words only reading ones run there; the look for links is limited to 30 s and ends at Stop; a scheduled two-way task waits and says why once. A program's hash is kept for one run of the app, for exactly that file (`program_hash.dart`). On Windows the guard also looks at links right below a drive, at `\\` in a path and past `\\\\?\\`; CI runs it there with junctions and rclone 1.75.2. The Android release job makes room on the runner's disk and gives Gradle 4 GB. A downloaded engine's bytes are checked against `program_sha256` before every start. Direct desktop downloads can run 1.75.2, 1.74.4 or 1.73.5, downloaded from downloads.rclone.org and checked against a SHA256 that is in the app, and go back to the current one when the chosen one does not work. Extracting is now off below 1.76.1. Links are recognised on older engines too: before 1.76, `operations/stat` without links says that a link is a file, not that there is nothing. `deliveredEngineSource()` is the seam for engines that are not downloaded (Android).

## [2026-12-29 21:25] - Android: the engine says its version without `-DEV`

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `release.yml`, `ci.yml`, `dev/android/build-rclone.ps1`, `tool/check_engine_version.py` and its test (new)

**Database/API Changes:** none (the engine's version, and so its User-Agent, lose `-DEV`)

**Summary:** The Android builds did not set `fs.Version`, so rclone called itself `v1.76.1-DEV`. They do now, and the release checks the engine inside every APK and the AAB.

## [2026-12-29 07:55] - Android: after a new Activity, the scanner gets its camera back and Back works

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `scan_from_desktop_sheet.dart`, `MainActivity.kt`, `scan_sheet_camera_test.dart`

**Database/API Changes:** none

**Summary:** Android replaces the Activity under a kept engine for changes the manifest does not handle (Bold text, for one). The app then goes from "detached" straight to "resumed", so the scanner, which restarts on "shown", kept a black preview; it now also looks on "resumed". Back left the app from the new Activity because Flutter says only once that it takes Back; `MainActivity` now passes that on.

## [2026-12-29 05:45] - QR scanner: the screen-turn listener no longer outlives its Activity (Android)

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `DisplayRotation.kt`, `MainActivity.kt`

**Database/API Changes:** none

**Summary:** With the engine kept across a new Activity, the old `DisplayListener` stayed registered and held the dead Activity (`setStreamHandler(null)` calls no `onCancel`). The stream is now built on the application context, registered once for each engine, and dropped when the engine is destroyed.

## [2026-12-29 03:10] - QR scanner: the camera opens again after the screen turns (Android)

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `app/lib/src/ui/scan_from_desktop_sheet.dart`, `app/lib/src/state/android_native.dart`, `DisplayRotation.kt` (new), `MainActivity.kt`, `app/test/scan_sheet_camera_test.dart`

**Database/API Changes:** Event channel `airclone/display_rotation` (Android)

**Summary:** `camera_android_camerax` 0.7.6+5 (the newest) reads the screen's rotation only when the motion sensor reports a change, which can be before the screen has turned; the preview then stays sideways or upside down until the sensor reports again (at once on a hand-held phone, not on an emulator or a device that lies still). The scanner now closes and opens its camera after a turn; scanned codes of a set stay. 1.4.2's scanner did not have this.

## [2026-12-29 03:00] - QR scanner: try again after a refused camera, no scan hint under an error

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `app/lib/src/ui/scan_from_desktop_sheet.dart`, `app/lib/src/state/android_native.dart`, `NativeChannel.kt`, `app/test/scan_sheet_camera_test.dart`, `dev/releases/v1.5.0.md`

**Database/API Changes:** `airclone/native` method `canAskForCamera` (Android)

**Summary:** After one refusal Android still asks, so the camera error offers Try again; refused for good, and on iPhone, it names Settings as before. "Point the camera..." no longer stands under a camera error.

## [2026-12-29 01:30] - The QR scanner is tested on the simulator and on macOS

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `app/integration_test/qr_scanner_test.dart` (new), `dev/macos/check-camera-app.sh` (new), `.github/workflows/ios-verify.yml`, `.github/workflows/macos-runner.yml`, `app/lib/src/ui/scan_from_desktop_sheet.dart`, `app/test/scan_sheet_camera_test.dart`, `dev/releases/v1.5.0.md`

**Database/API Changes:** None

**Summary:** CI runs pictures of exported QR codes through the scanner's own frame path on the native decoder, the screen without a camera, and a check of the built apps (camera only). The test found that the scanner's report of a large import did not scroll; it does now.

## [2026-12-28 23:20] - The weekly CI run uses GitHub's Mac

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `.github/workflows/ci.yml`, `tool/test_release_engine.py`, `dev/ci-triage-playbook.md`

**Database/API Changes:** None

**Summary:** The weekly `schedule` run of `ci.yml` asked for our Mac runner, which does not take that event and takes nothing else while such a job waits. The line now names the events that get it; the guard test fails when a workflow with another trigger does not; the triage playbook says what to do when Mac jobs stay queued.

## [2026-12-28 23:50] - Web UI: a move that would replace is refused

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `app/lib/src/state/transfer_service.dart`, `app/lib/src/state/leftovers.dart`, `app/test/write_safety_test.dart`, `docs/guide/web-ui.md`, `dev/releases/v1.5.0.md`

**Database/API Changes:** None

**Summary:** A move that sets the old file aside needs the list of what was set aside, which a browser does not keep, so a browser now fails such a move before anything is touched. It never started before: `LeftoverStore` read `dart:io`'s `pid` while being made. That number is now read at first use, which also ends the home screen's `pageerror: Error`.

## [2026-12-28 21:00] - --run-task no longer resyncs by itself

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `app/lib/src/headless/headless_runner.dart`, `app/lib/src/state/tasks_controller.dart` (`recordRun` can be awaited), `app/lib/src/ui/tasks_panel.dart`, `app/test/headless_first_run_test.dart`, `docs/guide/scheduling.md`, `wiki/features/feat-scheduling.md`, `dev/releases/v1.5.0.md`

**Database/API Changes:** None

**Summary:** `--run-task` refuses a two-way task without a baseline (exit 1, a line in its history) instead of running `--resync` at every call, with the winner saved in the task (path1 unless changed), as it had since v0.3.3; a repeated refusal replaces itself in the history; the schedule editor says so when the closed-app box is ticked.

## [2026-12-28 19:00] - A first two-way run is marked when it worked

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `app/lib/src/state/task_runner.dart`, `app/lib/src/state/jobs_controller.dart`, `app/lib/src/state/transfer_service.dart`, `app/lib/src/ui/tasks_panel.dart`, `app/test/baseline_run_test.dart`, `dev/releases/v1.5.0.md`

**Database/API Changes:** None

**Summary:** The watch that marks a two-way baseline made moved from the task row's widget to `startBaselineRun`: it no longer ends with the Tasks dialog, waits out a Stop that came too late (`JobsController.lookedInto`) and leaves a task alone whose folders changed meanwhile.

## [2026-12-28 17:00] - A task's run ends when its job row does

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `app/lib/src/state/scheduler_controller.dart`, `app/lib/src/state/jobs_controller.dart`, `app/lib/src/rclone/models/job.dart` (the unused `Job.settles` is gone), `app/test/run_end_test.dart`, `app/test/assistant_actions_test.dart`, `dev/releases/v1.5.0.md`

**Database/API Changes:** None

**Summary:** `recordRunOutcome` no longer asks the engine for `job/status`: it waits for the job row, so a two-way or dry run is not recorded, and `ended` not sent, while the row still says running (the assistant's activity log showed such a good run as failed); `JobsController.endOf` hands it the row as the attempt ended, so a Clear, Dismiss or Retry right after loses nothing; a test of `read_file` no longer counts bytes in socket buffers.

## [2026-12-28 19:00] - QR gzip: the pure Dart encoder for the browser only

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `app/lib/src/state/qr_gzip{,_io,_web}.dart` (new), `app/lib/src/state/offline_qr.dart`, `app/lib/src/ui/offline_qr_dialog.dart`, `app/test/web_ui_config_test.dart`, `docs/guide/config-and-devices.md`

**Database/API Changes:** None.

**Summary:** Review: the pure Dart gzip on every platform packed 8 % worse than zlib on long tokens, so a config that fit 39 QR codes in 1.4.2 was refused. Computers and phones compress with `dart:io` again, chosen by conditional import; only the browser takes the pure Dart encoder, which tries a 32 KB and a 1 KB window and keeps the shorter. The same case then takes 39 codes there too. The "too large" message now names Export File Config.

## [2026-12-28 17:30] - Web UI: a download's link is revoked; the QR gzip is tested for real

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `app/lib/src/state/browser_download{,_io,_web}.dart` (new), `app/lib/src/state/in_browser.dart`, `app/lib/src/state/offline_qr.dart`, `app/test/web_ui_config_test.dart`, `app/pubspec.yaml` and `.lock` (`web`, already in the lock, is now a direct dependency)

**Database/API Changes:** None.

**Summary:** Review of the export repair. `XFile.saveTo` never revokes its `blob:` link, so an exported config stayed readable through it until the tab closed: the download is now its own code, which removes the link element at once and revokes the link after 40 s, or at once if the click fails. The QR payload builders take their compressor as a seam, so a test sees which one they use, and gzip is now the pure Dart encoder on every platform.

## [2026-12-28 14:30] - Web UI: config export works, import is taken out

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `app/lib/src/state/in_browser.dart` (new), `app/lib/src/state/offline_qr.dart`, `app/lib/src/ui/config_export_dialog.dart`, `app/lib/src/ui/settings_screen.dart`, `app/lib/src/ui/commands/app_commands.dart`, `app/lib/src/ui/add_remote/provider_picker.dart`, `app/lib/src/ui/scan_from_desktop_sheet.dart`, `app/test/web_ui_config_test.dart` (new), `app/test/qr_camera_policy_test.dart`, `docs/guide/{config-and-devices,docker,web-ui}.md`, `dev/releases/v1.5.0.md`

**Database/API Changes:** None. No Web UI server, allowlist or content policy change.

**Summary:** Seen in the real Web UI: QR export threw (`_newZLibDeflateFilter`), file export threw (`_Namespace`), import could not read the picked file (content policy), Remove all failed without a word. Export now works (gzip in Dart, the file as a browser download); import, restore and Remove all, which need a backup on the host, are no longer offered there.

## [2026-12-28 14:00] - QR hint: no picture reading

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `app/lib/src/ui/scan_from_desktop_sheet.dart`, `app/lib/src/ui/config_import_dialog.dart` and `app/lib/src/state/remote_summary.dart` (comments), `app/test/qr_camera_policy_test.dart`, `docs/guide/platforms.md`

**Database/API Changes:** None

**Summary:** The dialog shown without a camera no longer offers reading a QR from a picture, which does not exist; it names the config file way, and says in the Web UI that neither file import nor QR export works there yet (a bug, not fixed here).

## [2026-12-28 13:30] - v1.5.0: version, texts

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `app/pubspec.yaml`, `packages/airclone_wire/lib/src/bridge/bridge_client.dart`, `packages/airclone_wire/lib/src/cli/runner.dart`, `dev/releases/v1.5.0.md` (new), `app/linux/packaging/com.gigaionllc.airclone.metainfo.xml`, `docs/store/store-release-notes.txt`, `docs/store/store-release-notes-ios.txt` (new), `docs/store/store-release-notes-mac.txt` (new), `docs/store/store-release-notes-windows.txt`, `docs/store/store-release-notes.md`, `docs/store/apple/listing-en-US.md`, `docs/store/apple/listing-ios-en-US.md`

**Database/API Changes:** None

**Summary:** Version 1.5.0+188 and wire 1.5.0, release note, MetaInfo release (date to be set on the release day), a What's new text per store and Apple review notes NEW IN 1.5.0 for Keep file details and the new QR scanner. Local only: nothing pushed or sent to a store.

## [2026-12-28 07:45] - Keep file details in the transfer dialog

**Agent:** DeepSeek V4.1 Flash 1214

**Files Modified:** `app/lib/src/state/transfer_options.dart`, `app/lib/src/state/transfer_defaults.dart` (new), `app/lib/src/ui/transfer_options_dialog.dart`, `app/lib/src/ui/tasks_panel.dart`, `app/test/{transfer_options_build_test,transfer_options_dialog_test,keep_file_details_engine_test,webui_param_guards_test}.dart`, `docs/guide/transferring.md`, `docs/guide/platforms.md`, `wiki/core/07-state-context.md`, `dev/archive-plans/keep-file-details-plan.md`

**Database/API Changes:** None

**Summary:** `TransferOptions.keepFileDetails` (default false; old JSON reads false) sends `Metadata: true` in RC `_config` only when on, for `sync/copy`, `sync/move`, `sync/sync` and `sync/bisync`; the command preview shows `--metadata`. The transfer dialog offers `Keep file details (metadata)` for every mode with plain-worded help naming rclone's `--metadata` and `Use this choice for new tasks`, which saves the present state to SharedPreferences only on confirm (Cancel saves nothing; editing a task shows its own value). The remembered default loads once at app start (never awaited or fatal); a new window opens at once and Run/Dry run send the shown box value, a late load may still update an untouched open box, and once Run, Dry run, Cancel or back is pressed nothing changes; the window closes with its result before the write starts, so a slow or failed write cannot lose the transfer; a late read never overwrites a choice already made; remembered-default writes are chained so the newest choice is written last and a failed write does not block the next. The engine-wide flag still works when off because no `_config` key is sent.

## [2026-12-28 06:30] - image_picker: an empty stand-in

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `packages/image_picker/` (new), `app/pubspec.yaml`, `app/pubspec.lock`, `app/test/image_picker_stub_test.dart` (new), `app/test/no_microphone_test.dart`, `app/android/app/src/main/AndroidManifest.xml`, `wiki/core/10-external-integrations.md`, the copies' READMEs

**Database/API Changes:** None

**Summary:** `flutter_zxing`'s `image_picker` import is served by an empty package through `dependency_overrides`, so no `image_picker_*` platform part ships and the iPhone app holds no photo library code; the Android photo-picker service removal is gone with its cause.

## [2026-12-28 05:20] - iPhone: no microphone code

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `packages/camera_avfoundation/` (new), `app/pubspec.yaml`, `app/pubspec.lock`, `app/test/no_microphone_test.dart` (new), `app/android/app/build.gradle.kts` (comment), `wiki/core/10-external-integrations.md`

**Database/API Changes:** None

**Summary:** A copy of `camera_avfoundation` 0.11.1 without audio capture or the microphone permission replaces the published plugin through `dependency_overrides`; a test scans the iOS plugins and the copied camera packages for microphone code. Not compiled: no Mac.

## [2026-12-28 04:15] - Web build without the scanner's ready-built files

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `app/tool/web_fonts.dart`, `app/lib/src/ui/mobile_action_sheets.dart`, `app/test/web_fonts_test.dart`, `app/test/qr_camera_policy_test.dart`

**Database/API Changes:** None

**Summary:** `web_fonts.dart fetch` removes `flutter_zxing`'s `.wasm` files from a web build and `check` refuses a copy that has them; the phone layout's "Import QR Config" goes through the same camera gate as the other ways in, so a narrow window on a computer or the Web UI no longer opens a scanner.

## [2026-12-28 03:30] - QR scanner: zxing-cpp instead of Google's ML Kit

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `app/pubspec.yaml`, `app/lib/src/ui/scan_from_desktop_sheet.dart`, `app/lib/src/ui/licenses.dart`, `app/assets/licenses/` (new), `app/android/app/src/main/AndroidManifest.xml`, `app/android/app/build.gradle.kts`, `packages/camera_desktop_macos/` (new), `app/test/`, `wiki/core/10-external-integrations.md`

**Database/API Changes:** None

**Summary:** The setup-QR scanner uses `flutter_zxing` 4.2.0 (zxing-cpp, built from source), so no ML Kit, Play services, Firebase or datatransport is in the Android build; macOS uses a trimmed, vendored `camera_desktop`. Not tried on a real phone or iPhone; the macOS part is not compiled.

## [2026-12-28 01:20] - v1.4.2: version, texts

**Agent:** DeepSeek V4.1 Flash 1214

**Files Modified:** `app/pubspec.yaml`, `packages/airclone_wire/lib/src/bridge/bridge_client.dart`, `packages/airclone_wire/lib/src/cli/runner.dart`, `dev/releases/v1.4.2.md` (new), `app/linux/packaging/com.gigaionllc.airclone.metainfo.xml`, `docs/store/store-release-notes.txt`, `docs/store/store-release-notes-windows.txt`, `docs/store/store-release-notes-mac.txt` (deleted), `docs/store/apple/listing-en-US.md`, `docs/store/apple/listing-ios-en-US.md`

**Database/API Changes:** None

**Summary:** Version 1.4.2+187 and wire 1.4.2. Short release note, MetaInfo release for 2026-12-28, store texts for the iCloud Apple ID, keyboard and refusal-message changes; Microsoft Store notes carry the news since 1.3.0; Apple review notes NEW IN 1.4.2; the Mac-only notes file is gone because the common text fits.

## [2026-12-27 23:57] - iCloud: review corrections

**Agent:** DeepSeek V4.1 Flash 1214

**Files Modified:** `app/lib/src/ui/add_remote/{fields,guided_steps,advanced_form}.dart`,
`app/lib/src/ui/add_remote_dialog.dart`, `app/lib/src/state/{reconnect,add_remote_controller}.dart`,
`app/test/{icloud_signin_test,guided_setup_steps_test}.dart`, `wiki/features/feat-add-a-cloud.md`

**Database/API Changes:** None

**Summary:** Secret hiding now wins over `email`/`user` names in any option; only the exact
`apple_id` option of a code sign-in backend (iCloud) may be shown, and passwords stay hidden even
with that name. Audited all rclone 1.76.1 providers' options: the only hiding difference from
v1.4.1 is `iclouddrive.apple_id`. Smart dashes and smart quotes are off for every single-line
field of the add/edit/sign-in forms, ordinary fields included. `isAppleSignInRefused` now requires
a code sign-in provider, so another cloud's "incorrect username or password" stays as it is.

## [2026-12-27 23:53] - iCloud: Apple ID normalisation, exact-typing fields, refusal message

## [2026-12-28 00:59] - MSIX: no headless application, no Store CLI alias

**Agent:** DeepSeek V4.1 Flash 1214

**Files Modified:**
- `app/lib/src/state/{reconnect,add_remote_controller}.dart`
- `app/lib/src/ui/add_remote/{fields,guided_steps,advanced_form}.dart`
- `app/lib/src/ui/{config_encryption_dialog,config_export_dialog,config_import_dialog,encrypt_remote_dialog,engine_gate,external_backup_dialogs,quick_connect_dialog,serve_panel}.dart`
- `app/test/{icloud_signin_test,quick_connect_ui_test,config_password_field_test}.dart`
- `docs/guide/troubleshooting.md`, `wiki/features/feat-add-a-cloud.md`

**Database/API Changes:** None

**Summary:** The Apple ID of an iCloud remote (detected by provider options, not name) is trimmed
on every outgoing path — add, edit, advanced and sign-in again, including the password retry — and
lower-cased when it holds an `@`; a phone number only loses surrounding spaces. Password, key and
token fields in the add/edit/sign-in dialogs, and the secret fields of the other dialogs that use
raw `TextField`s, turn off autocorrect, suggestions, smart dashes/quotes and start-up capitals also
while shown; mail/user fields turn off autocorrect and suggestions and the Apple ID gets the e-mail
keyboard. Passwords are never changed. rclone's known 403 refusal (`authSRPComplete: sign in
failed: incorrect username or password`) shows our own explanation instead of the redacted string
and returns add/edit to the Apple ID and password form with values kept; status-coded answers
(401/-20101, 400/-900007, 503) stay as they are with their code visible and secrets redacted.
Redaction itself is unchanged.

- `tool/msix_cli_alias.py`, `tool/test_msix_cli_alias.py`
- `.github/workflows/release.yml`, `.github/workflows/msix-alias.yml`
- `app/lib/src/assistant/client_snippets.dart`, `app/lib/src/ui/assistant_section.dart`, `app/test/assistant_snippets_test.dart`
- `docs/guide/command-line.md`, `docs/guide/platforms.md`, `docs/guide/ai-assistants.md`, `README.md`
- `docs/store/README.md`, `docs/store/store-release-notes-windows.txt`, `docs/store/windows/listing-en-US.md`
- `dev/windows-signing-and-store.md`

**Database/API Changes:** None

**Summary:** The Microsoft Store refused the 1.4.1 MSIX because `msix_cli_alias.py add` gave
`airclone-cli.exe` its own Application with `AppListEntry="none"` (a headless app). The alias
cannot be an extension of the main Application beside `airclone.exe`: one Extension has one
`Executable` and current Windows 11 refuses a second `windows.appExecutionAlias` Extension on one
Application (0x80080204). The Store package now keeps the single Application and its `airclone.exe`
alias; `airclone-cli.exe` remains in the payload without an alias. `msix_cli_alias.py check`
refuses any `AppListEntry="none"`, any second Application, any second alias Extension or alias to
another program, and a missing `airclone.exe` alias; `verify` keeps file-list parity with
`msix:create --store` and now also requires the same manifest. `msix-alias.yml` proves the manifest
and package, plain and packaged CLI output/exit/piping/--help and no visible window. Settings →
Assistant access on the Store build copies the full package path, with a note that a Store update
changes it; the guide and Store texts no longer promise an `airclone-cli.exe` command on PATH.

## [2026-12-27 22:32] - v1.4.1, build 186

**Agent:** Claude Code (Claude Opus 5.6)

**Files Modified:** `app/pubspec.yaml`

The final build. v1.4.1-rc1 was build 185. The owner asked for the release to every store; on the Mac App Store it takes the place of 1.3.0 if
that is still in review.

## [2026-12-27 20:46] - v1.4.1, build 185, instead of 1.4.0

**Agent:** Claude Code (Claude Opus 5.6)

**Files Modified:** `app/pubspec.yaml`, `dev/releases/v1.4.1.md` (was `v1.4.0.md`), the store texts and both Apple listings, the MetaInfo, the version in `packages/airclone_wire`

The owner stopped 1.4.0 before any store had it, so that the iCloud sign-in goes out with it. The tag v1.4.0 stays and was never published;
1.4.1 holds everything of it.

## [2026-12-27 20:45] - iCloud signs in again, and Settings → About shows the rclone version

**Agent:** DeepSeek V4.1 Flash 1214

**Files Modified:**
- `app/lib/src/state/reconnect.dart`
- `app/lib/src/state/add_remote_controller.dart`
- `app/lib/src/ui/add_remote/icloud_steps.dart` (new)
- `app/lib/src/ui/add_remote/sign_in_step.dart`, `app/lib/src/ui/add_remote/guided_steps.dart`, `app/lib/src/ui/add_remote_dialog.dart`
- `app/lib/src/rclone/rclone_version.dart`, `app/lib/src/ui/about_section.dart`
- tests `icloud_signin_test.dart` (new), `icloud_surfaces_test.dart` (new), `about_engine_version_test.dart` (new), `guided_setup_steps_test.dart`, `rclone_version_test.dart`
- `docs/guide/troubleshooting.md`, `docs/guide/getting-started.md`

**Database/API Changes:** None

**Summary:** iCloud Drive/Photos is recognised by its `trust_token` and `cookies` options as a
sign-in backend, so **Sign in again** appears wherever OAuth remotes have it — menus of every look,
phone sheets, failed folders and Test connection. Its flow runs rclone's `config/update` with
`nonInteractive`: the code screen accepts a code or `sms`, the phone picker shows phone numbers,
SMS codes and wrong/blank codes can be retried in place; a refused code (rclone's `HTTP error 4xx`
from the validation call) is named as such while a 5xx or timeout stays verbatim on the same
screen. An Apple password can be typed when the saved one is refused (and is saved in the rclone
config), and cancelling leaves the saved remote. Apple's ended-session messages (`trust token
expired, please reauth`, `421` with `Invalid global session`, `Missing X-APPLE-WEBAUTH-TOKEN`) lead
to that action; other backends are unchanged. Settings → About shows the running engine read-only on
every platform and store build, with `, built in` only when the engine really came with Airclone
(in-process library, Android APK engine or bundled desktop binary; never a named, downloaded or
beta engine or the Web UI), while computers keep their Engine section. The guide covers the
verification code and Apple's web-access setting.

## [2026-12-27 19:13] - v1.4.0, build 184

**Agent:** Claude Code (Claude Opus 5.6)

**Files Modified:** `app/pubspec.yaml`

The final version. The Mac App Store gets it when Apple is done with 1.3.0 there: `ship.yml` stops that job by itself, and
`gh run rerun <ship run> --failed` sends it later.

## [2026-12-27 14:50] - Building the Web UI and airclone-cli without internet

**Agent:** DeepSeek V4.1 Flash 1214

**Files Modified:** `app/tool/web_fonts.dart`, `app/test/web_fonts_test.dart`, `tool/build_cli.dart`, `wiki/core/04-directory-structure.md`

A source build without a network can now take the web fonts from a folder the packager names with `dart tool/web_fonts.dart fetch --from DIR`; every file is still checked against `web_fonts.sha256`, and a missing or different one is an error. Without `--from` the font step works exactly as before; the new tests cover a good folder, a missing file and a wrong checksum. `tool/build_cli.dart` now tries `dart pub get --offline` first and only falls back to the network, so `airclone-cli` builds from cached packages without internet. The build section of the directory wiki lists the three inputs an offline source build needs, where each comes from and the order of steps.

## [2026-12-27 14:16] - v1.4.0-rc4, build 183

**Agent:** Claude Code (Claude Opus 5.6)

**Files Modified:** `dev/releases/v1.4.0-rc4.md` (new), `app/pubspec.yaml`

The text for rc4: the pictures in the MetaInfo and the build with newer compilers. The app itself works as in rc3.

## [2026-12-27 12:05] - Workflows: no Flutter cache on our own Mac

**Agent:** Claude Code (Claude Opus 5.6)

**Files Modified:** the workflows in `.github/workflows/` with a job that can run on our own Mac

Saving the Flutter cache from our own Mac hung until the job ran out of time, twice on one day (release.yml, macos-runner.yml), after all
checks had passed. The cache is now used only on GitHub's own machines (`runner.environment`).

## [2026-12-27 11:15] - Pictures for software centres

**Agent:** Claude Code (Claude Opus 5.6)

**Files Modified:** `docs/screenshots/flathub/` (new), `app/linux/packaging/com.gigaionllc.airclone.metainfo.xml`, `app/test/linux_metainfo_test.dart`

Five pictures of the 1.4.0-rc3 Flatpak in Windows Style (2000x1400, for scale 2), with invented files. The MetaInfo names them by commit, so that commit
must stay in the history: merge this branch with a merge commit, never squashed.

## [2026-12-27 10:35] - Linux: warnings in outside plugins stop no build

**Agent:** Claude Code (Claude Opus 5.6)

**Files Modified:** `app/linux/CMakeLists.txt`

Every plugin was built with `-Werror`, and clang 22 has a new warning for the json.hpp of `flutter_secure_storage_linux`. Now a warning in a
plugin is shown and stops nothing; our own runner keeps `-Werror`. Built with clang 22 in the freedesktop 26.08 SDK: runs.

## [2026-12-27 09:10] - Flatpak: the real disk size for "Computer"

**Agent:** DeepSeek V4.1 Flash 1214

**Files Modified:**
- `app/lib/src/state/flatpak_disk.dart` (new)
- `app/lib/src/state/remote_about.dart`
- `app/test/flatpak_disk_test.dart` (new)
- `wiki/core/07-state-context.md`, `wiki/core/14-performance-standards.md`
- `dev/logs/agent-changelog.md`

**Database/API Changes:** None

**Summary:** Inside a Flatpak the local root `/` is the sandbox's own tmpfs, so "Computer"
showed the sandbox size (~7.5 GB) instead of the disk. A pure helper now picks the path
`operations/about` asks about: `/run/host/etc` (host root, right also with a separate `/home`)
when `[Context] filesystems=` grants `host`, every other disk unchanged, and no bar (never
asked) in a Flatpak with only some folders. Outside a Flatpak nothing changes.

## [2026-12-27 07:55] - v1.4.0-rc3, build 182

**Agent:** Claude Code (Claude Opus 5.6)

**Files Modified:** `dev/releases/v1.4.0-rc3.md` (new), `dev/releases/v1.4.0.md`, `app/pubspec.yaml`, `packages/airclone_wire/pubspec.lock` (new), `packages/airclone_wire/.gitignore`

The texts for rc3 and the same news in those of 1.4.0. `airclone-cli` is a program, not a library, so its `pubspec.lock` is in the repo now:
a build without internet needs to know the exact versions.

## [2026-12-27 07:30] - Assistant review fixes: dry run, own files, rcd environment, console filter

**Agent:** DeepSeek V4.1 Flash 1214

**Files Modified:**
- `app/lib/src/state/remote_reach.dart` (new)
- `app/lib/src/assistant/gate.dart`
- `app/lib/src/assistant/protected_paths.dart` (new)
- `app/lib/src/assistant/core.dart`
- `app/lib/src/assistant/look_actions.dart`
- `app/lib/src/assistant/read_action.dart`
- `app/lib/src/assistant/window_actions.dart`
- `app/lib/src/assistant/change_actions.dart`
- `app/lib/src/assistant/delete_action.dart`
- `packages/airclone_rc/lib/src/http_rclone_client.dart`
- `packages/airclone_wire/lib/src/cli/parse.dart`
- `packages/airclone_wire/lib/src/cli/runner.dart`
- `docs/guide/ai-assistants.md`, `docs/guide/command-line.md`
- tests `assistant_dryrun_engine_test.dart`, `assistant_dryrun_rules_test.dart` (new), `assistant_own_files_test.dart` (new), `assistant_core_test.dart`, `start_command_env_test.dart`, `settings_test.dart`, `console_test.dart`

Dry run only now follows alias, union, combine, chunker, compress, hasher, crypt, `:local:` and
chains of them to every disk folder and cloud place behind a change; a crypt compares its whole
backing folder, and an unreadable remote is dry beside any dry place. Assistants no longer see or
change Airclone's app-support folder, its config backups, the engine's config file, other rclone
config files Airclone knows, or a folder holding one; saved tasks made by the user stay as they
are. The rcd child no longer inherits any `RCLONE_RC_*` from its parent, while `RCLONE_CONFIG` and
other variables stay. The mcp allow prompt shows the path with control signs as marks, console
output passes only colours, cursor moves and line erasing of rclone's progress, and the guide says
what search and transfers actually do. A review round makes the reach of each call fresh while
protected paths stay kept per engine, follows unknown remotes that have a `remote` setting like an
alias, treats an unknown `upstreams` setting or an unknown dry grant as unknown, and keeps the clean
disk path when real-path lookup fails.

## [2026-12-27 06:30] - Linux: the listing for software centres, and the window title

**Agent:** Claude Code (Claude Opus 5.6)

**Files Modified:** `com.gigaionllc.airclone.metainfo.xml`, `my_application.cc`, `linux_metainfo_test.dart` (new), `dev/store-release-playbook.md`

The MetaInfo stood at 0.8.1. It now has the final releases from 1.0.0 on, a summary of 28 characters, brand colours and texts that fit
1.4.0. The window is called "Airclone" instead of "airclone". A test keeps the newest release there equal to the version of the app;
the date of 1.4.0 has to be set to the day of the release. Screenshots are still missing: they have to be taken on Linux.

## [2026-12-27 07:14] - 1.4.0 review fixes: Web UI copyurl, disk links, archive sizes

**Agent:** DeepSeek V4.1 Flash 1214 (DeepSeek V4.1 Flash 1214)

**Files Modified:**
- `app/lib/src/webui/webui_copy_url.dart` (new)
- `app/lib/src/webui/webui_param_guards.dart`
- `app/lib/src/webui/webui_server.dart`
- `app/lib/src/state/server_links.dart`
- `app/lib/src/state/follows_links.dart` (new)
- `app/lib/src/state/transfer_service.dart`
- `app/lib/src/state/file_ops.dart`
- `app/lib/src/assistant/host.dart`
- `app/lib/src/state/archive_inventory.dart`
- `app/test/webui_copy_url_test.dart` (new)
- `app/test/webui_server_test.dart`
- `app/test/follows_links_test.dart` (new)
- `app/test/links_behind_remote_test.dart`
- `app/test/archive_inventory_test.dart`

**Database/API Changes:** None

**Summary:** The Web UI server now fetches an `operations/copyurl` link itself, checks every redirect hop (at most 10, http/https, no https-to-http) for a public resolved address, connects only to the checked address with TLS verified against the host name, and passes Content-Disposition, Content-Length and Last-Modified through to the engine from a one-time loopback URL with a 32-byte random token. The session lives on for an async job answer until the body is served completely or fails, times out before a read, or the Web UI stops, then closes its listener, client and open-set entry. autoFilename keeps the final URL's last path segment, and the desktop app is unchanged. Move and rename check disk paths, `local` remotes and aliases behind them for folder links only when the engine's flags or environment may follow links, through the shared `follows_links.dart` check also used by the assistant host; where that cannot be known (the Web UI browser or an engine Airclone did not start) they keep looking. They refuse and change nothing, while a single rename still takes its links along and behavior without the flag is unchanged and makes no link-scan listings. An archive entry whose declared size is numeric but too large (or overflows) is refused as not enough free space, while an unreadable listing line stays unreadable and is not refused.

## [2026-12-26 21:30] - Phone apps without the desktop-only part, and plain words about AI

**Agent:** Claude Code (Claude Opus 5.6)

**Files Modified:** `tool/release_mobile.py` and its test (new), `release.yml`, `ci.yml`, `host.dart`, `cli_info.dart`, `assistant_section.dart`,
the guide, `README.md`, `docs/store/store-release-notes-windows.txt`, the notes of 1.4.0, `dev/store-release-playbook.md`

The command line and Assistant access were never shown on phones and TVs. Now the last two words of them are out of the compiled apps too,
and every build of the Android and iPhone apps is checked for them. All texts say that Airclone has no AI of its own and only lets an AI
program of the user work with it. Texts for phones do not name it, also not as missing; the playbook has the rule and the answers for stores.

## [2026-12-26 20:10] - Homebrew

**Agent:** Claude Code (Claude Opus 5.6)

**Files Modified:** `README.md`, `docs/guide/installing.md`, `docs/guide/getting-started.md`, `website/index.html`,
`website/style.css`, `website/pages/downloads.json`, `website/pages/corrections.json`, `website/README.md`, `dev/store-release-playbook.md`

Airclone can be installed on a Mac with `brew install --cask gigaionllc/tap/airclone`. The list is its own project,
GigaionLLC/homebrew-tap: every six hours its workflow takes the newest final release, installs and starts it on a GitHub Mac, and only
then puts it in. Nothing has to be done for it at a release. From 1.4.0 the cask can also link `airclone-cli`. The readme
said macOS 10.15, the guide 12; the engine needs 12.

The site takes the guide from the newest release, so `corrections.json` adds the section to the texts of 1.3.0 until 1.3.1 is out.
The playbook says where a new way to install has to be named.
On the home page the button of the Linux bar covered the word "Flatpak" in windows about 1280 wide; it has room now.

## [2026-12-26 19:55] - Dry run only per place for assistants

**Agent:** DeepSeek V4.1 Flash 1214

**Files Modified:**
- `app/lib/src/assistant/settings.dart`
- `app/lib/src/assistant/gate.dart`
- `app/lib/src/assistant/core.dart`
- `app/lib/src/assistant/change_actions.dart`
- `app/lib/src/assistant/delete_action.dart`
- `app/lib/src/assistant/task_actions.dart`
- `app/lib/src/assistant/look_actions.dart`
- `app/lib/src/assistant/window_actions.dart`
- `app/lib/src/assistant/activity_log.dart`
- `app/lib/src/assistant/errors.dart`
- `app/lib/src/state/transfer_service.dart`
- `app/lib/src/state/assistant_settings_provider.dart`
- `app/lib/src/ui/assistant_section.dart`
- `app/lib/src/ui/assistant_audit_view.dart`
- `packages/airclone_wire/lib/src/mcp/tool_catalog.dart`
- `packages/airclone_wire/lib/src/cli/text_format.dart`
- `packages/airclone_wire/lib/src/exit_codes.dart`
- `docs/guide/ai-assistants.md`
- `dev/releases/v1.4.0.md`
- `app/test/assistant_core_test.dart`
- `app/test/assistant_change_test.dart`
- `app/test/assistant_audit_view_test.dart`
- `app/test/assistant_section_widget_test.dart`
- `app/test/assistant_page_shots_test.dart`
- `app/test/assistant_dryrun_engine_test.dart` (new)
- `app/test/assistant_dryrun_page_test.dart` (new)
- `app/test/transfer_may_not_start_test.dart` (new)
- `app/test/assistant_rig.dart`
- `app/test/assistant_page_rig.dart`
- `packages/airclone_wire/test/mcp_catalog_test.dart`
- `packages/airclone_wire/test/mcp_test.dart`
- `packages/airclone_wire/test/settings_test.dart`

**Database/API Changes:** `assistant.json` grants gain optional `dryRunOnly` (missing = false); `places` rows and `mcp status` show it; dry results carry `dryRun: true` and a note.

**Summary:** Added `PlaceGrant.dryRunOnly` for assistant places: one gate rule makes a call dry when any ticked dry-run-only grant covers a changed place, plans without a question, forces rclone dry run for saved tasks, re-reads the tick for waiting transfers, marks the audit list, and adds the Settings tick and CLI status. Review corrections: waiting transfers throw `MayNotStart` so `_mayStart` marks only its own job with the reason; alias/disk overlap is resolved with `SamePlace.diskPath` on both targets and dry grants only when dry grants exist, with name fallback.

## [2026-12-26 19:30] - `airclone-cli console`: rclone commands in the terminal

**Agent:** DeepSeek V4.1 Flash 1214

**Files Modified:**
- `packages/airclone_ipc/lib/src/frames.dart`, `posix.dart`, `windows.dart`
- `packages/airclone_rc/lib/src/rclone_command.dart` (new), `http_rclone_client.dart`, `airclone_rc.dart`
- `packages/airclone_wire/lib/src/cli/parse.dart`, `runner.dart`, `terminal.dart`, `help.dart`, `text_format.dart`, `exit_codes.dart`, `bridge/bridge_client.dart`
- `app/lib/src/assistant/console_action.dart` (new), `core.dart`, `gate.dart`, `commands.dart`, `settings.dart`, `errors.dart`, `host.dart`, `bridge_server.dart`, `look_actions.dart`
- `app/lib/src/state/assistant_settings_provider.dart`, `app/lib/src/ui/assistant_section.dart`, `assistant_audit_view.dart`, `app/lib/src/ui/app.dart`
- `app/linux/runner/main.cc`, `app/macos/Runner/AppDelegate.swift`
- tests in `app/test/`, `packages/airclone_{ipc,rc,wire}/test/`
- `docs/guide/command-line.md`, `console.md`, `ai-assistants.md`, `platforms.md`, `dev/releases/v1.4.0.md`, this changelog

**Database/API Changes:** Bridge app->client `output` frame (max 64 KiB base64); console call args bounded in BridgeLimits; `assistant.json` gains `consoleEnabled` (missing = off).

**Summary:** `airclone-cli console` runs rclone commands through the terminal console switch: app-side checks from the parsed words, no questions, the engine's own rclone program spawned by the app with its config and password (environment only), binary stdout and redacted stderr as output frames with back pressure, rclone exit codes, job rows with Stop, at most four at once, and every call logged. Not offered to assistants.

## [2026-12-26 18:55] - A finished job's answer is let go after big folders

**Agent:** DeepSeek V4.1 Flash 1214

**Files Modified:**
- `packages/airclone_rc/lib/src/job_expiry_sweep.dart` (new)
- `packages/airclone_rc/lib/src/http_rclone_client.dart`
- `packages/airclone_rc/lib/src/ffi_rclone_client.dart`
- `packages/airclone_rc/lib/airclone_rc.dart`
- `packages/airclone_rc/test/job_expiry_sweep_test.dart` (new)
- `packages/airclone_rc/test/job_expiry_sweep_rcd_integration_test.dart` (new)
- `app/lib/src/state/webui_activity.dart` (new)
- `app/lib/src/state/engine_controller.dart`
- `app/lib/src/webui/webui_controller.dart`
- `app/lib/src/webui/webui_runner.dart`
- `app/lib/src/assistant/gate.dart`
- `app/lib/src/ui/assistant_section.dart`
- `app/test/assistant_section_widget_test.dart`
- `dev/releases/v1.4.0.md`
- `dev/logs/agent-changelog.md`

**Database/API Changes:** None

**Summary:** Added `RcJobExpirySweep` for both RC engines. The HTTP `rcd` engine keeps its normal 24h value and, after 32 MiB of answers received, lowers `JobExpireDuration` to 30s for 45s then restores 24h; one sweep at a time, restore retried while the engine lives, all timers cancelled on dispose/exit. A sweep waits while an `_async` job has not been seen finished/gone by `job/status` or stopped, waits for the next answer after that, and puts the normal value back (up to 2s) before a new `_async` call during a sweep. `MountController.refreshCache`'s `vfs/refresh` is the one fire-and-forget caller; only those jobs are cleared through `job/list` runningIds. Sweeps are off while the Web UI is on (`webUiOnProvider`, both the Settings server and `--webui` host). librclone's normal default is already 1m0s, so its instance is disabled and its value untouched. Fake-clock tests and live-rclone rcd tests cover the rules. Also applied the review corrections (`gate.dart` helper comment, restored the terminal-switch warning in `assistant_section.dart`) and merged `feat/1.4.0`.

## [2026-12-26 16:30] - Guide matched to the merged 1.4.0 code

**Agent:** DeepSeek V4.1 Flash 1214

**Files Modified:**
- `docs/guide/command-line.md`
- `docs/guide/ai-assistants.md`
- `docs/guide/platforms.md`
- `dev/logs/agent-changelog.md`

**Database/API Changes:** None

**Summary:** Corrected the command-line and AI-assistant guides for feat/1.4.0: Microsoft Store `airclone-cli.exe`, AppImage/Flatpak/Mac start and command handover, copy/move/task run waiting by default with `--no-wait`, all pages for `ls`/`find` with `--limit`, `--timeout` for the whole command, exit 130, 600 terminal and 60 assistant calls a minute, the five-minute pause after two questions without a yes, and the link/shortcut and same-user limits.

## [2026-12-26 18:35] - Undo can be reached with the remote of a TV

**Agent:** Claude Code (Claude Opus 5.6)

**Files Modified:** `home_screen.dart`, `browser_pane.dart`, `app/test/file_undo_ui_test.dart`, `docs/guide/browsing.md`, `dev/releases/v1.3.1.md`

The check of v1.3.1-rc3 on an Android TV emulator showed that no key of the remote gets to the button in the message
after a rename. On a TV the message now has no button and says which menu holds Undo. The earlier Airclone look had it in
no menu a remote can open; it is now in `Tools` and `More` there, on every device, while there is something to undo.

## [2026-12-26 14:30] - A link behind an alias or a crypt is deleted, not what it leads to

**Agent:** Claude Code (Claude Opus 5.6)

**Files Modified:** `server_links.dart`, `file_ops.dart`, `transfer_service.dart`, `app/test/links_behind_remote_test.dart`

**Database/API Changes:** None

**Summary:** A remote that leads to a disk with `copy_links` on followed links when a folder was deleted for good, and emptied what they lead to. The delete now follows none: one more call (`operations/rmdir`) for a remote on a disk, none for a cloud. A move or rename that would go into such a link is refused, as on SFTP.

## [2026-12-26 14:15] - Guide for the command line and AI assistants

**Agent:** DeepSeek V4.1 Flash 1214

**Files Modified:**
- `docs/guide/command-line.md` (new)
- `docs/guide/ai-assistants.md` (new)
- `docs/guide/platforms.md`
- `docs/guide/README.md`
- `docs/guide/console.md`
- `docs/guide/installing.md`
- `docs/guide/config-and-devices.md`
- `docs/guide/getting-started.md`
- `docs/guide/troubleshooting.md`
- `README.md`
- `dev/releases/v1.4.0.md` (new)

**Database/API Changes:** None

**Summary:** Added user-guide pages for `airclone-cli` and AI assistants, two rows and missing-feature reasons in the platform checklist, links from the guide and README, and a draft v1.4.0 release note. Command-line and assistant behaviour was tried on Linux with a build of `airclone-cli`, a home and config of its own, and a bridge speaking the app's protocol.

## [2026-12-26 13:00] - Unpack over the other spelling of a name, and appended tars

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** Archive inventory and service, their tests, the browsing guide.

**Database/API Changes:** None

**Summary:** An accent spelled another way than in a present file no longer refuses unpacking, and a tar that names a file twice is unpacked, the last one staying.

## [2026-12-26 12:30] - Find what tests leave behind

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `tool/check_test_leftovers.py`, `tool/test_check_test_leftovers.py`, `app/test/quick_connections_test.dart`, `.github/workflows/ci.yml`

**Database/API Changes:** None

**Summary:** A tool runs tests with empty home, config and temp folders and lists what is left; the Quick Connect tests clean up now, and one thumbnail test still leaves a folder, so CI does not run the tool over the suite yet.

## [2026-12-26] - Show folder sizes in the file list

**Agent:** Codex (GPT-6), finished by Claude Sonnet 5.6

**Files Modified:** The classic, Windows, macOS, Linux and TV file lists and
menus, Appearance settings, folder size state and its local worker, and the
browser and platform guides.

**Database/API Changes:** New saved Appearance preference; folder sizes are kept
only in memory.

**Summary:** Calculate one folder or the folders in a view, with Stop. Eligible
local folders on desktop can be counted one at a time off the UI isolate. The
list keeps its place as numbers arrive and uses them the next time it is sorted.

## [2026-12-26] - Undo file renames and ordinary moves

**Agent:** Codex (GPT-6)

**Files Modified:** File operation and transfer state, browser command menus and
keyboard handling, rclone file metadata, and the browser and transfer guides.

**Database/API Changes:** None.

**Summary:** The file browser remembers verified renames and ordinary moves in
memory. Undo checks each item and its old name, uses the usual move protection,
then reports where the item ended up.

## [2026-12-26 10:40] - Never refuse or slow down for what was not seen

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** Archive extraction and inventory, the replacement check, the Replace question, the transfer service, their tests, and the guide.

**Database/API Changes:** None

**Summary:** Only archives that are quick to list are checked first, a folder is compared one level deep while the question is up, two spellings of an accent no longer block replacing a folder, and a look that fails or takes too long stops nothing.

## [2026-12-26 10:20] - Mark hidden signs in names everywhere and test for it

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** Views in `app/lib/src/ui/`, `app/lib/src/state/display_name.dart`, `app/test/display_name_source_test.dart`

**Database/API Changes:** None

**Summary:** Names in notices, titles, tooltips, lists and messages are shown through the shared function, and a test reads the view sources for places that skip it.

## [2026-12-26 09:50] - Tie each security promise to a test

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `wiki/core/15-security.md`, `tool/check-docs.py`

**Database/API Changes:** None

**Summary:** The security page lists each protection with its test, and the docs check fails when a named test or test file is gone.

## [2026-12-26 09:30] - Unpack ordinary tarballs again and test hostile archives with the engine

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `app/lib/src/state/archive_inventory.dart`, `app/test/archive_inventory_test.dart`, `app/test/write_safety_test.dart`

**Database/API Changes:** None

**Summary:** A tarball whose names start with `./` was refused and is unpacked again; climbing, absolute, through-a-link, lying and oversized archives now have tests with the real engine.

## [2026-12-26 09:10] - Test the update request and redirected downloads

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** `app/test/update_request_test.dart`, `app/test/update_controller_test.dart`

**Database/API Changes:** None

**Summary:** Tests hold the update check to a plain release request and hold a download redirected to another host to the signature and hash checks.

## [2026-12-26 08:45] - Check archives before opening the destination

**Agent:** Codex (GPT-6)

**Files Modified:** Archive inventory and extraction service, archive regression tests, and browsing docs.

**Database/API Changes:** None

**Summary:** Airclone checks names and the reported free space before unpacking, limits the amount rclone may write, and says what stayed when unpacking stopped.

## [2026-12-26 08:43] - Keep both when accents are written in different ways

**Agent:** Codex (GPT-6)

**Files Modified:** Name conflict checks, rename, paste, archive preflight, regression tests, and the macOS test workflow.

**Database/API Changes:** None

**Summary:** File operations compare the canonical forms of names before writing and keep the original forms for paths. A conflicting paste offers Keep both, a conflicting rename is refused, and an archive with conflicting names is left packed.

## [2026-12-26 08:40] - Check the agreed destination again before replacing

**Agent:** Codex (GPT-6)

**Files Modified:** Replacement check, paste and archive dispatch, regression tests, and the transfer guide.

**Database/API Changes:** None

**Summary:** Replace records the old destination before asking and checks it again before the write. A changed, missing, or unreadable destination is refused, with a message to open the folder and try again.

## [2026-12-26 08:32] - Check file operations with replayable random trees

**Agent:** Codex (GPT-6)

**Files Modified:** `app/test/write_safety_test.dart`.

**Database/API Changes:** None

**Summary:** One hundred small cases exercise copy, move, rename, delete, and folder creation through the app services. The test checks the original bytes after each operation, including interrupted transfers. Replay it with the printed `AIRCLONE_SAFETY_SEED`.

## [2026-12-26 08:25] - Make hidden signs in names visible

**Agent:** Codex (GPT-6)

**Files Modified:** Shared display formatter, file and remote views, breadcrumbs, tabs, dialogs, notices, transfers, and browsing docs.

**Database/API Changes:** None

**Plan:** [1.3.1-rc3 safety](../plans/safety-rc3.md)

**Summary:** Names show a visible mark for hidden controls. Ordinary script and emoji joiners keep their shaping, and file operations and copied paths use the original name.

## [2026-12-26 05:40] - Links move again with rclone 1.76.1, and are not replaced unasked

**Agent:** Claude Code (Claude Opus 5.6)

**Files Modified:** new `app/lib/src/state/disk_links.dart`; `transfer_service.dart`, `file_ops.dart`, `set_aside.dart` and `archive_service.dart` next to it; `copy_links_test.dart`, `write_safety_test.dart`; the transfer guide and the file browser page.

**Summary:** Since its security fixes in 1.76.1, rclone says of a link on a disk that there is nothing. Moving a link, and renaming one that leads to a file or nowhere, was refused, with a wrong reason. A file sent to the name of a link that the app had not shown replaced that link without a question. What the link leads to was never touched. Links are now moved and renamed as links, by a rename or not at all, and a link in the way counts as taken. The test that ends the engine in the middle of a move now waits for the middle and not for a time.

## [2026-12-26 09:00] - A wrong config password is asked for again

**Agent:** Claude Code (Claude Opus 5.6)

**Files Modified:** `engine_controller.dart`, `engine_gate.dart`, `librclone_ffi_io.dart`, `troubleshooting.md`; `wrong_config_password_test.dart` (new), `engine_gate_card_test.dart`, `librclone_integration_test.dart`.

**Summary:** rclone starts with any config password and only fails when it reads the config, so a wrong one counted as right: the card went away, the lists failed, and the password was kept if that was on. Now the config is read before the engine counts as ready, and the card says "Wrong password, try again" with an empty field. The in-process engine never saw the password at all and waited for one on a terminal; it now gets it by `config/unlock`, not through the environment, never asks, and drops the key before a config without a password. Tested with rclone 1.73.5 and 1.76.1 and with the real library.

## [2026-12-26 08:30] - No list says "no clouds" before that is known

**Agent:** Claude Code (Claude Opus 5.6)

**Files Modified:** `engine_controller.dart`, `remotes_provider.dart`, the side bars and start pages of every style, the television page, Settings and the pane's first-run page; `engine_gate_card_test.dart`.

**Summary:** With a locked config, or without an engine, the classic side bar, the phone and TV list and the Linux page said that there are no clouds, and Settings counted 0. Now every list says "Unlock your config to see your clouds" or "Your clouds show here once the engine runs", and nothing while the engine starts. "Connect your first remote" no longer shows for a moment after unlocking. Tested in every phase, style and form.

## [2026-12-26] - Startup review: first frame, commands, card and hints

**Agent:** Claude (Opus 5.6)

**Files Modified:** Home screen, engine gate, television and phone shells, command rules, engine
controller, startup probe memory, startup listing, window tabs, tab restoring, startup trace and lab
scripts, and their tests.

**Summary:** The window is arranged before the first frame is drawn, so the saved folder is in it in
every style instead of an empty pane. The classic layout and the phone start on Home again. Commands
that only touch the window work before the engine, and the others say why they wait. The card for the
password leaves the tabs, the status bar and the keyboard free, and on a television it is part of the
page. Remembered answers of rclone are dropped when the engine does not start with them. Folders are
read 32 entries at a time. Tabs are kept again while the list of clouds fails.

## [2026-12-26] - Paint the native home pane on the first frame

**Agent:** Codex (GPT-6)

**Files Modified:** Layout session and native content widgets, status rows,
and startup regression tests.

**Summary:** Shows the browsing surface on the first frame before the layout
session is installed. Keeps ordinary startup status quiet until it runs long.

## [2026-12-26] - Prepare the first frame concurrently

**Agent:** Codex (GPT-6)

**Files Modified:** The app entry point.

**Summary:** Prepared layout, scale, device paths and backdrop concurrently
after settings recovery. Native media setup now runs after the first frame
is built.

## [2026-12-26] - Open the browser before rclone is ready

**Agent:** Codex (GPT-6)

**Files Modified:** Browse state and startup listing reader, shell and
command surfaces, restoration preferences and startup widget coverage.

**Summary:** Shows device folders while rclone starts, defers cloud identities
and engine-dependent commands, and keeps the gate for user actions.

## [2026-12-26] - Faster rclone startup probes

**Agent:** Codex (GPT-6)

**Files Modified:** Engine discovery, startup probe memory, RC readiness
polling, and probe regression tests.

**Summary:** Parallelized version probes, reused validated startup hints and
checked RC readiness sooner after spawn.

## [2026-12-26] - Airclone startup baseline

**Agent:** Codex (GPT-6)

**Files Modified:** Startup trace points in the app and rclone package, plus the
[headless lab](../headless-lab.md).

**Summary:** Added opt-in debug and profile startup milestones and a repeatable
Linux cold-launch and restart benchmark.

## [2026-12-25 18:50] - Quick Connect: no stray error when a server hangs up

**Agent:** Claude Code (Claude Opus 5.6)

**Files Modified:** `app/lib/src/state/quick/server_check.dart` and its test.

**Summary:** A server that closed the connection while Airclone was still sending left an error that nobody caught, next to the one that was shown. Found through a check of the pull request that failed now and then. 750 of 3,000 cut connections did it before, none do now, and a test keeps it so.

## [2026-12-25 18:28] - Google Play tablet pictures of 1.3.1

**Agent:** Claude Code (Claude Sonnet 5.6)

**Files Modified:** [Tablet capture script](../store/play/shots.sh) and its notes, tablet pictures 01, 02, 03, 05 and 06 of both sizes, and the Play picture manifest.

**Summary:** Ran the script on the emulator and fixed what the runs showed: adb reading the scene list, a dropped `adb root`, the Wi-Fi and doubled status icons, the side-bar scroll, the active Split pane, the folder labels, the notification prompt and the transfer timing. The 7-inch density is 180, which matches the earlier pictures.

## [2026-12-25 17:40] - Google Play tablet capture script

**Agent:** Codex

**Files Modified:** [Tablet capture tooling](../store/play/README.md), the emulator check harness, and the Play picture manifest.

**Summary:** Added independently sized tablet captures and the existing Play captions. The capture job reuses the emulator harness and loads invented connections and scene preferences into the installed release APK on a disposable AVD.

## [2026-12-25 17:25] - 1.3.1 screenshot review fixes

**Agent:** Codex

**Files Modified:** Headless lab Dockerfile, browser composite script, guide and website images, and [capture notes](../headless-lab.md)

**Summary:** Made the fontconfig aliases readable in restrictive checkouts so Windows Style filenames match the original line breaks. Regenerated the guide pictures and their website copies, and refined both browser composites with rounded phone screens, even bezels, and the example LAN address.

## [2026-12-25 17:14] - 1.3.1 screenshot refresh

**Agent:** Codex

**Files Modified:** Headless lab and browser capture tools, guide PNGs, website WebPs, and [capture notes](../headless-lab.md)

**Summary:** Captured the 1.3.1 layouts with collapsed navigation groups, refreshed the desktop Web UI and browser-and-phone pictures from the demo kit, and scripted the home-page WebP crops. The [1.3.1 plan](../plans/screenshots-1.3.1.md) also tracks the separate Windows capture workflow.

## [2026-12-25 11:50] - Android emulator scripts: local APK and 1.3.1 layout compatibility

**Agent:** OpenCode (DeepSeek V4.1 Flash 1214)
**Files Modified:**
- `dev/android/emulator-check.sh`, `emulator-soak.sh`, `tv-dpad-probe.sh`, `emulator-vm-run.sh`
- `dev/android-emulator.md`, `dev/logs/agent-changelog.md`
**Database/API Changes:** None
**Summary:** The check, soak and TV probe scripts accept a local APK with `--apk FILE --apk-sha256 HEX` (both required; the file is hashed before an emulator starts and a mismatch exits 2) and otherwise keep using the published release checked against `SHA256SUMS`. Local APKs uninstall the existing app first on the test AVD (a hand-started build may use another signing key), the wrapper hashes and copies the APK to the VM and passes the options through, and every summary records the APK path/hash plus the installed `versionName`/`versionCode` from `dumpsys package`. The scripts were checked against the `release/v1.3.1` `app/lib` diff: home detection and Settings/TV focus now tolerate the closed `From Explorer`/`This PC` sections, the renamed restore-tabs row and the new open-folder Settings row, while still working on 1.3.0; `dev/android-emulator.md` lists each dependency.

## [2026-12-25 06:40] - 1.3.1: the side bar at first start, remembered rows, and the release texts

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/pubspec.yaml`, `app/lib/src/state/side_tree_memory.dart` (new), `layout_options.dart`, `cloud_folders.dart`, `local_locations.dart`, `app/lib/src/ui/explorer/explorer_nav_pane*.dart`, `explorer_spec.dart`, `app/lib/src/ui/mac/mac_sidebar*.dart`, `mac_compact_browse.dart`, `app/lib/src/ui/layout_kit/show_open_folder_row.dart` (new), `cloud_tree.dart`, `places.dart`, `restore_tabs_row.dart`, `app/lib/src/state/restore_tabs.dart`, tests, `docs/guide/browsing.md`, `dev/releases/v1.3.1.md`, `docs/store/store-release-notes.txt`, `store-release-notes-windows.txt`, `store-release-notes-mac.txt` (deleted `store-release-notes-ios.txt`), `docs/store/apple/listing-en-US.md`, `listing-ios-en-US.md`, `website/pages/corrections.json`, `wiki/core/05-app-structure.md`, `wiki/core/07-state-context.md`, `wiki/core/20-explorer-design.md`, `wiki/features/feat-file-browser.md`, this changelog
**Database/API Changes:** New SharedPreferences `side_tree_v1` (groups and rows of the Windows Style navigation tree) and layout option `showOpenFolder`; `explorerPlacesFolded` is gone, and `mac_folded_sections` and `collapsed_sidebar_sections` now start with the two long groups closed. No rclone config change.
**Summary:** The 1.3.1 branch makes the side bar shorter at the first start: `From Explorer`/`From Finder`/`From the file manager` and `This PC`/`Locations`/`DISKS` start closed, while pins and clouds stay open, in Windows Style, macOS Style and the Airclone design. Windows Style remembers every group, disk, cloud and folder opened or closed in `side_tree_memory.dart` (`side_tree_v1`), lists rows open at the start one at a time in the background, closes an unreachable cloud without a message, and forgets removed clouds; the new Settings → Appearance switch `Show the open folder in the side bar` (`LayoutOptions.showOpenFolder`) follows the active folder down the tree without remembering those automatic rows. `Restore tabs when Airclone starts` is now `Continue where I left off` (`restoreTabsProvider`, `TabKeeper`), on for phones and tablets and off on a desktop until turned on. The version is 1.3.1+174; the store "What's new" texts are written for 1.3.1 (common, Windows and Mac; the iOS file is deleted), the Apple review notes say `NEW IN 1.3.1`, the website corrections list is empty because every correction is in the docs, and the wiki matches the code. No code was changed by this wrap-up commit beyond the version.

## [2026-12-25 11:30] - Android emulator scripts and host/Xvfb testing

**Agent:** OpenCode (DeepSeek V4.1 Flash 1214)
**Files Modified:**
- `dev/android/emulator-vm-setup.sh`, `emulator-soak.sh`, `emulator-check.sh`, `tv-dpad-probe.sh`, `emulator-vm-run.sh`
- `dev/android-emulator.md` (new), `dev/README.md`, `dev/android-tv.md`, `dev/logs/agent-changelog.md`
**Database/API Changes:** None
**Summary:** Added the re-runnable VM setup, soak, functional check, TV D-pad probe and wrapper scripts; `host` under Xvfb with Mesa software OpenGL is the default everywhere and SwiftShader is not used for stability (it segfaults opening Add a remote on the phone AVD, while all four AVDs passed full 30-minute host runs). The soak now exercises Add a remote/search/form keyboard/back, Settings, look chooser and Transfers (TV by D-pad only); the TV probe's step names now say what each frame shows, and the new emulator page records the jobs, one-emulator-at-a-time rule, VM-off rule and placeholder variables.

## [2026-12-24 18:00] - Quick Connect, and the release is 1.3.0

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/quick/`, `app/lib/src/ui/quick_connect_dialog.dart`, `listing_notices.dart`, the commands, menus
and side bars of every style, `webui_controller.dart`, `webui_runner.dart`, `console_controller.dart`, tests, the guide, `dev/releases/v1.3.0.md`
**Database/API Changes:** None. Nothing about such a server is stored until the user saves it as a remote
**Summary:** A server can be opened without being saved (Jake 2026-12-24). `QuickClient` stands between the app and the engine and
replaces the name of such a server with a connection string, only in the parameters that name a remote; answers and errors come back
without it. The Web UI, the Console and scheduled runs use the engine behind it. The names end in a sign that rclone allows in no
name, so they can't be mixed up with a remote. An SSH server shows its key before the login is sent, and rclone is pinned to that
key. What was planned as 1.2.1 is 1.3.0 (Jake 2026-12-24), first as a pre-release.

## [2026-12-24 16:30] - Folders for clouds, and the file managers of Mac and Linux

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/cloud_folders.dart`, `app/lib/src/ui/layout_kit/cloud_tree.dart`, `cloud_folder_actions.dart`,
`side_list.dart`, `side_order.dart`, `places.dart`, the side bar and the phone page of every style,
`app/lib/src/native/file_manager_places*.dart`, `config_transfer_controller.dart`, tests, the guide, `dev/releases/v1.3.0.md`
**Database/API Changes:** A new key in the sections of rclone.conf, `airclone_folder`, written with `config/update`. A new value
`cloud_folders_v1` in the preferences (empty and folded folders of this device)
**Summary:** Clouds can be sorted into folders and subfolders (Jake 2026-12-24). A key and not a comment, because rclone can carry a
comment over to the next section and no call returns one. The key was tried with rclone 1.76.1: it is passed over, survives every
write and is in `config/dump`. `all: true` keeps rclone from starting a sign-in when it is written. `From Explorer` is in every
style now, and has a counterpart on a Mac (`~/Library/CloudStorage`, iCloud Drive) and on Linux (GTK bookmarks, Dolphin). An
import no longer counts rclone's notice about the shared client ID of Google Drive as a failure.

## [2026-12-24 15:30] - Windows Explorer's Quick access in the navigation pane

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/native/explorer_places*.dart`, `app/lib/src/state/explorer_places.dart`, `layout_options.dart`,
`side_bar_order.dart`, `explorer_nav_pane*.dart`, `explorer_side.dart`, `explorer_places_row.dart`, `side_list.dart`, `places.dart`,
tests, the guide, `dev/releases/v1.3.0.md`
**Database/API Changes:** None. Two new values in `layout_options_v1`: `explorerPlaces`, `explorerPlacesFolded`
**Summary:** Windows Style on Windows has a group `From Explorer` (Jake 2026-12-24): what Explorer lists in Quick access, and the
folders that sync programs register under `Desktop\NameSpace` of the user. It is only read, off the main thread, at the start and
when the window comes back. It can be folded, moved and hidden. Three faults of the joined branch are repaired as well: Go to
Folder in the Mac App Store version says again that a folder has to be added first; the label beside the pointer in the side bar
exists only during a drag, because an `OverlayPortal` around the rows broke Flutter's semantics after a dialog; and two tests
expected older names of the device.

## [2026-12-24 14:30] - The logos of the cloud services

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/assets/service_logos/` (64 logos and their README), `app/lib/src/state/service_id.dart`,
`app/lib/src/ui/layout_kit/service_logo.dart`, `remote.dart`, `remotes_provider.dart`, `window_tabs.dart`, every place of the four
styles that draws a cloud, `provider_picker.dart`, `licenses.dart`, `pubspec.yaml`, tests, the guide, `dev/releases/v1.3.0.md`
**Database/API Changes:** None. New packages: `vector_graphics` (in the app) and `vector_graphics_compiler` (when building only),
both from the Flutter team, BSD-3-Clause
**Summary:** A cloud is shown with the logo of its service (Jake 2026-12-24: the real logo where possible, SVG preferred). The
logos are in a folder of their own that says they are not ours, with the owner and the source of each. S3 and WebDAV are known
by `provider`, `vendor` or the address. `ServiceLogo` takes the place and the size of our own icon, which stays for folders,
disks, servers and services without a logo. iCloud Drive has none on purpose: Apple licenses its symbols only in writing.

## [2026-12-24 13:00] - 1.3.0: everything in one branch

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/shell/` (`sidebar.dart`, `sidebar_remote_tile.dart`, `sidebar_side.dart`), `mobile_home.dart`,
`mobile_action_sheets.dart`, `explorer/explorer_nav_pane_tree.dart`, `dev/releases/v1.3.0.md`, the guide, this changelog
**Database/API Changes:** None
**Summary:** The side bar in the user's order is joined with the Split button, the console, Open in Terminal, the names of
devices and the repairs of disks and copying. A pinned folder in Airclone Style has `Open on the other side` and
`Open in Terminal` too, for that folder and not for the top of its cloud. The first page of a phone opens a pin in the
side in use, and names its groups after the device.

## [2026-12-24 12:30] - 1.3.0: repairs after two readers of the joined branch

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/webui/webui_param_guards.dart`, `app/lib/src/ui/explorer/explorer_nav_pane.dart`,
`app/lib/src/ui/linux/linux_sidebar_places.dart`, `app/lib/src/ui/shell/sidebar.dart`, `app/lib/src/ui/settings_screen.dart`
(a comment), `app/windows/installer/airclone.iss`, tests, `.github/workflows/ci.yml` and `macos-runner.yml` (comments),
`website/` (`index.html`, `pages/downloads.json`, `DESIGN.md`), `docs/guide/browsing.md` and `web-ui.md`,
`wiki/core/15-security.md`, `dev/coordinator-playbook.md`, `dev/rclone-bump-playbook.md`, `dev/releases/v1.3.0.md`
**Database/API Changes:** None
**Summary:** The Web UI server now checks a remote inside another in one place, saved or not, and looks at it as rclone will
after joining it with a path. It also checks every option and parameter that rclone opens as a remote. In the Mac App Store
version, Windows Style, Linux Style and the Airclone design no longer ask for a folder to be dragged there, which macOS
does not let them pin. The website and the wiki say the same as the guide: the Mac App Store version has macOS Style since
1.3.0, and a config that the Microsoft Store version made goes with the app. The uninstaller passes its folder as character
codes in both of its commands, and starts Windows' own PowerShell by its whole path. The comments about our own Mac say
what really keeps outside code off it.

## [2026-12-24 09:00] - 1.3.0: the parts joined, and what they needed together

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/local_locations.dart`, `mac_bookmarks.dart`, `app/lib/src/ui/mac/` (`mac_sidebar.dart`,
`mac_sidebar_row.dart`, `mac_side.dart`, `mac_start_page.dart`), `app/lib/src/ui/icons/app_icon.dart` (new),
`app/test/release_lanes_test.dart` (new) and other tests, `docs/guide/` (`config-and-devices.md`, `platforms.md`,
`README.md`, `browsing.md`), `docs/store/apple/listing-en-US.md`, `wiki/core/05-app-structure.md`, `dev/releases/v1.3.0.md`, this
changelog
**Database/API Changes:** None
**Summary:** The side bar in the user's order is joined with the Mac App Store version. A folder added again takes the new
permission and keeps its place, also while the stored list is still being read, and restored tabs wait for that list.
"Add a folder…" stays with the group of the pins, a folder dropped on it is pinned, and the sentence for a folder of the
Mac that cannot be dropped names that row. The Mac App Store version shows its icon and name on top of the side bar, and
the review notes have the steps for macOS Style. One test now checks the marks of every build in every lane, instead of
two that each knew some. The guide said that a config on a computer always survives a reinstall. A config that the
Microsoft Store version made does not: Windows deletes it with the app (seen on a real Windows), so the guide says to
export it first. The notes of 1.3.0 are one text.

## [2026-12-24] - Mac App Store version: repairs after two reviews

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/closed_folder.dart` (new), `browser_controller.dart`, `column_lister.dart`,
`download_settings.dart`, `mac_bookmarks.dart`, `app/lib/src/webui/webui_server.dart`, `app/lib/src/ui/` (folder
messages, `destination_picker.dart`, `licenses.dart`, `settings_screen.dart`), `.github/workflows/ci.yml`, tests, the
guide, `dev/apple-handoff.md`, `dev/releases/v1.3.0.md`
**Database/API Changes:** New setting `download_dir_bookmark`, only in the Mac App Store version. There the Web UI's
server answers `operations/list` of a folder the app may not open with 403 and the reason, not with an empty list.
**Summary:** A folder that macOS closed no longer looks empty: it says why and offers to add it again. The download
folder works after a restart, and `Copy to…` can add a folder. The license page there compares no style with another
program. CI runs the tests of the Mac App Store modes. Still open: a bookmark that macOS calls stale is not made anew,
and nothing of this has run on a Mac.

## [2026-12-24 03:10] - Side bar: move pins and groups, pin by dropping

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** new `app/lib/src/state/side_bar_order.dart` and `stored_change.dart`, new
`app/lib/src/ui/layout_kit/side_order.dart` and `side_list.dart`, one small file for each style (`explorer_side.dart`,
`mac_side.dart`, `linux_side.dart`, `shell/sidebar_side.dart`), `bookmarks_controller.dart`, `local_locations.dart`,
`mac_bookmarks.dart`, the side bars, start pages, phone lists and TV rail of all styles, `layout_kit/drag.dart`,
`finger_drag.dart`, `place_drop.dart`, `native_drag.dart`, tests (`side_order_test`, `side_styles_test`,
`side_forms_test`, `side_pictures_test` and the ones they touch), `docs/guide/browsing.md`, `platforms.md`, wiki pages
05, 07, 20, `feat-file-browser.md`, `components-index.md`, `dev/releases/v1.3.0.md`, this changelog
**Database/API Changes:** New setting `side_bar_order_v1` (order of groups, pins and clouds). `bookmarks` keeps its form.
**Summary:** Jake reported that a pinned folder could not be moved, and that dropping a folder on the side bar to pin it
was lost. Windows Style could do neither. Now every style can, with one piece of logic. Pins, clouds and whole groups are
moved by dragging, `Move up` / `Move down` in the menu (also phone and TV) or Alt+Shift with an arrow. A folder dropped
between rows is pinned there; on the middle of a row it is copied or moved into it, and the label says which. A new pin
goes last. The order is one for all styles, and nothing moves by the update. Airclone's own design shows the pins too.
After a review: a slip from the pins onto a cloud or a disk copies nothing either, a pinned cloud can be moved among the
clouds, a damaged list of pins takes new ones again, a group lands where the line or the label says, Esc calls a drag
off, and a phone calls a group what its title says.
Reasons: "Side Bar: Pins and Order" in `wiki/core/20-explorer-design.md`.

## [2026-12-24] - Another rclone program: what a review found

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/` (`archive_service.dart`, `set_aside.dart`, `engine_use.dart`,
`engine_controller.dart`), `app/lib/src/ui/settings_screen.dart`, `app/test/engine_program_test.dart`,
`app/test/beta_engine_section_test.dart`, `.github/workflows/` (`ci.yml`, `macos-runner.yml`),
`tool/test_release_engine.py`, `docs/guide/` (`getting-started.md`, `platforms.md`), `wiki/core/10-external-integrations.md`,
`dev/README.md`, `dev/ci-triage-playbook.md`, this changelog
**Database/API Changes:** None
**Summary:** When the new program read another config, an archive job that ran meanwhile lost track of the old archive
it had set aside, and said nothing. A new engine now deals with it only when it reads the same config and sees the
file; otherwise the job names it. The same for what was being extracted. A Stop while the old archive was being deleted
took the new one away as well; it comes too late now. The Mac App Store build no longer offers the path, and starts no
program for it. The question before a restart leaves out archives, which go on. Dependabot's pull requests keep GitHub's
Mac. CI runs the tests with a running archive job, which always skipped themselves.

## [2026-12-24] - The small repairs, joined with the Split button, the console and Open in Terminal

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/browser_pane.dart`, `gallery_next_test.dart`, `open_failed_test.dart`,
`dev/releases/v1.3.0.md`, this changelog
**Database/API Changes:** None
**Summary:** The menu of the Airclone Style opens and shows files with the repaired functions and has `Open in Terminal` too.
New tests: the arrow keys follow the media gallery on the right side of a split window, and "Show in Explorer" means the file
on the side in use and says when it fails. The notes of 1.3.0 have the sentences of all four branches.

## [2026-12-24] - Open in Terminal, joined with the Split button and the console

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/` (`browser_pane.dart`, `home_screen.dart`, `mobile_action_sheets.dart`,
`shell/sidebar.dart`, `shell/sidebar_remote_tile.dart`, `linux/linux_main_menu.dart`),
`open_terminal_commands_test.dart`, `docs/guide/browsing.md`, this changelog
**Database/API Changes:** None
**Summary:** In a split window every menu opens the terminal in the folder of the side in use. Airclone Style has the
command in the menu of a disk or a folder in the side bar and in the sheet of a narrow window too, as the other
styles do. In the main menu of the Linux Style it stands beside the console. In a window 700 px high the settings
are still in sight there, and one more row would push them out.

## [2026-12-24] - The Split button and the console below the files, joined

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/` (`shell/with_jobs_dock.dart`, `jobs_dock.dart`, `layout_kit/sides.dart`,
`explorer/explorer_command_bar.dart`), `pane_layout.dart`, `console_split_test.dart` (new), wiki core 20, this changelog
**Database/API Changes:** None
**Summary:** In a low window the transfers make room for a console on either side of a split, but only for one that is on the
screen. Of two sides above each other, the one with a console gets the height that a console needs. The command bar of
Windows Style has one order for a split window: the name of the other folder goes first, then the names of Console
and Details, then the words of Copy and Move, and only then a button. The title of the folded transfers says why
the list is away in narrow windows too.

## [2026-12-24] - Open in Terminal: not with the old PowerShell in a folder with brackets
**Changes Made:** Tried with real terminals on Windows Server 2025, macOS 27, Ubuntu 24.04 and Arch Linux, with
up to 26 odd names. All opened in their folder, except Windows PowerShell 5.1 with `[` or `]` in the path: it
begins in its own folder. For such a folder Airclone now goes on to the Command Prompt. The guide says it.
**Files Modified:** `app/lib/src/state/open_terminal.dart`, `app/test/open_terminal_test.dart`, `docs/guide/browsing.md`
**Database/API Changes:** None.

## [2026-12-24] - The Split button

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/split_sides.dart`, `app/lib/src/ui/commands/split_commands.dart`,
`app/lib/src/ui/layout_kit/` (`sides.dart`, `sides_fit.dart`, `kit_tv_split.dart`) and
`app/lib/src/ui/shell/pane_sides.dart` (all new), `window_tabs.dart`, `pane_tabs.dart`, `pane_layout.dart`, the bars, menus
and key tables of the four looks, phones and television, `backup_actions.dart`, `glyphs.dart`, their tests, nine guide pages,
wiki core 05, 06, 07 and 20, `wiki/components/app-glyphs.md`, `dev/releases/v1.3.0.md`, this changelog.
**Database/API Changes:** None. `mobileSplitProvider` and `resolveSplitAxis` are gone.
**Summary:** Jake found that nobody could tell how to see two folders at once. There is now one button named `Split`, beside `+`
for a new tab or where that style has its main buttons, in every style and at every size, with `Ctrl+Shift+S` (`Cmd+Shift+S`
on a Mac). The new side starts with the list of places and says what to do. Each side has a name and an x that keeps the
other one, and a closed side can be opened again until its tab closes. `Open on the other side` is in the menu of folders and
places and splits if needed, and so does restoring a backup, which used to open on a side nobody saw. One pure function
decides for all layouts how the sides stand. Splitting by dragging files to the edge is left out on purpose: the edge
belongs to the list that takes the files. After two reviews: Delete no longer reaches a selection on a side that was away,
nothing opens behind a console, Back returns from what was opened on the other side, the button has its word wherever it
really fits and does not move when pressed, a small window closes the list of transfers for the split, and a television names the other
side and has a button that closes this one.

## [2026-12-24] - The console below the files, after two reviews

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/console/` (`console_command.dart`, `console_folder.dart`,
`console_autocomplete.dart`, `console_controller.dart`, `console_redaction.dart`), `pane_layout.dart`,
`app/lib/src/ui/` (`console_pane.dart`, `with_console.dart`, `jobs_dock.dart`, `shell/with_jobs_dock.dart`,
`home_screen.dart`, `explorer/explorer_command_bar.dart`, `explorer/explorer_transfers.dart`), their tests, `docs/guide/console.md` and
`transferring.md`, `wiki/core/07-state-context.md`, this changelog
**Database/API Changes:** None
**Summary:** A command line is never trimmed with `String.trim`: that also took a U+00A0 off the end of a folder's
name, and `purge` with the inserted folder went to the folder without it. A word with any kind of space is shown in
quotes. The preview has the height it needs also while the suggestions are open. The title with the folder is
always there, and in a low window the transfers dock gives way to the console. `Tab` does what the offer says.
`lsf --hash MD5` and `dedupe newest` are read right. The Console button takes no button from the command bar of
Windows Style in a split window at 1280 px. On a Mac, Option with an arrow stays in the text in Airclone Style.

## [2026-12-23] - The console below the files

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/console/` (`console_folder.dart` new), `browser_controller.dart`,
`pane_layout.dart`, `pane_tabs.dart`, `app/lib/src/ui/with_console.dart`, `console_folder_name.dart` and
`commands/console_commands.dart` (new), `console_pane.dart`, `touch.dart`, `home_screen.dart`, the toolbars,
menus and key tables of the four looks, their tests, `docs/guide/console.md` and four other guide pages, seven wiki
pages, this changelog.
**Database/API Changes:** New preference `console_height` (per layout)
**Summary:** Jake asked for a `Console` button, a console seen together with the files, and one that starts in the open
folder. The button and `Ctrl+J` (`Cmd+J` on a Mac) open it below the files of the active pane; it belongs to the
tab. Commands that only read get the open folder when no path is typed. A command that can change something never
does: it is refused without a whole path, with an offer to insert the folder. `ConsoleController.run` checks the
same, so `delete` without a path is now refused in a console tab too. On phones, TVs and narrow windows `Console`
in the menu opens a tab as before. The Transfers button of Windows Style no longer runs 1 px over its room with
a note at large text (it left out the element for screen readers).

## [2026-12-23] - Open in Terminal

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/open_terminal.dart`, `app/lib/src/native/terminal_system{,_io,_web}.dart`,
`app/lib/src/ui/commands/open_terminal_action.dart` (all new), `app/lib/src/state/open_external.dart`,
`app/lib/src/ui/commands/{app_commands,command_menus,palette_commands}.dart`, the menus of the four looks,
`app/lib/src/ui/home_screen.dart`, `app/macos/Runner/SecurityScopedBookmarks.swift`,
`app/test/open_terminal{,_commands}_test.dart` (new), the test harness, `docs/guide/browsing.md`,
`docs/guide/platforms.md`, this changelog
**Database/API Changes:** None. New method `defaultTerminal` on the channel `airclone/native`, macOS only.
**Summary:** Jake asked for the system's terminal in the open folder. The name of the folder is only ever the working
folder of the program, never an argument, and no shell is used. Programs are started by a full path from folders of the
system. The environment goes without `RCLONE_*` and `AIRCLONE_*`: the in-process engine puts the config password into
that of the app itself. Windows needs `CreateProcessW`, because Dart starts a program without a console or with a hidden
one. The Mac App Store build does not have it: it may not start programs. The tests use a computer that only notes
what it was asked to start; no terminal has been opened on a real system yet.
After review: a mount is matched to its remote by the exact name, because `Work:` and `work:` are two remotes to
rclone (this was wrong for "Open in another app" too); the terminal of elementary OS gets `--new-window --new-tab`;
a mounted folder has 15 seconds to answer and is not called missing when it does not; `checkFixedArguments` refuses
any start with other arguments than the known ones; the name of a remote stays out of the log.

## [2026-12-23 22:30] - Small repairs for 1.3.0

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/{settings_copy (new),settings_file,os_integration,listing_order,browser_controller,explorer_view}.dart`,
`app/lib/src/state/{scheduler_pause,tray_controller}.dart`, `app/lib/src/ui/{settings_screen,tasks_panel}.dart`, `ui/mac/mac_quick_look.dart`,
`app/lib/src/ui/{settings_notice,inspector_panel,media_gallery,browser_pane,home_screen}.dart`,
`ui/commands/{file_actions,app_commands,command}.dart`, `ui/explorer/explorer_{file_area_views,nav_row_address}.dart`,
`ui/mac/mac_{facts,file_area_views}.dart`, `ui/linux/linux_preview.dart`; new tests `gallery_next`, `open_failed`,
`inspector_date`, `explorer_sort_first`, `settings_copy`; the guide (browsing, troubleshooting), `wiki/core/{07,12}`
**Database/API Changes:** New preferences `settings_put_back` and `settings_earlier_copy`; `scheduler_paused` can have
`copyFrom`; on Windows and Linux a new file
`shared_preferences-last-good.json` beside the settings.
**Summary:** Next and Previous follow the media gallery; "Open with default app" and "Show in Explorer" say when they
fail; "Show in file manager" on Linux works with a comma in the path; the old look has the full date in its details
panel; Windows Style sorts by date and size from the newest and largest; a last good copy of the settings for when a
power cut or a full disk damages the file, and a settings file that is gone for a moment is no longer taken for a new
installation. After a review: scheduled tasks that came back with the copy are paused until somebody has looked at them; a
copy from before an older Airclone started with defaults is kept; the arrow keys work in Quick Look over the photos by
date in macOS Style; two buttons in Settings say when the file manager does not open. Open: try "Show in Explorer" on Windows with a comma or an `=` in the
path (what to try is in `os_integration.dart`).

## [2026-12-24] - Join for 1.3.0: disks, copying, names of the device and the store pages

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `ui/layout_kit/places.dart` and the four address fields that use it, `app/test/typed_path_test.dart`,
`docs/guide/browsing.md`, `dev/releases/v1.3.0.md`, the picture lists of Google and Apple, `docs/store/apple/listing-ios-en-US.md`,
this changelog
**Database/API Changes:** `readTyped` takes the pane it is typed in (`from:`) and also answers with the start page: neither
a remote nor a problem, and the caller goes home.
**Summary:** Four branches in one. Quotes, `~` and the names of the start page work together in every address field. Sentences
of the store pages that spoke of menus closing on an iPad, of "This PC" on a phone or of a branch still to come are put right, the
iPhone and iPad page says which schedules run in the background,
and the release notes have the sentences of the disks and copying repairs. Split, moving pins, Console, Open in Terminal and
macOS Style of the Mac App Store are promised by the store texts and are not in this join: they come with the others.

## [2026-12-24] - The device by its own name, and menus and details that stay usable

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/device_words.dart` (new), `device_form.dart`, `local_locations.dart`, `window_tabs.dart`,
`restore_tabs.dart`, `bookmarks_controller.dart`, `view_memory.dart`, `explorer_view.dart`, `scheduling_policy.dart`,
`ui/layout_kit/menu.dart`, `address.dart`, `service_name.dart`, `ui/explorer/explorer_home.dart` (new) and the bars, shells
and details pane there, the bars and shells in `ui/mac/`, `ui/disclosure.dart`, the dialogs that delete or replace,
`app/test/flutter_test_config.dart` (new) and tests, the guide, the design pages, `dev/releases/v1.3.0.md`, this changelog
**Database/API Changes:** None. Saved tabs, pins and views keep the names they had. `LocalKind.device` is new; a place
stored as `documents` with the name `On My Device` becomes one when it is read.
**Summary:** The start page is called This PC only on Windows and has its own name on every other device. A menu closes
when the window changes, no longer when an iPad moves its bars. The details stand beside the files on tablets, and their X
is in a row of its own. Sentences about deleting and replacing wrap, on a small phone with large text too. The text under a
schedule follows the box above it. Every cloud has its proper name. The folder of an iPhone has the picture of a phone.
After a review: the X closes the details of macOS Style also where they lie over the files, more questions about deleting
scroll instead of losing their end (one shared question for a remote), `Transfer options` fits a low screen, a typed name
of the start page yields to a folder known to be there, and the photo backup says tablet or TV on those.

## [2026-12-24] - Store texts for 1.3.0: repairs after a second reading

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `tool/store_notes.py` (new), `tool/asc_listing.py`, `tool/store_submit.py`, `tool/test_store_pages.py`,
`tool/test_store_submit.py`, `docs/store/store-release-notes-mac.txt` and `-windows.txt` (new), the Microsoft and Apple
listings, `dev/windows-signing-and-store.md` (D2), `dev/store-release-playbook.md`, the store runbooks, this changelog
**Database/API Changes:** None
**Summary:** The Mac App Store and the Microsoft Store have a "What's new" of their own: macOS Style, and "open Airclone once"
for people with scheduled tasks. A "What's new" that names another version than the one it would go to is refused, and CI
refuses one older than `app/pubspec.yaml`. The price code of `store_submit.py` is unchanged. The notes for Microsoft's testers
are written anew for the design of 1.3.0, from the code; somebody has to walk them once in the real package. Apple's review
notes name what is new in 1.3.0. A pin is made by dropping *between* pins; on one, the files are copied or moved. The conditions
before 1.3.0 goes to a store are a list in the release playbook. Nothing was sent.

## [2026-12-24] - Store texts for 1.3.0: Microsoft, Mac, iPhone and iPad

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `docs/store/windows/listing-en-US.md`, `docs/store/windows/screenshot-captions.txt`,
`docs/store/apple/listing-en-US.md`, `docs/store/apple/listing-ios-en-US.md`, `docs/store/store-release-notes.txt`,
`docs/store/store-release-notes-ios.txt` (new), `docs/store/store-release-notes.md`, `tool/asc_listing.py`,
`tool/test_store_pages.py`, the store runbooks, this changelog
**Database/API Changes:** None
**Summary:** The three texts name what 1.3.0 brings (Split, moving pins; Console and Open in Terminal only for Microsoft;
macOS Style now for the Mac too) and say what was missing: the Google Drive change of April 2027, no photo library on
iPhone and iPad, WinFsp for drives, only one older version in a backup, and that some clouds have a trash of their own.
Out: links in the Apple texts, the direct download, "s3" and "rclone" as search words. "What's new" has no link any more,
and iPhone and iPad can have a file of their own. **Before sending:** REMOVING AIRCLONE depends on the trial on a real
Windows, which passed with a test program and is still to do with Airclone's own package; the Trash and remembered
folders have to be tried once in the store build on a Mac; the pictures are still of 1.2.0. Do not send these texts with a version before 1.3.0.

## [2026-12-24] - The company's full name, and a protected main

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `CONTRIBUTING.md`, `AGENT.md` (rules 21 and 22), `dev/coordinator-playbook.md`, `docker/Dockerfile`,
`dev/linux/build-flatpak.sh` (a comment), two plans, this changelog
**Database/API Changes:** None
**Summary:** The terms for contributions name the company as `Gigaion, LLC` in every sentence, and so does everything else
that named it short. `main` changes only through a pull request now: the ruleset `Protect main` on GitHub refuses a direct
push, a force push and a deletion, and wants `analyze-test` and `docs` green.

## [2026-12-24] - Contributing needs no signature any more

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `CONTRIBUTING.md`, `README.md`, `AGENT.md`, `.github/pull_request_template.md` (new), `ci.yml`, playbooks,
`tool/check-docs.py`, `tool/carveout_paths.py`, system index; removed `CLA.md`, `CLA-CORPORATE.md`, `cla.yml`, `tool/cla_check.py`
and its tests
**Database/API Changes:** Rulesets "main: contributors have signed the CLA" and "cla-signatures" removed
**Summary:** Jake found the agreement confusing for users. Contributing itself now transfers the copyright to Gigaion,
with a permanent permission for any use behind it, and the author may go on using the work. Before, each author signed in a comment. Nobody had ever signed, and no outside pull request was ever merged, so nothing is lost.

## [2026-12-24] - Store page tools: repairs after a second reading

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `tool/picture_alpha.py` (new), `tool/listing_fields.py`, `tool/play_edit.py`, `tool/play_images.py`,
`tool/play_listing.py`, `tool/asc_listing.py`, `tool/asc_screenshots.py`, `tool/asc_build.py`, `tool/test_store_pages.py`,
`play-images.yml`, `dev/google-play-store.md`, `dev/apple-appstore-and-macos.md`, this changelog
**Database/API Changes:** None
**Summary:** A lost or misspelled address heading is refused instead of leaving the old address in the store. Lost line
breaks and a wrong picture order stop a Play run before the commit. See-through screenshots are refused before the old set
is deleted. Apple's keywords are counted in bytes, and a new picture that is not in Apple's list yet is waited for. A lost
connection to Google is a plain sentence. A single picture can be added to a set again. Nothing was sent to a store.

## [2026-12-23] - The Play store page and all addresses are sent from the repo

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `tool/play_listing.py`, `tool/play_edit.py`, `tool/listing_fields.py`, `tool/asc_api.py`,
`tool/test_store_pages.py`, `.github/workflows/play-listing.yml`, `website/pages/help.html` (all new), `tool/play_images.py`,
`tool/asc_listing.py`, `tool/asc_screenshots.py`, `tool/asc_build.py`, `asc-listing.yml`, `asc-submit-review.yml`,
`play-images.yml`, `ci.yml`, `website/build.mjs`, `website/docs.css`, the store runbooks, this changelog
**Database/API Changes:** None in the app. New calls to Google Play (`edits.listings`, `edits.details`) and Apple
(`supportUrl`, `marketingUrl`, the order of screenshots)
**Summary:** `play-listing.yml` sends the Play texts, website and four screenshot sets in one edit. Apple gets the support,
website and privacy addresses, and a submit now also brings the screenshot sets up to date. A picture upload to Play no
longer takes back a review that is under way. The start page of the guide has "Help and contact", which Apple asks of a
support page. Nothing was sent to a store. Open: whether the service account may publish a store page (the last try, on
2026-08-30, ended in a 403), and the privacy address in Play Console, which only a person can set.

## [2026-12-23] - The official website named where it belongs

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/website.dart` (new), `app/lib/src/ui/about_section.dart` (new),
`app/lib/src/ui/settings_screen.dart`, `app/lib/src/headless/cli_info.dart`, `app/test/website_links_test.dart` (new),
`app/lib/src/state/build_flavor.dart`, `app/lib/src/state/install_source.dart`, `.github/workflows/release.yml`,
`app/pubspec.yaml`, `app/web/`, the Linux metainfo and desktop files, `app/windows/installer/airclone.iss`, `docker/`,
`.github/ISSUE_TEMPLATE/config.yml`, `tool/asc_testflight.py`, `docs/guide/platforms.md`, `docs/store/README.md`,
`wiki/core/07-state-context.md`, `packages/airclone_rc/README.md`, two scripts in `tool/`
**Database/API Changes:** None
**Summary:** airclone.app is now the home page in the installer, the Linux package, the Docker image and the public
beta on TestFlight; source code, issues and releases stay on GitHub. Settings > About has `User guide` and `Website`
in a direct download only. Copies from a store, the iPhone and iPad app and the Web UI do not have them, because the
website offers downloads (Microsoft policy 10.2.5). The app opens the website only when a person presses a button.
The short description is "All your clouds in one file manager" in the pubspec, the Linux package, the Windows
installer, the Docker files and the Web UI page. `AGENT.md` and the wiki keep their technical wording, and the
description of the project on GitHub is a repository setting that this change does not touch. The bundle for Google
Play is now marked when it is built (`AIRCLONE_PLAY`): before, it passed for a direct download when Android named no
installer or an unknown one, and could then show these buttons and "Open release". The new TestFlight text goes to
Apple with the next final release by itself (`ship.yml` runs `testflight-public.yml` with `mode=apply`).

## [2026-12-23] - Another rclone program is used at once, by everything

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/` (`engine_controller.dart`, `archive_service.dart`,
`config_transfer_controller.dart`), `app/lib/src/ui/` (`settings_screen.dart`, `beta_engine_section.dart`),
`app/lib/src/rclone/beta_engine.dart`, `app/lib/src/headless/cli_info.dart`, `app/test/engine_program_test.dart` (new),
`app/test/beta_engine_section_test.dart`, `app/test/write_safety_test.dart`, `docs/guide/getting-started.md`, `wiki/core/07-state-context.md`,
`wiki/core/10-external-integrations.md`, this changelog
**Database/API Changes:** None
**Summary:** After another program was typed in Settings > rclone engine path, the engine kept the old one until
Airclone was restarted, while archives and the config tools used the new one; a program that the engine refused as too
old went on being used by those tools. `EngineController.program()` is now the only place that says which program
runs, and `useProgram()` the only way to change it: the path is checked first, `Apply path` restarts the engine and
asks when that would stop something, and the old program comes back when the new one does not start. An archive job
that runs meanwhile goes on, and the old archive it set aside is dealt with by the engine of that moment.

## [2026-12-23] - A release without the rclone library stops

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `.github/workflows/` (`release.yml`, `promote-release.yml`, `ci.yml`),
`tool/release_engine.py` and `tool/test_release_engine.py` (new), `dev/linux/build-appimage.sh` (comment), `dev/README.md`,
`dev/windows-signing-and-store.md`, `dev/ci-triage-playbook.md`, this changelog
**Database/API Changes:** None
**Summary:** When the job that builds the rclone library got no Mac, the `macos` job made an Airclone without it all the
same, with a warning. A Mac download has no other engine. Windows and Linux had the same hole. Each of the three now
ends with a clear error when its library is missing; the other platforms go on, and Re-run failed jobs does the rest.
`tool/release_engine.py` opens the finished zip, MSIX, tar.gz, APKs and AAB and looks for the engines, in `release.yml`
and again in `promote-release.yml`, which asked only for names and sizes. It passes on the files of v1.2.0.

## [2026-12-23] - Mac jobs of our own pull requests; searches that missed what they found

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `.github/workflows/` (`ci.yml`, `macos-runner.yml`, `librclone.yml`, `mas-verify.yml`,
`ios-release.yml`, `linux-runner.yml`, `publish-airclone-rc.yml`, `release.yml`), `dev/linux/build-appimage.sh`, this
changelog
**Database/API Changes:** None
**Summary:** A pull request always asked GitHub for its Mac, often got none, and was cancelled after 15 minutes. One
from this repository now uses the Mac that `vars.MAC_RUNNER` names; one from a fork, also a deleted one, never does
(`AGENT.md` rule 19). `ios-verify.yml` has no such trigger and is changed in another pull request. `long output | grep
-q` under `pipefail` says "not found" when it finds early: the checks for foreign DLLs and for libraries the AppImage
cannot find could miss what they are for. They read the output whole first now.

## [2026-12-23] - Links on an SFTP server are not followed by what deletes

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/server_links.dart` (new), `file_ops.dart`, `transfer_service.dart`,
`backup_prune.dart`, `dedupe.dart`, `app/lib/src/ui/dedupe_dialog.dart`, `console_pane.dart`,
`app/lib/src/webui/webui_param_guards.dart`, `server_links_test.dart` and `server_links_engine_test.dart` (new), three
other tests, five guide pages, `wiki/features/feat-file-browser.md`, this changelog
**Database/API Changes:** None
**Summary:** Deleting a link to a folder, or a folder with one in it, emptied the folder it leads to, also behind an
alias, a crypt or a union. Now the link goes and the folder stays; a move or a sync that would do the same does not
begin; `Find duplicates` leaves links out behind other remotes too. A folder with a link in it is only renamed or moved
on the server when rclone does that in one step: not with a filter in the engine flags, and not where one of the remotes
cannot rename folders. A folder that may not be read no longer stops a sync, the search uses few connections, and the
row of a transfer shows it (`job.dart`, `jobs_controller.dart` and the four transfer lists). The Web UI's check of a combine's settings could be
got around with a comma in the name of a folder, which is closed.

## [2026-12-23] - Scheduled tasks of a removed Airclone end by themselves

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/windows_task_scheduler.dart`, `app/lib/src/state/registration_policy.dart`,
`app/lib/src/headless/headless_runner.dart`, `app/lib/src/headless/cli_info.dart`,
`app/lib/src/ui/tasks_panel.dart`, `app/pubspec.yaml`,
`app/windows/installer/airclone.iss`, `app/test/windows_task_lease_test.dart` (new), three other tests, the guide
(`scheduling`, `troubleshooting`, `tray`), `wiki/features/feat-scheduling.md` and two index rows, the feature backlog,
this changelog
**Database/API Changes:** Windows Task Scheduler: entries of the Store and the portable copy have an end date; the Store
copy uses the folder `Airclone Store`. Existing entries are rewritten by themselves. The Store package gets the execution
alias `airclone.exe`.
**Summary:** Nothing of ours runs when a Store package or a portable folder is removed, so its scheduled tasks stayed and
failed for ever. They now carry an end date 180 days ahead, renewed when the app opens and by every background run, and
Windows deletes them after it. Tasks of the Store copy start the package's alias, because the program's own path changes
with every update. The uninstaller removes only the tasks of the copy it uninstalls. An entry the user disabled stays
disabled, and `--run-due` runs only tasks that may run while Airclone is closed (phones too). Tried with a fake Task
Scheduler only; what still needs a real Windows machine is in the backlog.

## [2026-12-23] - macOS Style in the Mac App Store version

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/build_flavor.dart`, `look_intro.dart`, `local_locations.dart`,
`remotes_provider.dart`, `mount_policy.dart`, `serve_policy.dart`, `app/lib/src/ui/mac/` (side bar, start page, Browse,
path bar, message), `layout_kit/address.dart`, `layout_kit/folder_failed.dart`, `go_to_folder_dialog.dart`,
`scan_from_desktop_sheet.dart`, `shell/sidebar_actions.dart`, `.github/workflows/mas-release.yml`,
`app/test/mac_app_store_test.dart` (new) and other tests, the guide, the Mac review notes, `dev/releases/v1.3.0.md` (draft)
**Database/API Changes:** None. New build flag `AIRCLONE_MAS_WEB`, only for the Web UI inside the Mac App Store app.
**Summary:** 1.3.0 for the Mac App Store has macOS Style, under that name only, with a paragraph in the review notes;
the iPhone and iPad build stays without. Switch: `kMacStyleInMacAppStore`. The style was read
through for the sandbox for the first time: a visible way to add a folder, a reason when a path may not be opened, a new
grant for a folder that is added again, no camera scan in narrow windows without a camera, and the app's container is
no place to copy to. Restored tabs wait until macOS has opened the folders (`restore_tabs.dart`). Not tried on a Mac
yet: the folder panel, the Trash and starting access again after a restart.

## [2026-12-23] - Disks that come and go, free space, typed paths, order in pickers

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/{windows_disks (new),local_locations,remote_about,browser_controller,column_lister}.dart`,
`native/native_probes_{io,web}.dart`, `ui/layout_kit/{storage,places,address,folder_failed,known_folders}.dart`,
`ui/{app,home_screen,destination_picker,go_to_folder_dialog}.dart`, `ui/commands/{app_commands,entry_target,thumbnail_commands}.dart`,
`ui/shell/status_bar.dart`, `ui/folder_tools.dart`, the address bars of the three styles, `ui/explorer/explorer_nav_{row,pane_tree}.dart`, five new
test files and two changed ones, `docs/guide/browsing.md`, wiki 07, 10 and 14
**Database/API Changes:** None. `remoteAboutProvider` is gone: use `placeStorageProvider`.
**Summary:** Four repairs for 1.3.0. On Windows a disk plugged in while Airclone runs shows up and a pulled one goes; no
disk is asked on the thread of the window any more, and a tab on a pulled disk says so. Free space was asked once per
run, and a failure stayed for good; it is asked again now, a cloud at most every 30 seconds. Quotes and `~` in a typed
path work in Windows Style, macOS Style and `Go to folder` as in Linux Style. Folder pickers and the preview from a
search put "Season 2" before "Season 10".
After review: a memory card changed in a reader that keeps its letter is noticed by its volume serial number, and the
rows and the selection of the first one go at once; a missed disk is looked for every 6 s; a refused sign-in is not
tried again by a timer; a place could wait for its free space for good when the engine started; `Empty trash` asks again.
Not tried with a real USB stick, a card reader or a network drive that is down.

## [2026-12-23] - Copying: links, folder sizes and numbered names

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/` (`transfer_service.dart`, `file_ops.dart`, `name_conflict.dart`,
`disk_identity.dart`, `same_place.dart`, `jobs_controller.dart`), `app/lib/src/rclone/models/job.dart`, the lists of
transfers and the folder sizes of every look in `app/lib/src/ui/`, their tests, `docs/guide/transferring.md`,
`docs/guide/browsing.md`, `wiki/`, this changelog
**Database/API Changes:** None
**Summary:** Four repairs for 1.3.0. A linked folder or file can be copied by itself. A copy of a folder says which
links it left out, and a move which stayed behind. The size of a big folder is a job that is waited for and can be
stopped. "Keep both" puts its number after the whole name of a folder and before all of `.tar.gz`. After a review: Stop
while the end of a job is looked into no longer hides that files were left behind, closing the window that counts before
a sync cancels that sync however it is closed, and a linked folder is not copied into itself through another remote. Still
open: taking links along with a folder, an ordinary folder that goes into itself through another remote where the folders
on the way are empty or a link, and a test with a real OneDrive folder and on macOS and Linux.

## [2026-12-23] - The Microsoft Store listing is sent with every submission

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `tool/store_submit.py`, `tool/msstore_listing.py` (new), their tests,
`docs/store/windows/screenshot-captions.txt` (new), `.github/workflows/submit-msstore.yml`, `ship.yml`, `ci.yml`,
the store docs, this changelog
**Database/API Changes:** None
**Summary:** A submission now also sets the English texts, search terms and screenshots from `docs/store/windows/`.
Price and listing are read back after the update and once more right before the commit, and a run that fails deletes
its own draft. The read-back covers every language, half-merged files are refused, and an older pending submission is
only removed after all checks that can refuse. Not possible through the API: the website, support and privacy policy addresses (Partner Center →
Properties, by hand). Tested against a fake Store only; nothing was sent.

## [2026-12-23] - Notes of the final 1.2.0

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `dev/releases/v1.2.0.md` (new), `docs/store/store-release-notes.txt`, both Apple listings,
`docs/guide/browsing.md`, `docs/guide/platforms.md`, `.github/workflows/mas-release.yml`,
`app/lib/src/state/engine_controller.dart`, `app/lib/src/state/dedupe.dart`, `app/lib/src/ui/dedupe_dialog.dart`,
`app/lib/src/webui/webui_param_guards.dart`, their tests, this changelog
**Database/API Changes:** None
**Summary:** Jake asked for the full 1.2.0 (build 171, never sent to a store). A last review found, and this repairs:
an old or broken program in Settings > rclone engine path stopped the engine at every start (1.1.0 did not use it
then); `Find duplicates` took Google Drive shortcuts and SFTP links for copies; the Web UI inside the Mac App Store
version offered macOS Style; Apple's review notes described the old design. The guide now says what deleting a link on
an SFTP server does. Still open: make that delete safe in the app, and leave out SFTP links in `Find duplicates`
behind an alias, union or combine too. The store text names no style, because Apple's
stores get it too.

## [2026-12-23] - Invented names in examples, and a check for it

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/overflow_name.dart` (comment), four tests, `tool/check_names.py` (new) and its
test, `.githooks/` (new), `.github/workflows/ci.yml`, `AGENT.md` rule 21, `CONTRIBUTING.md`, `dev/README.md`,
`dev/code-change-guide.md`, `dev/ci-triage-playbook.md`, this changelog.
**Database/API Changes:** None
**Summary:** Jake asked to replace the real names left in a comment and in tests, and to stop new ones. CI now fails
on home folders, computer names and remotes in log lines that are not on a short list of invented ones; the git hooks
compare each commit with a private list that is not in git. No behaviour of the app changes. History stays as it is.

## [2026-12-23 08:55] - The crash while starting on a Mac

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/mac_start.dart` (new), `app/lib/main.dart`, `app/macos/Runner/SecurityScopedBookmarks.swift`, `app/test/mac_start_test.dart` (new), `.github/workflows/macos-runner.yml`, `dev/releases/v1.2.0-rc1.md`
**Database/API Changes:** None. New method `pluginsReady` on the channel `airclone/native`, macOS only.
**Summary:** `irondash_engine_context` 0.5.5, which is under drag and drop, notes the view of an engine with `dispatch_async` on the main queue. `+getFlutterView:` does not check that the note is there: asked too early it reads address 8 of nothing (`EXC_BAD_ACCESS` in `objc_loadWeakRetained`). There is no newer version. `main()` now asks `pluginsReady` first, which is answered through the same queue and so after the note, also in the window of a pop-out picture. On an Intel Mac of GitHub 7 of 8 launches crashed before and 0 of 8 after (runs 51368825754 and 51376332841). An Apple silicon Mac started 8 of 8 times with the fix (run 51376371418).
The Mac check can run on an Intel Mac now, and moves files to the Trash with `integration_test/recycle_bin_test.dart`; that passed.

## [2026-12-23 06:50] - What the tests found on Linux, and a Mac check that shows crashes

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/{jobs_dock,jobs_panel,thumbnail_load_status}.dart`, `ui/shell/status_bar.dart`, `ui/explorer/explorer_command_bar.dart`, `ui/mac/mac_{compact_folder,touch_select}.dart`; tests `explorer_command_bar`, `mac_touch_pictures`, `mount_point_dialog`, `transfer_overwrite`; `dev/macos/test-webui-window.sh`
**Database/API Changes:** None.
**Summary:** Ten tests passed on Windows and failed on Linux, where the letters of the tests are wider. The rows of the transfers dock, its list, the status bar, the command bar of Windows Style and the bar for picked items in macOS Style on a phone ran over the edge with large text in a small window; they now shorten what matters least. Two tests did not wait for the real disk, and one of them would have made a folder in the home of whoever runs it.
`test-webui-window.sh` starts the app eight times instead of once and prints the crash report. Airclone has sometimes crashed while starting on the Mac of GitHub since 2026-10-10 at the latest, and the check called that "this runner cannot see windows". The cause is not known yet.

## [2026-12-23 05:55] - The pictures of the README taken again

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `docs/screenshots/{style-linux,style-macos,transfers}-{light,dark}.png`
**Database/API Changes:** None.
**Summary:** Taken with `tool/headless/readme.sh` from the version with everything of the first test build. Windows Style and the two folders beside each other came out the same as before.

## [2026-12-23 05:30] - The three styles used for real on an Android phone, a tablet and a television

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/{android_native,device_form}.dart`, `ui/{engine_gate,mobile_home,settings_screen,thumbnail_settings,tv}.dart`, `ui/commands/{thumbnail_commands,touch_commands}.dart`, `ui/shell/sidebar.dart`, `ui/layout_kit/kit_tv_{files,home,parts,shell}.dart`, `ui/explorer/` (compact shell, content, file area), `ui/linux/` (content, facts, menus, message, places page, preview, properties, search field, touch, tv), `ui/mac/` (compact browse and folder, search field, start page, touch shell); tests `file_access_hint`, `settings_large_text` (new), `explorer_compact`, `explorer_tablet`, `explorer_tv_walk`, `linux_narrow`, `linux_touch`, `linux_tv`, `mac_compact`, `mac_tv`, `thumbnail_commands`; `docs/screenshots/android-*.png`, `README.md`, `docs/guide/{backup,getting-started}.md`
**Database/API Changes:** None. New: `needsFileAccessProvider`, `StorageAccessHint`, `DeviceForm.thisOne`.
**Summary:** Until now these forms had only run in widget tests. Each style was used on an emulator of each device, by touch or by remote control alone, and after every copy, move, rename and delete the files on the device were compared. No file was lost or changed by mistake.
Repaired in every style: without Android's "All files access" a folder of the device showed its folders and left out its files, and nothing said so; the banner of the start page is now in the folder too, and the folder is read again once access is given. Settings with the largest text ran over the edge of a phone, or broke words in two. A phone, a tablet or a television is no longer called "this computer", and the message after sending several files says the right number.
Windows Style on a tablet: holding a file to select it also selected the folder one had come back from; the tick covered the size while renaming; the menu button of a file could not be seen on dark pictures.
macOS Style on a phone: the search needed a second tap before the keyboard came.
Linux Style under fingers: Settings was a small window on a phone and is a page now, as in the other two; Back got stuck in an empty search; Cut and Copy left the selection on, so there was nowhere to paste; messages covered the buttons at the bottom; the menus of those buttons pointed at the wrong one.
Television: the word about a transfer covered the file that has the focus, so OK acted on something out of sight; Enter in the search went to the second result; macOS and Linux Style started on "Add a remote" instead of the first remote; in the design from before, Down passed over every switch in Settings. The first two are in shared code (`kit_tv_shell`, `TvFocusSeed`).

## [2026-12-23 03:55] - Version 1.2.0 and the notes of its first test build

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/pubspec.yaml` (1.2.0+171), `dev/releases/v1.2.0-rc1.md`
**Database/API Changes:** None
**Summary:** The notes name one more fault of versions up to 1.1.0, shown with rclone 1.76.1 itself: moving a file over one with the same name, size and date deletes the source and keeps the old file, because rclone takes the two for the same. Also new in them: the betas of rclone, and who still has the design from before. Nothing is tagged. The complete suite on 8772f155: 5,556 passed, 42 skipped, none failed.

## [2026-12-23 07:25] - A fourth look at the keys of a drag, the preview and the ring

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/layout_kit/drag.dart`, `state/folder_outcome.dart`, `ui/commands/file_actions.dart`, `ui/mac/mac_quick_look.dart`, `ui/linux/linux_preview.dart`, `ui/explorer/explorer_nav_pane.dart`; tests `drop_keys`, `mac_quick_look_lost`, `nav_ring_paste` (new), `linux_real_use`, `mac_quick_look`
**Database/API Changes:** None. `FolderOutcome.deleted` names what was deleted.
**Summary:** A drop right after Shift was swapped for Ctrl, or after both were let go of with Ctrl first, moved files that "Copy" was said of. A key that is pressed now ends what the one before it said, and of two keys the first one let go of counts. The previews of macOS and Linux Style go on to the next file only when the user deleted the one shown, not when they deleted another one while the remote lost this one. Ctrl+V in the navigation pane of Windows Style goes to the row with the ring from the moment the ring is there, as Enter does.

## [2026-12-23 06:50] - macOS Style: a file that disappears by itself does not bring up the next one

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/mac/mac_quick_look.dart`; test `mac_quick_look`
**Database/API Changes:** None
**Summary:** Quick Look went on to the next file, and selected it, also when the remote had lost the one shown. The next Delete would have been about a file nobody picked. It goes on only after the user deleted something in that folder, as in Linux Style.

## [2026-12-23 06:10] - The complete suite on everything together, and what it found

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/app.dart`, `ui/layouts/layout_spec.dart`, `ui/path_bar.dart`, `ui/browser_pane.dart`, `ui/linux/` (message, spec, dialog, side bar), `ui/mac/mac_column_strip.dart`; tests `look_intro_page`, `linux_real_use`, `explorer_keyboard`, `error_redaction_ui`, `file_click`
**Database/API Changes:** None. `LayoutSpec.messageWidth`: how wide a message at the bottom is. It is not in the theme, which fades between layouts and breaks on a width halfway.
**Summary:** Path bar of the old design: where even the shortest trail does not fit it shows its end and scrolls, instead of running over the edge; the console button is back from 500 wide. The switch in dialogs, the side bar that slides in and the columns follow "Reduce motion" the way everything else does. Five tests described what was changed on purpose: the Airclone design is not offered to who has left it, and a failed refresh says why in words, with the engine's own message in the tooltip.
## [2026-12-23 02:23] - Ctrl let go of together with the button still copies, in every style

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/layout_kit/{drag,place_drop}.dart`, `ui/linux/linux_file_area*.dart`, `ui/explorer/explorer_file_area*.dart`, `ui/mac/{mac_file_area,mac_columns}*.dart`; tests `drop_moment`, `same_disk`, `linux_real_use`, `mac_quick_look`
**Database/API Changes:** None. `KitLastDrop` holds what the label of a drag said last; every area that takes drops goes by it.
**Summary:** A hand lets go of Ctrl and the button at once, and the system may tell of the key first: files that "Copy to" was said of were then moved. Linux Style had a rule for this in its file area only. It is shared now, and holds for the side bar, the tabs, the path bar and the files of all three styles: what the label said up to 200 ms before still counts when only a key was let go of, never when the pointer is over another folder. Checked in the app on Linux, in all three styles.

## [2026-12-23 05:00] - A third look at drops, pasting with the keyboard, and hidden files

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/native_drag.dart`, `ui/browser_pane.dart`, `ui/tree_view.dart`, `ui/layout_kit/place_drop.dart`, `ui/explorer/`, `ui/mac/`, `ui/linux/linux_file_area.dart`, `ui/shell/sidebar.dart`; tests `drop_moment`, `ring_and_tab_keys`, `mac_hidden_note` (new)
**Database/API Changes:** None. `NativePaneDropRegion` has `onOsDrop` in place of `onOsFiles` and `onOsFileData`: it is asked once, at the moment of the drop, where the files go.
**Summary:** The tree of Windows Style scrolled away under a drag that was held still, so a folder could not be aimed at. Files from another app that were let go right after they came in could go to the folder of the drag before. Ctrl+V in the navigation pane of Windows Style pastes into the row with the ring, and into the open folder when there is no ring; since the entry below it could go to a row that was clicked earlier. In the design from before a tree reached with Tab has its keys again. A folder that holds only hidden files says so in the list of macOS Style; it said "Empty folder".
## [2026-12-23 01:25] - Linux Style: used as a real app, and repaired

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/linux/*`; shared: `state/browser_controller.dart`, `ui/native_drag.dart`, `ui/archive_dialogs.dart`, `ui/mount_panel.dart`, `ui/commands/app_commands.dart`; tests `linux_real_use` (new), `archive_dialogs` (new), `linux_safety`, `linux_select`, `linux_search`, `linux_preview`, `linux_rename`, `mount_point_dialog`
**Database/API Changes:** None
**Summary:** Every action that writes was done in the app on Linux and compared with the disk. A drag takes what is selected in every folder that is open in place, not only in one. A drop goes where its label says or nowhere: over the titles and an empty gallery too, with Ctrl let go of together with the button, and for all files that come from outside. A deleted file leaves the results of a search in subfolders and the other tabs. The preview no longer takes a new file for the one that disappeared, nor a folder for the file with its path. Shift+Delete on a place in the side bar takes no files. Compress and "Extract to" accept a folder of this computer on Linux and macOS. "Mount as drive" has the remote picked that it was opened on. Messages are a bar in the middle, reasons are in words, Escape closes the transfers that opened by themselves, and a place that opens under the pointer is no longer black. A refused password offers "Edit remote…". Of a file and a folder with one path among the results, the one that was clicked is selected.

## [2026-12-23 04:10] - A drop, a key and a paste are about what is shown, in every style

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/paste_action.dart`, `ui/browser_pane.dart`, `ui/tree_view.dart`, `ui/explorer/`, `ui/mac/`, `ui/layout_kit/place_drop.dart`, `ui/commands/`, `state/pane_search.dart`, `state/browser_controller.dart`; tests `paste_own_files`, `explorer_targets`, `classic_and_mac_targets` (new), `transfer_overwrite`, `tree_controller`, `review_pane_state`
**Database/API Changes:** None. `PaneSearch` has `selectedIsDir`, `selectedHit` and `isSelected`; use `selectHit` to select a result.
**Summary:** A second review, of the repairs below and of the same faults elsewhere. "Replace" still overwrote a file just moved in when the names differed by case on a disk that ignores it, and a file picked in the folder it was pasted into. In the design from before, with two panes, Delete, Cut and Rename were about the tree in one pane after a click in the other, and Delete, "Copy to" and "Move to" in the menu took one of several selected files. Windows Style: files let go over the column titles went into the last folder the drag had passed, without saying so; now all that takes a drop shows where it goes. Ctrl+V with the keyboard on a folder of the navigation pane pastes there. Windows and macOS Style: Shift+Delete with the keyboard on a place takes nothing. Of a file and a folder with one path among search results the one that was clicked is taken. All files of one drop go to one folder, also when the last is read minutes later. The narrow window of the design from before gives the path the room of the console button.

## [2026-12-23 02:50] - Files selected in several folders: none lost, none taken along

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/paste_action.dart`, `state/name_conflict.dart`, `state/browser_controller.dart`, `state/tree_state.dart`; `ui/commands/file_actions.dart`; `ui/layout_kit/kit_tv_*`; `ui/mac/`, `ui/explorer/explorer_file_area_tree.dart`, `ui/linux/linux_file_area_follow.dart`; tests `several_folders`, `kit_tv_moved_focus`, `mac_touch_drop` (new)
**Database/API Changes:** None. `setTreeSelection` has `toggled` and `left`; `planPaste` has `ours`.
**Summary:** A review of what was merged for v1.2.0, only about wrong or lost files. Two files of one name cut from two folders: "Replace" for the second deleted the first, which had just been moved in. Now the second gets a name of its own, all questions come before anything is sent, and Cancel cancels all of it. "Copy to", "Move to", Download, Duplicate and the advanced transfer sent what is inside a selected open folder a second time, loose. In a tree with a filter a range or "Select all" also took the folders that were shown only for what was found in them, with all they hold; and a file taken out of the selection went along with the folder around it. On a television a second OK on "Clear" pressed "Paste", and the keys of a keyboard acted on the search result whose details were open last. On a tablet a drag let go at once went to the folder of the drag before it.

## [2026-12-23 01:26] - macOS Style: hidden files, the way up, and a refused password

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/mac/*`; `app/lib/src/state/{hidden_files,column_lister,column_view,pane_columns,browser_controller,sign_in_failure}.dart`; `app/lib/src/ui/`: `commands/{app_commands,home_folder,primary_key}.dart`, `layouts/layout_spec.dart`, `layout_kit/{folder_failed,kit_tv_files,kit_tv_menus}.dart`; tests `mac_hidden` and `enclosing_folder` (new), `hidden_files`, `explorer_together`, `sign_in_failure`, `mac_keys`; guide and wiki
**Database/API Changes:** None. The choice for hidden files is the one the other two styles share (`layout_options_v1`).
**Summary:** Hidden files can be left out in macOS Style: Cmd+Shift+. or Ctrl+Shift+., and "Show Hidden Files" in the View menu. The status bar, the end of the files on a phone and the header on a television say how many are not shown. What is left out is in no selection, delete, count, column, search, Quick Look or typing, also when it was selected before; the columns do this in the pane itself, and ask Windows for its hidden flags before the rows show. A file renamed to a hidden name in the columns is no longer selected. Up from Documents and other places in the user's own folder goes to that folder. When a remote refuses the password, Windows and macOS Style and the television form offer "Edit remote…" and list the folder again afterwards; Linux Style has a message of its own and does not have it yet.

## [2026-12-23 00:46] - The three styles are the choice, on every device

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/{app_layout,look_intro,look_preview,restore_tabs}.dart`; `app/lib/src/ui/{look_intro,look_intro_preview,settings_screen,tv}.dart`, `layout_kit/kit_tv_look.dart`; tests `look_intro*`, `app_layout`, `layout_*`, `explorer_shell`, `explorer_title_bar`; guide, wiki, release notes
**Database/API Changes:** None. `layoutStatusProvider` is new, for tests. `layout_phone` also counts on a tablet that has no choice of its own, and the other way round.
**Summary:** Windows, macOS and Linux Style are confirmed on computers, web, phones, tablets and televisions, one line per form in `AppLayout.status`. A new user gets Windows Style selected and keeps it by closing the page; someone who had the colors of a system finds that style selected; the Airclone design is only offered to who has it. "Show experimental layouts" is gone from Settings while nothing is experimental. Three faults of the page fixed: trying a style on a phone or tablet wrote down the open tabs, on a television it moved the focused card off the screen, and a foldable had the old design on its other screen.

## [2026-12-22 23:50] - macOS Style on phones and tablets

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/mac/*`; tests `mac_compact`, `mac_tablet`, `mac_touch_*`
**Database/API Changes:** None
**Summary:** A phone and a very narrow window show one page at a time: Browse with every place, Recents and Transfers at the bottom, a folder with a large title that goes into the bar, and menus as sheets. Select picks several files, and the bar then has what can be done with them. A tablet has the window with larger parts, and fingers in the columns. Holding a file opens its menu. Tested with random use on a slow and changing remote.

## [2026-12-22 23:40] - Linux Style: small windows, phones and tablets

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/linux/*`; `wiki/core/05-app-structure.md`; tests `linux_touch_walk` (new), `linux_touch`, `linux_narrow_pictures`, `linux_preview`, `shell_harness`
**Database/API Changes:** None
**Summary:** A phone shows the open folder with the whole name of its remote below it, and the path has a row of its own with large text. "Select items" begins a selection without holding, and a tablet has the strip that ends one. A finger is about what it came down on, or about nothing when that is gone. The preview closes when the remote loses the file it shows; it went on to the next one by itself, which Delete would then have been about. Everything for a finger is at least 48 high. Checked at 320 to 1024 wide, light, dark, 200% text, from right to left and beside the bars of the system.

## [2026-12-22 22:20] - Linux Style: level with the other two styles, and a first form for small windows

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/linux/*`; `ui/commands/more_commands.dart`, `ui/icons/command_glyphs.dart`; `docs/guide/platforms.md`, `wiki/core/05-app-structure.md`; tests `linux_*`, `transfers_list`, `google_sign_in`, `new_folder_note`, `shell_harness`
**Database/API Changes:** None. The command for hidden files in Linux Style has the id `hiddenFiles`; two commands had the same one.
**Summary:** Joined with the newest shared work. The side bar opens as wide as the longest name of a remote needs, and names of remotes are whole in it, on All locations, in menus, sheets and transfers; in the path the folders give way first, and what is left of a remote has its end. Transfers is always in sight with its name, opens by itself once per batch without taking the keyboard, and has the check box; the main menu is one press away with the side bar hidden too. Delete says "Move to Trash" where that is so, and Shift+Delete always asks. The notice about Google's shared sign-in stands below the files. A press or an arrow key between a change and its picture hits nothing, and Delete right after F2 waits for the name box. Windows up to 682 wide, phones and tablets have a form of their own; a television does not yet.

## [2026-12-22 19:08] - Linux Style: what Delete hits after a search, and names for screen readers

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/linux/*`; tests `linux_safety`, `linux_names` (new), `linux_jobs`
**Database/API Changes:** None
**Summary:** A result that was picked stays the selected one when the folders are looked through again; a folder that only holds a result is not selected with it; of a file and a folder with one path neither can be selected among results. A failed job is in the bubble however many are running. Sidebar rows, cards and bubbles are one named button each.

## [2026-12-22 18:55] - Linux Style: one working layout for desktop windows

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/linux/*`; `app/lib/src/state/{bookmarks_controller,browser_controller}.dart`; `app/lib/src/ui/`: `commands/app_commands.dart`, `layouts/layout_spec.dart`, `layout_kit/{menu_panel,place_drop,rename_field}.dart`, `explorer/explorer_regions.dart`, `folder_tools.dart`, `preview_dialog.dart`, `shortcuts_dialog.dart`, `encrypt_remote_dialog.dart`, `network_stream_dialog.dart`; tests `linux_*`; wiki and guide
**Database/API Changes:** None
**Summary:** The four parts of Linux Style are joined: header with path, search and tabs; side bar, All locations and jobs; grid, list, search results and rename; menus, properties and preview. Tests go from one part to the next, press every row of every menu, and check the exact path each delete, move, paste and rename hits.
Empty trash can be about a remote that was right-clicked in the side bar. Still experimental: not tried by hand, and a window up to 682 wide is Airclone's.

## [2026-12-22 17:15] - Linux Style: the frame, the order of its files, and its commands

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/linux/*`; `app/lib/src/state/` (new `linux_options`, `listing_order`; `arranged_layout`, `browser_controller`, `explorer_view`, `hidden_files`, `mount_controller`, `pane_tabs`, `title_bar`, `view_memory`, `window_tabs`); `app/lib/src/ui/` (new `commands/more_commands`, `commands/unmount_action`; `commands/`, `layout_kit/menu*`, `layouts/layout_spec`, `icons/`, `column_header`, `title_bar_row`, `window_buttons`, `shortcuts_dialog`); tests `linux_*`
**Database/API Changes:** New preference `linux_options_v1`; `listSize` in the view memory; `SortKey` has a fourth value, `type`, stored by Linux Style only
**Summary:** Linux Style has a window of its own, with a simple version of every part. Folders stand between its files and hidden ones come last, in the pane itself, so what is on screen is what a range, Select all and a delete take. Its keys are written out in full: Ctrl+D pins and never deletes.

## [2026-12-23] - Drags take every file out of the app, and move within one disk

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** new `app/lib/src/ui/drag_out.dart`, `state/same_disk.dart`; `ui/native_drag.dart`, `ui/layout_kit/` (`drag`, `drag_keys_io`, `place_drop`, `places`), `native/recycle_bin_paths.dart`, `pubspec.yaml` (`super_clipboard`, which was there already through the drag library); tests, new `drag_out_test`, `same_disk_test`; guide, wiki, `dev/headless-lab.md`
**Database/API Changes:** None
**Summary:** Several local files dragged into another program arrived there as only the first one, without a word; now all of them do, from every folder they were selected in, and 5,000 start as fast as five. A drop between two places of this computer (Documents, a pin, a disk) moves when both are surely on one disk, and copies as before when that is not certain; the label at the pointer says which, and the drop does what it said. On Linux, Ctrl and Shift are now seen during a drag. Open: not tried on Windows or a Mac; a Mac takes one item per file, which may be slow with thousands; files of a cloud dropped on GNOME Files leave a text file with their names.

## [2026-12-22] - The rclone path in Settings counts from the start

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/engine_controller.dart`, test `beta_engine_switch_test.dart`
**Database/API Changes:** None
**Summary:** An own rclone program named in Settings was only used after the engine was restarted by hand; at every start of Airclone the managed one ran.

## [2026-12-22] - macOS Style on a television, and the look of Linux Style for one

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/`: new `layout_kit/kit_tv_*.dart` (moved from `explorer/explorer_tv_*.dart`, whose names stay for the tests) and `transfer_line.dart`, `explorer/explorer_tv_style.dart`, `mac/mac_tv.dart`, `linux/linux_tv.dart`; `mac/mac_spec.dart`, `mac/mac_panels.dart`, `layouts/layout_spec.dart` (`tvText`), `app.dart`, `tv.dart` (`TvTextScaler`), `icons/glyphs.dart` (`unticked`); `state/browser_controller.dart`; tests, new `mac_tv_test`, `mac_tv_sizes_test`, `linux_tv_test`, `kit_tv_safety_test`, `support/tv_pages.dart`; guide, wiki
**Database/API Changes:** None
**Summary:** The television form of Windows Style is a shared part that takes the colors, shapes, icons, words, places and menus of a layout; Windows Style looks the same to the pixel, macOS Style uses it, and Linux Style has its look ready but is not joined. A press of OK does nothing when a late listing put another item under it, in all of them. Not tried on a television or an emulator.

## [2026-12-22] - macOS Style used as a real app

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/mac/` (Quick Look, search field, status bar, menus, sizes, theme, drags), `state/` (`clipboard_controller`, `column_view`), `ui/` (`pane_drag`, `paste_action`, `commands/`, `layout_kit/`, `explorer/` file area, `shell/sidebar_actions`); tests, new `mac_real_use_test`
**Database/API Changes:** None
**Summary:** Used on the virtual desktop with real files, slow, read-only and failing remotes and a full disk. Copy, Cut and drags took only the files of one folder when several folders are folded out; now they take all of them, in Windows Style too. Also fixed: Quick Look in search results, clearing a search, counts of folded-out rows, a pasted file that was not selected in columns, names at 200% text. Open: undo, hiding dot files, moving instead of copying between folders of one disk.

## [2026-12-22] - A README for people who never heard of rclone, with the three styles

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `README.md`, `docs/guide/` (new `installing.md`; pictures and details moved to the pages they belong to), `docs/screenshots/` (new `style-*`, `two-folders-*`, `transfers-*`; six old ones removed), `tool/headless/` (new `readme.sh` and `readme/`; `LAB_CPUS`), `dev/headless-lab.md`, `dev/backlog/feature-backlog.md`
**Database/API Changes:** None
**Summary:** The README says in plain words what Airclone is, shows Windows, macOS and Linux Style and links the details, and `tool/headless/readme.sh BUILD` takes its pictures again from any build with invented clouds and photos; the pictures here are drafts, and the text describes 1.2.0, so both go public only with it.

## [2026-12-22] - A beta of rclone, in Settings and in test releases

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** new `app/lib/src/rclone/{beta_engine,rclone_version}.dart`, `state/engine_use.dart`, `ui/{beta_engine_section,engine_restart_dialog}.dart`; `rclone_engine`, `engine_controller`, `settings_screen`, `home_screen`, `cli_info`, the engine lines; new `tool/beta_pin.py`, `dev/rclone-beta-pin.json`, `dev/beta-engine.md`; `release.yml`, `ci.yml`, `ship.yml`, `submit-msstore.yml`, `carveout_paths.py`; tests, new `beta_engine_test`, `beta_engine_switch_test`, `beta_engine_section_test`, `rclone_version_test`, `beta_engine_host_test` (opt-in, downloads), `test_beta_pin.py`; guide, wiki, PRIVACY.md
**Database/API Changes:** New folder `engine-beta` beside `engine` in the app's support folder; `airclone --version` has a second line when the engine is a beta, on Windows only
**Summary:** Settings, Engine can run the newest or a certain beta of rclone instead of the stable engine, which stays installed and comes back by itself when the beta does not start. A beta now sorts before its release. A test release can carry a beta from a pin of its own; a final tag, `main` and the stores refuse one. Updating the engine or changing its mode now asks first when transfers, drives or shares would stop. Open: `--version` on Linux and macOS is answered by the native runner, which does not name the beta; the workflows have not run yet; the macOS download has no program inside, so a test release brings it no beta.

## [2026-12-22] - Deleting on this computer goes to the Recycle Bin or Trash

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** new `app/lib/src/state/recycle_bin.dart`, `native/recycle_bin{,_io,_web,_paths,_windows,_linux}.dart`, `webui/webui_bin{,_client}.dart`, `macos/Runner/RecycleBinChannel.swift`; `state/` (`delete_service`, `file_ops`), `ui/` (`delete_action`, `file_op_dialogs`, `quick_look`, `dedupe_dialog`, `tree_view`, commands and keys of all layouts), `webui_server`; tests, new `recycle_bin_test`, `webui_bin_test`, `delete_links_test`, `recycle_bin_host_test` (opt-in, real bin), `integration_test/recycle_bin_test` (for a Mac); guide, wiki
**Database/API Changes:** New Web UI path `/api/bin`
**Summary:** A delete on a disk of this computer goes to the bin of the system without a question; Shift+Delete, or Option+Cmd+Backspace, deletes for good after one. Whatever has no bin or does not fit asks first, and says that it is permanent. Fixed with it: deleting a link to a folder for good emptied the folder it led to. Open: a folder that contains links cannot be deleted for good completely, because the engine leaves the links; the macOS side has not run yet.

## [2026-12-22] - Long names of remotes, compact

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/overflow_name.dart`, `ui/explorer/explorer_nav_pane{,_row}.dart`, `ui/mac/mac_sidebar{,_row}.dart`, `mac_drawer`, `mac_style`; `DESIGN.md`; tests
**Database/API Changes:** None
**Summary:** Whole names took up to six lines each, which looked like no file manager. The side bar now opens as wide as the longest name needs, a name shrinks a little before it breaks, and two lines fit in the height of a normal row.

## [2026-12-22] - Google Drive and Photos: say what Google changes, and why

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/google_sign_in.dart` (new), `remotes_provider`, `rclone/models/remote`; `ui/add_remote/own_client_id_step`, `ui/listing_notices`, `ui/layout_kit/folder_failed`, `ui/mac/mac_message`, the file areas; `docs/guide/google-drive.md` (new), `dev/google-shared-client-id.md`; test `google_sign_in_test`
**Database/API Changes:** New preference `google_shared_notice_closed`
**Summary:** The setup said the shared sign-in stops working during 2026. It stays, limited by Google from April 1, 2027. The screens now say that, that it is Google's decision, and link to rclone's announcement. Remotes already on it get one line below their files and an offer to change over.

## [2026-12-22] - The names of remotes are never cut

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/overflow_name.dart`; `ui/explorer/` (side bar, start page, address, search box, tabs, narrow and television forms, transfers); `ui/mac/` (side bar, start page, Info, path bar, tabs, toolbar, transfers); `ui/layout_kit/` (menus, drags, transfers); `command_palette` and the shared pickers, dialogs and lists; tests, new `whole_names_test`, `whole_names_rows_test`; DESIGN.md, wiki
**Database/API Changes:** None
**Summary:** In Windows Style and macOS Style the name of a remote, a drive or a pinned place goes on below in smaller type instead of ending in "...", at every width and text size. In the address, the path bar and tabs it is the last thing to give way: folders in the middle go first, and in Windows Style the search box folds to its icon. Where it still does not fit, its end stays and the tooltip has all of it. `whole_names_test` asks every layout. Linux Style follows.

## [2026-12-22] - Licenses page

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/licenses.dart` (new), `settings_screen.dart`, `main.dart`; test `licenses_test.dart`
**Database/API Changes:** None
**Summary:** Settings > About > Licenses lists everything Airclone is made of: the Dart packages, which Flutter knows, and rclone, mpv and FFmpeg, which it does not. It also says that Airclone is not connected with the makers of the file managers its styles are modelled on.

## [2026-12-22] - Advanced mode always on, Windows Style as the default look

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/` (`advanced_mode`, `look_intro`, `build_flavor`, `mount_policy`, `serve_policy`); `app/lib/src/ui/` (`settings_screen`, `look_intro`, `browser_pane`, `context_menu`, `transfer_options_dialog`); tests, new `advanced_mode_test`; guide, wiki, README
**Database/API Changes:** `advanced_mode` is no longer read or written
**Summary:** Everybody has what Advanced mode hid; its switch and the simple mode stay in the code, deprecated, behind `advancedModeSwitchProvider`. Windows Style is the default look and the Airclone design is retired on each kind of device where Windows Style is confirmed (none yet); whoever uses it keeps it and still finds it in the list. Faults that this showed to everybody, fixed with it: Mount and Serve buttons on phones and tablets, engine flags on iOS, the Mac App Store build and the Web UI, where they do nothing, a console button that pushed the path out of a narrow pane, a file menu whose end could not be reached in a low window, and a Serve dialog that broke when the engine named no protocol. The platform checklist has no Advanced column any more, and engine flags are ❌ for the App Store builds.

## [2026-12-22] - Transfers that show themselves, and menus people find

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/` (new `transfers_list`; `jobs_controller`, `transfer_service`, `scheduler_controller`), `rclone/models/job`; `ui/layout_kit/` (new `transfers_open`, `transfers_strip`); `ui/explorer/` (command bar, transfers, narrow and television forms, status bar); `ui/mac/` (toolbar, transfers); `ui/commands/`, `jobs_dock`, `mobile_home`, `settings_screen`; tests, new `transfers_list_test`, `transfers_sizes_test`; guide
**Database/API Changes:** New preference `open_transfers_on_start`, on by default; `Job.inBackground`
**Summary:** The list of transfers opens by itself when the user starts one, once per batch and without taking the keyboard, with a check box to turn that off. In Windows Style Transfers is one named button beside Details instead of an icon in the status bar, and in the narrow form "..." is at the top right with every row the wide one has, and Settings in the bar at the bottom.

## [2026-12-22] - New folders on S3 and other bucket storage

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** new `app/lib/src/state/bucket_folders.dart`; `app/lib/src/state/` (`file_ops`, `transfer_service`, `name_conflict`, `remote_nature`), `app/lib/src/ui/` (`file_op_dialogs`, `new_folder_action`, `mac/mac_file_area`), `app/lib/src/webui/webui_param_guards.dart`; tests, new `bucket_folders_test`, `bucket_folders_engine_test` (opt-in, real engine), `new_folder_note_test`; guide
**Database/API Changes:** A file `.airclone` (small JSON) in new and in copied empty folders on storage that has no folders. The Web UI admits `directory_markers` as an inline option, for removing folders of other tools.
**Summary:** A new folder on bucket storage was reported as made and was not there. It is now kept by a small `.airclone` file, said in one line, and every new folder is looked for afterwards, with the reason in plain words when it is missing. Empty folders are copied to a bucket too, and a folder that another tool keeps with a marker can be deleted. A source with nothing but that file counts as empty before a Sync.

## [2026-12-22] - The web version carries its own fonts

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/tool/` (new `web_fonts.dart`, `web_fonts.sha256`); `app/web/` (new `flutter_bootstrap.js`, `fallback-fonts/OFL.txt`); `app/lib/src/webui/` (new `web_font_licenses`; `webui_assets`, `webui_server`), `main.dart`; `ci.yml`, `release.yml`, `mas-release.yml`; tests `web_fonts_test` (new), `webui_server_test`; guide, CI triage playbook
**Database/API Changes:** None
**Summary:** File names in Chinese, Arabic, Hindi, emoji and so on were boxes in a browser, because Flutter's web engine asks Google's server for those fonts and our Content-Security-Policy blocks that. The engine now gets them from Airclone itself: 724 files, 21.7 MB, fetched at build time, checked against committed sums, and required in every packaged copy. Desktop downloads grow by about 22 MB; phones do not.

## [2026-12-22] - Thumbnail tests that do not depend on how busy the PC is

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/` (`folder_preview`, `thumbnail_service`, `thumbnail_disk`, `thumbnail_queue`), `app/lib/src/ui/thumbnail_settings.dart`; `app/test/support/` (new `real_work`; `thumb_harness`, `slow_cloud`, `shell_harness`, `explorer_shot`) and the thumbnail tests
**Database/API Changes:** None
**Summary:** The thumbnail tests let app time run on while files, the crypto isolate and the codec worked in real time; now app time stands still until that work is done. Three faults in the app fixed with it: a folder was listed again, and a file downloaded again, when the first answer came while a second tile was still looking on disk; and Clear in Settings left the pictures in memory when Settings was closed before it was done.

## [2026-12-22] - Explorer: the files, the preview pane and restored tabs, joined with the menus

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/` (new `hidden_files`, `explorer_groups`; `browser_controller`, `pane_search`, `name_conflict`, `window_tabs`); `app/lib/src/ui/explorer/` (file area, navigation pane, address menus, preview pane, status bar, sheets); `ui/layout_kit/known_folders`, `facts`; `ui/commands/`, `paste_action`, `copy_conflict_dialog`, `quick_look`, `restore_tabs_row`; `native/native_probes*`; tests, new `explorer_together_test`; guide and wiki
**Database/API Changes:** New preferences for restored tabs, the preview pane and a hidden navigation pane
**Summary:** Explorer can leave out hidden items (never selected, deleted or copied unseen, and always counted) and name ends, tick items with boxes, group files, and has the Content view and a preview pane that asks before a large download. A double-click opens a file of this computer in its app. Tabs can come back after a restart. A file and a folder of one name are never offered to replace each other, and outside the Airclone layout the question about a name that exists says copy or move, and where to.

## [2026-12-22] - Explorer: menus, column titles, dates, and the words of a Mac and a browser

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/commands/` (`app_commands`, `command`, `command_menus`, `layout_keys`, `primary_key`, new `palette_commands`); `app/lib/src/ui/explorer/` (new `explorer_columns`; menus, keys, shell, This PC, navigation pane, tabs, address, captions, file area); new `app/lib/src/state/system_dates*.dart`, `app/lib/src/ui/change_failure.dart`, `ui/layout_kit/drag_keys_held.dart`; `layout_spec`, `place_drop`, `op_failure`, `home_screen`, `shortcuts_dialog`; tests; guide
**Database/API Changes:** New preference `explorer_columns_v1` (widths and hidden columns)
**Summary:** Explorer's menus have Open, Group by, Content and the four switches of Show, its column titles have a menu and are remembered, dates follow the system, and tooltips and F1 name the keys of a Mac and leave out those a browser keeps. The palette has the menus' commands in every layout with its own shell; Airclone's stays as it was.

## [2026-12-22] - Windows Style: nothing is changed that was not picked

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/explorer/`: `explorer_file_area{,_changes,_follow,_keyboard,_pointer,_tree,_views}.dart`, `explorer_tv_files.dart`; `app/lib/src/ui/layout_kit/press_gate.dart` (new); `app/lib/src/ui/media_gallery.dart`; tests `explorer_wrong_target_test.dart`, `explorer_attack_test.dart`, `support/explorer_files.dart` (new)
**Database/API Changes:** None
**Summary:** The search for wrong targets of macOS Style, done for Windows Style. A click on another tab while a name was being typed gave that name to the file of the same name on the other remote. F2 and then Delete at once asked about the file instead of waiting for the name box. A click, an arrow or a finger just before a change was drawn could take a neighbor, or a file of the same path in another tab. Files dropped from another app one after the other all go to the folder they were dropped on, also when another one is opened meanwhile. `explorer_attack_test.dart` uses the layout at random on a slow, failing and changing remote and checks every call that writes; more walks with `--dart-define=WALKS=100`.

## [2026-12-22] - macOS Style: nothing is changed that was not picked

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/mac/`: `mac_columns{,_changes,_pointer}.dart`, `mac_file_area{,_changes,_keyboard,_pointer,_views}.dart`, `mac_quick_look.dart`; `app/lib/src/ui/layout_kit/`: `rename_field.dart`, `place_drop.dart`; tests `mac_safety_test.dart`, `mac_walk_test.dart` (new)
**Database/API Changes:** None
**Summary:** A search for ways to hit the wrong file. A name typed while another tab came to the front was given to the file of that name on the other remote. Delete right after Enter asked about the file instead of waiting for the name box. A click, a menu or Quick Look's Delete could be about a neighbor for the moment before a change was drawn. In every layout with names edited in place, a name with a space at an end was renamed although nobody had typed, and files dropped on a place that had changed meanwhile did not go where the label said.

## [2026-12-22] - macOS Style: one working layout

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/mac/*` (new: `mac_drawer.dart`, and the parts of the toolbar, tabs, side bar, start page, path and status bar, list, icons, gallery, search results, menus, Quick Look, Get Info, preview and transfers); `app/lib/src/state/`: `file_order.dart` (new), `browser_controller.dart`, `pane_columns.dart`, `column_view.dart`, `bookmarks_controller.dart`; `app/lib/src/ui/`: `column_header.dart`, `commands/app_commands.dart`, `layouts/layout_spec.dart`, `layout_kit/place_drop.dart`, `preview_dialog.dart`, `settings_screen.dart`, `network_stream_dialog.dart`, `encrypt_remote_dialog.dart`, `explorer/explorer_file_area_views.dart`; tests `mac_*`; guide and wiki
**Database/API Changes:** New preferences `mac_list_columns_v1`, `mac_folded_sections`, `mac_enter_opens` and `mac_enter_hint_seen`. `SortKey` has a fourth value, `type`, which can be stored in the view memory of macOS Style.
**Summary:** The parts of macOS Style are joined and work as one window from 600 px on. Below 960 the side bar is a drawer. All views show files in one order, New Folder starts with its name being edited in every view, and after a search the columns select again what they show, so that Delete never takes an item that does not look selected. Two dialogs, for a network stream and for encrypting a remote, threw errors in debug builds of every layout. Still experimental; other layouts look and work as before.

## [2026-12-22] - macOS Style: the column view

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/mac/mac_column{,s,s_pointer,s_changes,_strip,_grip}.dart`, `mac_style.dart`, `mac_message.dart`; `app/lib/src/state/`: `pane_columns.dart` (new), `browser_controller.dart`, `pane_history.dart`, `pane_tabs.dart`, `column_view.dart`, `column_widths.dart`, `window_tabs.dart`; `app/lib/src/ui/layout_kit/places.dart`, `app/lib/src/ui/explorer/explorer_regions.dart`; tests; wiki
**Database/API Changes:** None. A column is now at least 150 wide, also one that was saved narrower.
**Summary:** Folders side by side, drawn in macOS Style's own look, with widths that can be dragged, fitted and are remembered per remote. What is selected and which folder is open now come from one engine and change together. A slow, empty or failed folder says so in its own column while the others stay usable. A favorite opens as the first column. Still experimental; no other layout changes.

## [2026-12-22] - macOS Style: the frame, with stand-ins for every part

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/mac/*`; `app/lib/src/state/`: `arranged_layout.dart`, `browser_controller.dart`, `explorer_view.dart`; `app/lib/src/ui/`: `commands/app_commands.dart`, `layouts/layout_spec.dart`, `layouts/layout_session.dart`, `layout_kit/menu_panel.dart`, `icons/command_glyphs.dart`, `shortcuts_dialog.dart`, `browser_pane.dart`, `mobile_home.dart`; `app/test/mac_{style,item,shell}_test.dart`, `app/test/support/mac_rig.dart`, `app/test/{layout_switch,app_commands}_test.dart`; wiki
**Database/API Changes:** None. `ViewMode` has a sixth value, `gallery`, which can be stored in the view memory of macOS Style.
**Summary:** macOS Style has a window of its own instead of Airclone's: side bar, toolbar, tabs, path bar, status bar and preview, with sizes and colors in one file and our own icons. The files in it are still drawn by Airclone's views. Its list folds folders open in place, a new sort by date or size starts with the newest or largest, and F6 goes round the window. It is still experimental; no other layout changes.

## [2026-12-22] - Remembered answers that had become wrong, and tasks that start while files are put back

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/`: `disk_identity.dart` (new), `same_place.dart`, `remote_nature.dart`, `places_apart.dart`, `transfer_service.dart`, `leftovers.dart`, `add_remote_controller.dart`, `config_transfer_controller.dart`; `app/lib/src/native/native_probes_io.dart`, `native_probes_web.dart`; `write_safety_test.dart`, `reconnect_remote_test.dart`; `wiki/features/feat-file-browser.md`
**Database/API Changes:** The hashes in `places_apart` hold more, so earlier answers are asked for once more.
**Summary:** "These are two places" was kept for 30 days also when the path led to another disk by then, when a remote behind a chunker or union was edited, or after signing in to another account. With an old listing on the server, a move then destroyed the only copy.
A folder needs one mark online, not two. A task that starts while old files are put back waits for that.

## [2026-12-22] - Fewer marks online, leftovers offered at the start, faster local moves

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/`: `remote_nature.dart`, `places_apart.dart`, `leftovers.dart` (new), `same_place.dart`, `set_aside.dart`, `transfer_service.dart`, `file_ops.dart`, `archive_service.dart`, `file_type_label.dart`; `app/lib/src/ui/`: `leftovers_dialog.dart` (new), `app.dart`; `write_safety_test.dart`, `transfer_overwrite_test.dart`; `wiki/features/feat-file-browser.md`, `docs/guide/transferring.md`
**Database/API Changes:** `places_apart` is used by every transfer, and its hashes include the settings of the remotes. New folder `leftovers/` in the app's own folder.
**Summary:** The check for one place under two names asks a disk first and mostly leaves clouds alone. After a crash the app offers to put old files back or to remove them. A task move that replaces 1,000 local files takes about 6 seconds instead of 25 to 32.
A folder moved within one file server that shows an old listing no longer goes over the files there without setting them aside.

## [2026-12-22] - The layout foundation joined, and columns act on the open folder

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/{explorer/explorer,mac/mac,linux/linux}_{spec,keys}.dart` (new, moved out of `ui/layouts/layout_spec.dart` and `ui/commands/layout_keys.dart`); `app/lib/src/state/`: `browser_controller.dart`, `window_tabs.dart`, `column_view.dart`, `column_lister.dart`, `column_widths.dart` (the last three new); `ui/commands/app_commands.dart`, `ui/commands/file_actions.dart`, `ui/folder_tools.dart`, `ui/tasks_panel.dart`, `ui/layout_kit/facts.dart`, `ui/go_to_folder_dialog.dart`; tests; wiki
**Database/API Changes:** New preference for column widths
**Summary:** In columns, Upload, Sync, Compare, Folder size, Find duplicates and copies to the other pane used the first column instead of the open one, and a deleted folder stayed open so that Paste made it again. Both are fixed; no other view changes. Each layout keeps its registration and keys beside its shell. The engine of the column view is in, without a screen yet.

## [2026-12-22] - Room for more layouts: one registration and one key table each

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/`: `app_layout.dart`, `arranged_layout.dart`, `browser_controller.dart`, `build_flavor.dart`, `look_preview.dart`, `pane_layout.dart`, `shell_layout.dart`, `tree_state.dart`, `window_tabs.dart`;
`app/lib/src/ui/`: `layouts/`, `mac/`, `linux/`, `commands/`, `title_bar_row.dart`, `go_to_folder_dialog.dart`, `window_buttons.dart`, `shortcuts_dialog.dart`, `home_screen.dart`, `app.dart`, `settings_screen.dart`; `ios-release.yml`, `release.yml`; tests; guide and wiki
**Database/API Changes:** New preferences `mac_*` and `linux_*`; `view_memory_v1` gets keys such as `mac:work` beside `work`. Nothing stored before changes.
**Summary:** Two experimental layouts, macOS Style and Linux Style, with placeholder shells, and everything they need: a spec, a session, keys, sizes and views of their own, a column view mode and a title bar row.
The Explorer layout gets Command on Apple keyboards and more keys. Builds for Apple's stores do not contain macOS Style.

## [2026-12-22] - Layouts: a shared kit, and options for how files are shown

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/layout_kit/` (moved out of `ui/explorer/`); `app/lib/src/ui/explorer/`; `app/lib/src/state/`: `layout_options.dart` (new), `explorer_view.dart`, `shell_layout.dart`; `ui/commands/side_panes.dart`; `pubspec.yaml` (`intl`, already locked); tests `layout_kit_test.dart`, `layout_options_test.dart`, `explorer_options_test.dart`, `support/explorer_names.dart`
**Database/API Changes:** New preference `layout_options_v1`; `explorer_view_v1` may hold `groupBy`
**Summary:** The parts every layout needs have neutral names and take their look from the layout. Options, grouping, a Content view, a preview pane and check boxes have their place in the code; no menu offers them yet, so nothing looks different.

## [2026-12-22] - A copy or sync onto itself under two names

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/`: `transfer_service.dart`, `same_place.dart`, `jobs_controller.dart`; `write_safety_test.dart`, `transfer_overwrite_test.dart`; `wiki/features/feat-file-browser.md`
**Database/API Changes:** New preference `places_apart` (hashes of folder pairs, kept for 30 days).
**Summary:** A copy, folder copy, or copy or sync task from a disk to a server on the same folder destroyed new files while the server showed an old listing. They are refused like moves now. The job no longer says that the new files are still in the source without looking, and names where the old ones are when the engine goes away.

## [2026-12-22] - Moves with options, one place under two names, two transfers to one name

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/`: `same_place.dart` (new), `transfer_service.dart`, `transfer_options.dart`, `file_ops.dart`, `archive_service.dart`, `jobs_controller.dart`, `scheduler_controller.dart`, `name_conflict.dart`; `app/lib/src/rclone/models/job.dart`; `app/lib/src/ui/transfer_options_dialog.dart`; `write_safety_test.dart`, `transfer_overwrite_test.dart`, `transfer_options_dialog_test.dart`; `wiki/features/feat-file-browser.md`, `docs/guide/transferring.md`
**Database/API Changes:** None
**Summary:** Saved, scheduled and headless moves keep what they replace and send everything. A file or folder is not moved onto itself through a second remote. The second of two transfers to one name waits.
A failed or stopped upload says which old files went with it. Extracting over a folder changes nothing until the archive is complete. Names that differ in case only are told when one was not copied.

## [2026-12-22] - Replace no longer loses a new file that looks like the old one

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/`: `transfer_service.dart`, `jobs_controller.dart`, `archive_service.dart`; `write_safety_test.dart`; `wiki/features/feat-file-browser.md`
**Database/API Changes:** None
**Summary:** Replace sends a file of the same size and time too; a move used to delete it instead. An alias counts as the remote it leads to. A retry does not go over a file that was set aside.
Pressing Stop twice does not end a job early. A stopped archive job, and a failed copy that took the old file with it, say so.

## [2026-12-22] - Nothing is replaced, renamed over or deleted without a word

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/`: `set_aside.dart` and `delete_service.dart` (new), `transfer_service.dart`, `file_ops.dart`, `archive_service.dart`, `jobs_controller.dart`, `name_conflict.dart`; `app/lib/src/ui/`: `paste_action.dart`, `delete_action.dart`, `jobs_panel.dart`, `commands/archive_actions.dart`, `explorer/explorer_transfers_parts.dart`; `write_safety_test.dart` (new) and three tests; `wiki/features/feat-file-browser.md`, `wiki/core/11-validation-standards.md`
**Database/API Changes:** None
**Summary:** Extract and Compress ask before they write over something. A move that replaces inside one remote keeps the old file until the new one is there.
A rename leaves alone what came in between. Deleting several things is a job with a count and Stop. A merging move that leaves files behind says so.

## [2026-12-22] - Explorer layout: what a second pass on Android emulators found

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/android/` (`MainActivity.kt`); `app/lib/src/ui/`: `native_drag.dart`, `explorer/explorer_file_area.dart`, `explorer/explorer_tv_files.dart`, `explorer/explorer_tv_rail.dart`; tests `explorer_compact_test.dart`, `explorer_tablet_test.dart`, `explorer_tv_walk_test.dart`
**Database/API Changes:** None
**Summary:** A window that takes over a kept engine also takes over the color of the status bar icons. No keyboard ring after a delete with fingers.
No grey veil over the files while something is dragged over them. On a television the first Down after an unused search moves, and the rail no longer fades the row it marks.

## [2026-12-22] - Phones: leaving with Back, the command bar, the bandwidth timetable and small dialogs

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/android/` (`MainActivity.kt`, `TransferService.kt`, `NativeChannel.kt`, `DueTasksWorker.kt`, the app's name in the manifest);
`app/lib/src/state/`: `android_transfer_service.dart`, `bandwidth_controller.dart`, `bw_schedule_controller.dart`, `pane_search.dart`;
`app/lib/src/ui/`: `file_op_dialogs.dart`, `copy_conflict_dialog.dart`, `home_screen.dart`, `commands/`, `explorer/explorer_{back,messages,compact_*}.dart`; their tests; `docs/guide/{browsing,transferring}.md`
**Database/API Changes:** None
**Summary:** Back goes to This PC, then to the tab used before, then out; while transfers run that is the background, and an Activity that Android
takes down leaves its engine to the next one. A bandwidth limit reaches every engine that starts. The Kotlin side has not been run on a device yet.

## [2026-12-22] - Television: previews, transport keys, dialogs and the Explorer form

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/`: `quick_look.dart`, `preview_dialog.dart`, `media_preview.dart`, `tv.dart`, `tv_player_keys.dart`, `add_remote_dialog.dart`, `add_remote/`, `destination_picker.dart`, `look_intro_choice.dart`, `photo_backup_section.dart`, `explorer/explorer_tv_*.dart`; tests `tv_preview_test.dart`, `tv_dialogs_test.dart`, `explorer_tv_walk_test.dart`; `dev/android-tv.md`
**Database/API Changes:** None
**Summary:** One press of Play/Pause, Pause or Stop is one press. Texts begin below the title bar on every touch device and scroll with a remote;
Left and Right go through photos. Back is one step in the folder picker and in Add a remote (Android only), no text field takes the focus by
itself on a television, and the picture moves up when its keyboard would cover the field.

## [2026-12-22] - Thumbnails: review fixes

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/{thumbnail_rule,thumbnail_download,thumbnail_reload,folder_preview}.dart`, `app/lib/src/ui/{thumbnail_image,folder_thumbnail,browser_pane}.dart`,
`ui/commands/thumbnail_commands.dart`, `ui/explorer/explorer_file_area.dart` (pull to refresh), `thumbnail_slow_remote_test.dart`, `thumbnail_download_test.dart`, `docs/guide/browsing.md`, wiki 14
**Database/API Changes:** None
**Summary:** Every tile waits for the phone's answer about mobile data, not only the first. A folder keeps its stored picture on mobile data. "Pictures only" removes the pictures of videos at once. Pulling down to refresh asks a
silent remote again, as F5 does. "Load missing" and "Make thumbnails again" act only on the place whose menu it is. A file that turns out to be over 128 MB is downloaded once, not four times.

## [2026-12-22] - Thumbnails: slow remotes, whole pictures, and options people can find

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/thumbnail_{prefs,queue,reload,service}.dart`, new `thumbnail_{disk,download,load,rule}.dart`, `folder_preview.dart`, `cache_crypto.dart`, `android_native.dart`,
`app/lib/src/ui/{thumbnail_image,folder_thumbnail,browser_pane,inspector_panel,settings_screen,mobile_action_sheets,context_menu}.dart`, new `ui/{thumbnail_settings,thumbnail_load_status}.dart`, `ui/commands/thumbnail_commands.dart`,
`ui/explorer/explorer_item_art.dart`, `NativeChannel.kt`, `AndroidManifest.xml` (`ACCESS_NETWORK_STATE`), their tests, `docs/guide/{browsing,troubleshooting,platforms}.md`, wiki 07, 10, 12, 14, 20
**Database/API Changes:** New preferences `thumb_never`, `thumb_pictures_only`, `thumb_folder_pictures`, `thumb_save_mobile_data`; `thumb_disabled` keeps its meaning. Folder pictures have a new cache key.
**Summary:** A download for a thumbnail ends after 20 s without a byte, not after 20 s, and then really stops; it is asked again only by hand. One tested rule decides what is downloaded: not over 10 MB or of unknown size from a remote, not a
kind this device cannot decode, and on mobile data only small pictures. Each remote has its own places in the line. Both sizes come from one download. The Explorer layout shows whole pictures, never enlarged; a folder shows one picture
inside a folder shape, on this computer only unless asked. Choices per place, a Settings group, "Load all" with a question, progress and Stop, and a disk limit.

## [2026-12-22] - Explorer layout: the tabs stand in the Windows title bar

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/windows/runner/title_bar.{h,cpp}` (new), `app/windows/runner/{flutter_window.{h,cpp},CMakeLists.txt}`,
`app/lib/src/state/title_bar.dart`, `app/lib/src/ui/window_buttons.dart`, `app/lib/src/ui/explorer/explorer_title_bar.dart` (new),
`app/lib/src/state/{desktop_window,window_backdrop}.dart`, `app/lib/src/ui/{app,home_screen,quick_look,settings_screen}.dart`,
`app/lib/src/ui/explorer/explorer_frame.dart`, `app/test/explorer_title_bar_test.dart` (new), docs
**Database/API Changes:** `airclone/window` on Windows also answers `setTitleBar`, `setTitleBarRegions`, `setTitleBarGlass`, `minimize`,
`toggleMaximize` and `close`, and sends `titleBarState`. New preference `windows_title_bar`.
**Summary:** Only while the Explorer layout shows its row of tabs, and switched while running. Our minimize, maximize and close are above
every dialog. Setting: Use the Windows title bar. Checked by script on a real window (styles, rectangles, hit tests, maximize, tray, full
screen); how it looks, Snap Layouts, Narrator and a second monitor at another scale still need a person.

## [2026-12-22] - Big paste, after review: empty folders, forgotten jobs

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/{jobs_controller,transfer_service}.dart`, `app/lib/src/ui/{app,close_to_tray_dialog}.dart`, tests, `docs/guide/tray.md`
**Database/API Changes:** None
**Summary:** The engine makes nothing for a folder with nothing in it and calls that done, and a move to another remote then removed the old one: the
folder is now made, or the job fails and the old one stays. A job the engine has dropped fails instead of running for ever and holding one of the 100
slots. Without any numbers from the engine, the files say whether one was left alone. The keep-in-tray question has the unfinished-file warning too.

## [2026-12-22] - Pasting thousands of files does not freeze the window

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/{jobs_controller,transfer_service,quit_guard}.dart`, `app/lib/src/ui/{paste_action,copy_conflict_dialog,quit_dialog}.dart`,
`app/test/big_paste_test.dart` (new) and the tests of those files, `docs/guide/{transferring,troubleshooting,tray}.md`, `wiki/core/07-state-context.md`,
`wiki/components/components-index.md`
**Database/API Changes:** None
**Summary:** In every layout, a list of more than 100 jobs tells its listeners four times a second instead of at every change, the engine is asked
about 16 jobs at a time and never twice at once, and it gets 100 plain copies or moves at a time. A file the engine left alone is reported even when
its numbers are forgotten. A copied folder keeps its empty subfolders where the remote can hold them. Quitting warns about a file that may stay behind
unfinished; the conflict question reads right for one item and focuses "Keep both".

## [2026-12-22] - Airclone starts with a damaged settings file, and small fixes at the start

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/main.dart`; `app/lib/src/state/{settings_file,sign_in_failure}.dart`, `app/lib/src/ui/{settings_notice,escape_cancels}.dart` (new);
`app/lib/src/state/{settings_controller,engine_controller,view_memory,tasks_controller,scheduler_registration,android_work_registration,android_work_entrypoint,ios_background}.dart`,
`app/lib/src/headless/headless_runner.dart`, `app/lib/src/webui/webui_{runner,controller}.dart`,
`app/lib/src/ui/{home_screen,look_intro,look_intro_choice,quit_dialog,close_with_mounts_dialog,close_to_tray_dialog,listing_notices,connection_test_dialog}.dart`,
`app/lib/src/ui/shell/status_bar.dart`, their tests, `docs/guide/troubleshooting.md`, `wiki/core/{07-state-context,12-utility-standards}.md`
**Database/API Changes:** New preference `settings_damaged_copy`
**Summary:** A damaged settings file no longer leaves the app on "Starting Airclone" for ever: it is kept under another name, the app starts with
defaults and says so once. One that is only locked is left alone and nothing is stored in that run. The remembered config password is read only
with its opt-in stored, so losing the settings cannot skip the fingerprint prompt. Also: Escape cancels the questions about closing; on the look page
Tab goes through every choice before the button, nothing moves when another layout is picked and the button shows the keyboard; the first remote opened
has its remembered view; a wrong password and the engine's state are said in plain words.
**Review:** A file counts as damaged only when two reads in a row find the same bytes, so one that another program is still writing is never
renamed or replaced; the copy is named also when nothing can be stored after it; a click beside the message no longer closes it unread.

## [2026-12-22] - The choice of look: after two reviews

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/{app_layout,look_intro,look_preview,skin}.dart`, `app/lib/src/ui/look_intro{,_choice,_preview}.dart`,
`app/lib/src/ui/settings_screen.dart`, `app/lib/src/ui/theme/tokens.dart` and the readers of the row height (`browser_pane`, `file_row`, `tree_view`,
`home_screen`, `commands/app_commands`), `app/test/file_row_height_test.dart` (new), `app/test/{look_intro,look_intro_page,typeahead_jump,explorer_keyboard}_test.dart`,
`README.md`, `docs/guide/{getting-started,platforms}.md`, `wiki/core/{05,06,07}`, `dev/backlog/feature-backlog.md`, this changelog
**Database/API Changes:** None
**Summary:** Nobody is asked before the look meant for their device is confirmed there, so Windows and Android (not TV) wait for the Explorer layout.
Choosing a look also replaces a stored layout that is hidden, which used to come back later. File rows are at least 36 px on Android and iOS and grow with
the text, in every skin. On the page the second name has its own line, the sentences are plainer, the drawings show what differs between the skins on phones and TV,
a phone on its side shows both buttons, and the selected card is scrolled into view. In Settings, Layout comes first with "Choose with pictures…" below it.

## [2026-12-22] - One choice of look: Windows, macOS, Linux or Airclone

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/{app_layout,look_intro,look_preview,skin}.dart`, `app/lib/src/ui/look_intro{,_choice,_preview}.dart`,
`app/lib/src/ui/{app,home_screen,settings_screen}.dart`, `app/lib/src/ui/theme/tokens.dart`,
`app/test/{look_intro,look_intro_page,look_intro_shots,app_layout,skin,explorer_shell,explorer_keyboard,explorer_tv}_test.dart`,
`docs/guide/{getting-started,platforms,browsing}.md`, `wiki/core/{05,06,07}`, `DESIGN.md`, `dev/backlog/feature-backlog.md`, this changelog
**Database/API Changes:** None. `skin`, `skin_explorer` and `layout_*` keep their names and meaning
**Summary:** A layout and a skin are chosen together, from one table (`kLookRows`) and in one order, on the page and under Settings >
Appearance > Layout; the separate Skin choice is gone. The look for the system is selected for new and existing users unless they
picked one before; a television gets Airclone. "Keep what I have now", or closing the page, changes nothing, and a combination that is no
row stays as an extra entry in Settings. The Explorer layout is still experimental on every device, so `Windows` is neither offered nor
suggested without that switch, and Airclone is suggested in its place.

## [2026-12-22] - Explorer layout: no rows of files that are gone

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/browser_controller.dart`, `app/lib/src/ui/explorer/explorer_{file_area,regions}.dart`, `app/test/explorer_keyboard_test.dart`
**Database/API Changes:** None
**Summary:** After a delete, a rename or a new folder, the other side of a split that shows the same folder is listed again too. A tab that was
in the background is listed again when it is shown, if anything was changed or refreshed since; otherwise it asks the remote nothing. F6 no longer lands on the edge that resizes the details pane.

## [2026-12-22] - Explorer layout: dialogs, wording, search results and the transfers list

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/explorer/` (new `explorer_{bandwidth,search_results,theme}.dart`; `explorer_{transfers,transfers_parts,status_bar,file_area,file_area_tile,file_area_failed}.dart`),
`app/lib/src/ui/{app,bandwidth_control,copy_conflict_dialog,delete_action,file_op_dialogs,format,jobs_panel,look_intro,paste_action,quick_look}.dart`,
their tests, `docs/guide/{transferring,browsing}.md`
**Database/API Changes:** None
**Summary:** The transfers list no longer stops updating under a resting pointer; subfolder results are file rows with a Folder column; every
dialog has one look in the Explorer layout and messages float above its status bar. In both layouts the conflict question says "Merge" for a
folder, and the delete question names the folder and focuses Cancel.

## [2026-12-22] - Keyboard, focus and selection in the Explorer layout, and no keys behind a dialog

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/keys_on_top.dart`, `app/lib/src/ui/explorer/explorer_regions.dart`, `app/lib/src/state/folder_outcome.dart` (new);
`app/lib/src/ui/{home_screen,look_intro,engine_gate,paste_action,new_folder_action,shortcuts_dialog}.dart`, `app/lib/src/ui/commands/`,
`app/lib/src/ui/explorer/`, `app/lib/src/state/explorer_view.dart`, `app/test/explorer_keyboard_test.dart` (new)
**Database/API Changes:** None
**Summary:** In every layout, nothing on the home screen can have the keyboard while a dialog or page is on top of it, also after the layout was
switched from inside that dialog. In the Explorer layout a new tab has the keyboard and a selection of its own on This PC, F6 goes round the
window, what was pasted, dropped or made is selected instead of the originals, and so is the next item after a delete and the folder left after
Back or Up. Sorted by size, folders go by name.

## [2026-12-22] - The Explorer layout with large text, and while it is resized

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/explorer/explorer_{content,details_pane,file_area,file_area_details,menu_panel,nav_pane,nav_row_search,style,this_pc}.dart`,
`app/test/explorer_resize_test.dart` (new), `app/test/explorer_form_test.dart`, `app/test/support/explorer_sizes.dart`
**Database/API Changes:** None
**Summary:** At 200% text, columns, This PC tiles and the navigation pane widen where there is room, details put a value under its label, and
the menu's top buttons wrap instead of overflowing. A new test drags the window from 320 to 3840 and back with a selection, a rename, a menu
and transfers. Simulated sizes only.

## [2026-12-22] - The Explorer layout takes a form for every size

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/explorer/` (new `explorer_{form,content,frame,back,side_overlay,simple_bar,tabs_button}.dart` and
`explorer_{wide,medium,compact,tv}_shell.dart`; every region reads its sizes), `app/lib/src/ui/commands/{side_panes,app_commands,command}.dart`,
`app/lib/src/state/{app_layout,explorer_view}.dart`, `app/lib/src/ui/{home_screen,settings_screen,bandwidth_control}.dart`,
`app/test/explorer_{form,medium,sizes,sizes_large}_test.dart` and `support/explorer_sizes.dart` (new), `docs/guide/`, `wiki/core/{05,07}`.
**Database/API Changes:** None
**Summary:** Explorer no longer needs 700 x 470. Medium windows and tablets have side panes over the files, finger sizes and long-press
menus; low windows put all bars in one row. Phone and television are experimental with a simple bar. The Airclone layout is unchanged.
Checked at simulated sizes only, not on a real tablet, phone or television.

## [2026-12-22] - Choose how Airclone looks

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/look_{intro,preview}.dart`, `app/lib/src/ui/look_intro{,_choice,_preview}.dart` (new),
`app/lib/src/ui/{app,home_screen,settings_screen}.dart`, `app/lib/main.dart`, `app/test/look_intro_*test.dart` (new),
`app/test/support/shell_harness.dart`, `app/integration_test/store_screenshots_test.dart`,
`.github/workflows/{mas,linux}-screenshot*.yml`, `docs/guide/{getting-started,platforms}.md`, `wiki/core/{05,07}`, this changelog.
**Database/API Changes:** New preferences `look_intro_seen` (the revision answered) and `look_intro_new` (a new install that has not
answered yet)
**Summary:** A page with pictures to choose layout, skin and theme, shown once to new and existing users and from Settings >
Appearance. The app wears a choice while it is tried on and stores it only when the button is pressed. Explorer is on the page
where it is confirmed, or with experimental layouts on. A new layout needs one row in `kLookRows`. The screenshot workflows
close the page first; those two changes have not been run. Reviewed the same day: an answer now covers only the news that
counted on that device, a stored look always means an existing user, the app's own config is checked for remotes on phones and
the App Store build, a second press closes nothing behind the page, and Airclone is not called the suggestion for a system
whose own layout is still experimental.

## [2026-12-22] - Our own icon set, drawn in code

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/icons/` (new), `app/test/{app_glyph,icon_sheets}_test.dart`,
`wiki/components/{app-glyphs,components-index}.md`, `wiki/core/04-directory-structure.md`, this changelog.
**Database/API Changes:** None
**Summary:** Line icons (`AppGlyph`) and colored pictures (`AppArt`) of our own, for every platform and layout, in a sharp and a
soft style from the same drawings. Lines are fitted to device pixels, and the icon itself is moved onto whole ones, so they stay
clear at 16 and at 125% and 150%. A second pass redrew 33 glyphs and 2 pictures that were unclear when small or too close to
another set's drawing. No screen uses them yet:
`wiki/components/app-glyphs.md` lists which glyph replaces which icon. Contact sheets go to `app/build/icon_sheets`.

## [2026-12-22] - A headless lab for the desktop app

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `tool/headless/` (new), `dev/headless-lab.md` (new), `dev/README.md`, this changelog.
**Database/API Changes:** None
**Summary:** `tool/headless/build.sh` builds the Linux release app from any checkout in a container, and `run.sh` runs it on a
virtual display with sample files and remotes (one slow, one read only, one failing), without network. Scripts click, type and
drag, save numbered pictures and a contact sheet, and check the files on disk. Several builds and runs side by side. Checked
by copying between two remotes in the Explorer layout, with a name conflict, a rename and a delete, alone and six at once.

## [2026-12-22] - No transfer replaces a file without asking

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/{paste_action,browser_transfer_actions}.dart`, `app/lib/src/ui/commands/file_actions.dart`,
`app/lib/src/state/{name_conflict,transfer_service,jobs_controller,file_ops}.dart`, `app/lib/src/rclone/models/job.dart`,
`app/test/{transfer_overwrite,name_conflict,scheduler_empty_source}_test.dart`, `docs/guide/transferring.md`, `wiki/features/feat-file-browser.md`,
this changelog.
**Database/API Changes:** None
**Summary:** In both layouts every copy, move, drop, paste, send to the other pane and browser upload asks the destination for its
names right before sending, and counts names that waiting and running transfers will write. Names are compared as the
destination compares them. Nothing goes onto or into itself. A moved folder takes its empty folders along and leaves no empty
source behind, checked against rclone 1.75.1. A name that was not answered with Replace is sent with an rclone override that
leaves an existing file alone, so a file that arrives while a transfer waits, or before Retry, survives. Retry looks at the
source again. Jobs end when their engine does, and Stop holds before the engine has given a job number. The dialog with
options refuses two selected items of one name.

## [2026-12-22] - The Explorer layout can be tried

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/explorer/` (the regions, and new `explorer_{shell,session,pane_caption}.dart`),
`app/lib/src/ui/shell/{work_area,with_jobs_dock}.dart`, `app/lib/src/ui/commands/`,
`app/lib/src/ui/{home_screen,settings_screen,shortcuts_dialog,jobs_dock,inspector_panel,listing_notices,browser_pane}.dart`,
`app/lib/src/state/{app_layout,explorer_view,window_tabs,pane_history,browser_controller}.dart`, `app/test/explorer_*_test.dart`,
`docs/guide/{getting-started,browsing,platforms}.md`, `wiki/core/{04,05,07}`, this changelog.
**Database/API Changes:** New preferences `explorer_nav_width`, `explorer_details`, `explorer_view_v1`
**Summary:** Settings > Appearance has "Show experimental layouts" and, with it, a Layout picker; the Skin picker shows the skins of
the chosen layout. The Explorer layout is tabs with one or two panes each, address row, command bar, navigation pane, This PC,
details, and transfers in the status bar, over the same panes and actions. The classic layout looks and works as before.
Finished transfers now re-list a folder at most once a second, in every layout. Not yet tried by hand with real remotes.

## [2026-12-22] - One command list, and one copy of every file action

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/commands/` (new), `app/lib/src/ui/{browser_pane,home_screen}.dart`,
`app/lib/src/state/browser_controller.dart`, `app/test/app_commands_test.dart` (new), `app/test/support/shell_harness.dart`,
`wiki/core/04-directory-structure.md`, this changelog; and the merges of `layout/window-tabs` and `layout/shell-split`.
**Database/API Changes:** None
**Summary:** The file actions that were private to the browser pane are shared functions, which the pane now calls. On top of
them is a list of commands (label, icon, keys, when it applies, why not, what it does) with the menus of the Explorer layout in
order. No shell shows it yet, and the current toolbar and menus are as before.

## [2026-12-22] - Desktop shell split into files, and the seam for a second layout

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/home_screen.dart`, `app/lib/src/ui/shell/` (new), `app/lib/src/ui/explorer/explorer_shell.dart` (new),
`app/lib/src/state/shell_layout.dart` (new), `app/lib/src/state/{app_layout,pane_layout}.dart`, `app/lib/src/ui/app.dart`, `app/lib/main.dart`,
`app/test/layout_shell_test.dart` (new), `app/test/support/shell_harness.dart`, `app/test/edit_remote_test.dart`, `wiki/`, this changelog.
**Database/API Changes:** New preference `show_experimental_layouts` (off; not in Settings yet)
**Summary:** The desktop shell's regions moved out of `home_screen.dart` unchanged, one file each; `HomeScreen` now picks the shell
from the saved layout, which is read before the first frame. The Explorer shell is a stand-in that shows the current one.
Nobody who has not chosen a layout sees a difference.

## [2026-12-22] - Renaming a folder works

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/file_ops.dart`, `app/lib/src/ui/{browser_pane,home_screen,quick_look}.dart`,
`app/test/folder_rename_test.dart` (new), `docs/guide/browsing.md`, `wiki/core/{10,11}`, this changelog.
**Database/API Changes:** None
**Summary:** `FileOps.rename` moves folders with `sync/move` as a job, since `operations/movefile` takes files only. A change of
case goes through a temporary name where the remote treats both as one, and is undone if the second step fails. A partial
failure deletes nothing and names the folders that hold the files. Checked against rclone 1.75.1 on a Windows disk and crypt.

---

## [2026-12-22] - Review of the merged layout branches

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** the merge of the last commit of `fix/delete-and-tab-loading`; `app/lib/src/state/file_ops.dart`,
`app/lib/src/rclone/models/remote.dart`, `app/lib/src/ui/{browser_pane,tree_view,paste_action,sync_here_action}.dart`,
`packages/airclone_rc/lib/src/rc_api.dart`, their tests (two new files), `docs/guide/browsing.md`, this changelog.
**Database/API Changes:** `RcApi.operations.copyUrl` takes `noClobber`.
**Summary:** The branch had been merged one commit short: clicking a file now makes its pane the active one, and tests can
no longer reach the real Task Scheduler. Upload from URL never replaces a file; the name checks before a rename or a paste
ask for names only (times cost a request per file on some backends); "Open in other pane" no longer takes the active pane
back later; a folder's listing error is shown without credentials; a folder size or a sync count that failed says so.

## [2026-12-22] - Layout branches merged; no more ways to overwrite or delete the wrong file

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** the merges of `layout/{browsing,sizes,thumbnails,selection-model}`; `app/lib/src/state/{file_ops,browser_controller,dedupe}.dart`,
`app/lib/src/ui/{op_failure,new_folder_action}.dart` (new), `app/lib/src/ui/{browser_pane,home_screen,quick_look,preview_dialog,inspector_panel,delete_action,file_op_dialogs,dedupe_dialog,folder_tools,mobile_action_sheets,selection_actions,backup_actions}.dart`,
six new test files, `docs/guide/browsing.md`, `wiki/core/{07,11,12}`, this changelog.
**Database/API Changes:** None
**Summary:** Rename lists the folder first and never overwrites; a delete, rename or duplicate scan says when two items
share one name; new folder, rename and upload from URL report every failure, without credentials; a folder opened from the
palette or a backup, and "Show in folder", no longer act on another tab or folder. Known: renaming a FOLDER fails in the
engine (`operations/movefile` takes files only), which is now shown instead of silent.

## [2026-12-21] - File list: refresh, type-to-jump and click fixes

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/{browser_controller,tree_state}.dart`, `app/lib/src/state/listing_error.dart` (new),
`app/lib/src/ui/{browser_pane,file_grid,file_row,home_screen,media_gallery,pane_search_box,paste_action,tree_view}.dart`,
`app/lib/src/ui/{file_tap,reveal_row}.dart` (new), three new test files, `docs/guide/browsing.md`,
`wiki/core/07-state-context.md`, this changelog.
**Database/API Changes:** None
**Summary:** A failed refresh keeps the rows under a "may be out of date" bar with Try again (rows go only when the
folder is gone), the column header stays during a refresh, names that are gone leave the selection, type-to-jump uses
the skin's row height and scrolls only when needed, and a mouse click acts at once instead of waiting for a double-click.
A paste or drop into a pane whose listing is not fresh now lists the folder before checking for name collisions. Review
follow-up: that also covers Paste from the right-click menus and folders only cached by the tree, and Try again keeps its
focus on a TV.

## [2026-12-21] - Honest totals, one quit question, reduced motion

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/ui/size_total.dart`, `app/lib/src/ui/quit_dialog.dart`, `app/lib/src/state/quit_guard.dart`,
`app/lib/src/ui/theme/motion.dart` (all new), `app/lib/src/ui/app.dart`, their callers, the Windows and macOS runners, tests, docs.
**Database/API Changes:** None. `airclone/window` answers a new `sessionEnding` call on Windows and macOS.
**Summary:** Size totals say "at least" when an item has no known size; quitting with transfers running or waiting asks once,
together with the mounts question; the app's own animations honour reduced motion. Also fixed: the first close after a launch
ignored a saved close-to-tray choice, because nothing had loaded it yet. The macOS runner change has not been compiled.

## [2026-12-21] - Thumbnails: cheap on cloud remotes

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/{thumbnail_queue (new),thumbnail_service,folder_preview,thumbnail_prefs,browser_controller}.dart`,
`app/lib/src/ui/{folder_thumbnail,thumbnail_image,browser_pane,inspector_panel,settings_screen}.dart`, 4 new test files and
`app/test/support/thumb_harness.dart`, `wiki/core/{07,10,12,14,20}`, `docs/guide/{browsing,troubleshooting}.md`, this changelog.
**Database/API Changes:** Folder covers get a new cache key and a small header inside the sealed file; old ones are taken over.
**Summary:** One queue for file thumbnails and folder covers: newest screen first, and a request whose tile is gone never
starts. Folder covers are looked up before the folder is listed, "no images" is remembered, at most 3 remote covers are
made at once, and covers are checked again after 15 minutes, or sooner when a pane listed the folder and saw other
images. Measured in a test, 200 folders on a slow remote, scroll to
the end: 200 -> about 80 listings, 768 -> about 300 downloads; coming back: 72 -> 0 listings. Also fixed: a reused tile
kept the old picture; a remote with thumbnails off was still read just after startup; nothing was saved to disk after
Clear cache until a restart.

## [2026-12-21] - Selection, keyboard and grid core for the new layout

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/` `entry_selection.dart`, `list_navigation.dart`, `type_to_find.dart`,
`name_order.dart`, `text_fold.dart`, `file_type_label.dart`, `app/lib/src/ui/fixed_pitch_grid.dart` (all new), one new
test file for each, `wiki/core/07-state-context.md`, `wiki/core/12-utility-standards.md`, this changelog.
**Database/API Changes:** None
**Summary:** The rules a desktop file list needs, as code without widgets: click, Ctrl, Shift and box selection, arrow and
page keys, typing to jump to a name, natural name order, type names, and a grid with fixed column spacing. Nothing uses
them yet, so the app behaves as before.

## [2026-12-22] - Window tabs: one tab row over both panes (state only)

**Agent:** Claude Code (Claude Opus 5.6)
**Files Modified:** `app/lib/src/state/{window_tabs,pane_tabs}.dart` (new), `app/lib/src/state/{browser_controller,pane_layout}.dart`,
`app/lib/src/ui/home_screen.dart`, `app/test/window_tabs_test.dart` (new), `wiki/core/07-state-context.md`,
`wiki/core/20-explorer-design.md`, this changelog.
**Database/API Changes:** None
**Summary:** `WindowTabs` keeps the tab lists of both panes in step, for a layout whose tabs belong to the window. No shell
turns it on yet, so nothing changes for users. A tab can now move between panes with its listing, and one opened in the
background is listed when first shown. `singlePaneProvider` moved from `home_screen.dart` to `pane_layout.dart`.
**Review fixes:** what a pane listener asks for while the panes are being written (a tab action, the split switch, leaving,
coming back) is now done right after instead of being lost or breaking the panes; tabs keep their ids across leaving and
entering, so reopening finds the old place.

## [2026-12-14] - v1.1.0 release notes and store notes

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `dev/releases/v1.1.0.md` (new), `docs/store/store-release-notes.txt`, `.github/workflows/ci.yml`, this changelog.
**Database/API Changes:** None
**Summary:** Jake asked to release 1.1.0 and submit it to the stores after testing rc2. Same code as v1.1.0-rc2
(pubspec 1.1.0+169, build 169 unused on every store); the tag goes on the merge commit of this PR and `ship.yml`
takes it to GitHub Latest, Google Play, the Microsoft Store and the App Store.
CI fix: the windows-latest image dropped `unzip` from Git Bash (the Windows `package-airclone-rc` leg died with exit
127), so the real-rclone step falls back to `7z x` when `unzip` is missing.

## [2026-12-10] - rclone v1.76.0 -> v1.76.1, v1.1.0-rc2 notes

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** the five rclone pins, the reasoning comment in `.github/workflows/release.yml`,
`app/test/fixtures/config_flows/*`, `dev/google-shared-client-id.md`, `dev/releases/v1.1.0-rc2.md` (new), this changelog.
**Database/API Changes:** None
**Summary:** Jake asked for a pre-release with the new rclone to test on Windows. Bump done by
`dev/rclone-bump-playbook.md`: SHA256 OK; changelog read (security release); console commands and rc/list unchanged
(no denylist or allowlist change); live rcd probes old vs new (the one new refusal, `--rc-serve` inline remotes with
options, does not reach Airclone's object URLs); fixtures re-captured (old binary reproduced them first); host-command
audit clean. Google forum: the shared client_id stays but is heavily rate limited from 2027-04-01.

## [2026-12-08] - v1.1.0-rc1 prep (test build)

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `app/pubspec.yaml` (1.1.0+169), `dev/releases/v1.1.0-rc1.md` (new), this changelog.
**Database/API Changes:** None
**Summary:** Jake asked for a beta he can test before anything reaches the stores. The tag `v1.1.0-rc1` builds every
installer into a GitHub pre-release; `ship.yml` ships only final `vX.Y.Z` tags, so no store is touched and the app's
update check (which reads releases/latest) does not offer it. Contents: same-row retry and the Clear drop-down (#79).
The final `v1.1.0` reuses build 169 and still needs `dev/releases/v1.1.0.md` and the store notes.

## [2026-12-08] - CLA check unblocked: Actions policy for pull_request_target

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `dev/coordinator-playbook.md` (known trap), this changelog. Repo setting: Actions policy id 26602.
**Database/API Changes:** None
**Summary:** Every `CLA` run since 2026-12-06 ended in `startup_failure`: GitHub now blocks `pull_request_target` on
public repos unless an Actions policy allows it, so the required `Airclone CLA` status never posted and PRs could not
merge. Jake: "You fix it". Created a repo Actions policy, active, scoped to `.github/workflows/cla.yml` only, allowing
`pull_request_target` and `issue_comment`. Safe because `cla.yml` checks out only the base branch's `tool/` and never
runs pull-request code. Verified: PR #79's CLA run succeeded and #79 merged.

## [2026-12-08] - Transfers: retry in the same row, Clear drop-down

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `app/lib/src/rclone/models/job.dart`, `app/lib/src/state/jobs_controller.dart`,
`app/lib/src/state/transfer_service.dart`, `app/lib/src/ui/jobs_panel.dart`, `app/test/retry_job_test.dart`,
`app/test/jobs_clear_test.dart` (new), `docs/guide/transferring.md`, `docs/guide/troubleshooting.md`,
`wiki/core/07-state-context.md`, this changelog.
**Database/API Changes:** None
**Summary:** Jake: after a failed transfer was retried, the old Failed line stayed in the Transfers list and users
thought the retry had failed too. Retry now re-runs the same row (`JobsController.beginRetry`, `Job.forRetry`):
it goes back to queued, keeps its id, counts `attempts`, keeps the earlier error in `previousError`, and its chip
reads `Done (retried)` / `Failed (N tries)` with the earlier error on hover. Each attempt gets its own rclone stats
group (`Job.statsGroup`, `airclone/<id>/<n>`; first attempts keep `airclone/<id>`), because rclone accumulates stats
per group name. A queued/running row is not retryable, so a double click no longer starts two copies. The header's
`Clear finished` gains a drop-down: Clear all finished / completed / failed / canceled, with counts; running and
queued rows are never cleared (`JobsController.clear`).

## [2026-12-06] - v1.0.0 prep: out of beta

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `README.md`, `app/pubspec.yaml` (1.0.0+168), `dev/releases/v1.0.0.md` (new),
`docs/store/store-release-notes.txt`, this changelog.
**Database/API Changes:** None
**Summary:** Jake asked for Airclone to become v1 stable. The README's "still in beta" section becomes "Stable since
1.0" (semantic versioning from here on), the status line says 1.x stable, and the outdated Play sentence (Play is
now part of the automatic release) is gone. No app code changes; rclone stays at v1.76.0, which is upstream's latest.
The tag `v1.0.0` is pushed only when Jake asks for the release.

## [2026-11-09] - Code-change guide, CI triage playbook, carveout_paths.py

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `dev/code-change-guide.md` (new), `dev/ci-triage-playbook.md` (new), `tool/carveout_paths.py`
and `tool/test_carveout_paths.py` (new), `.github/workflows/ci.yml` (runs the new tests in `docs`),
`dev/coordinator-playbook.md`, `dev/README.md`, `AGENT.md`, this changelog.
**Database/API Changes:** None
**Summary:** More guides for a less experienced agent. The code-change guide covers where code lives, tests, local
checks, a self-review checklist and a PR body template. The CI triage playbook covers what each required check runs,
what its failures mean, the expected reds and the one-rerun rule. `tool/carveout_paths.py` lists the security, signing
and money areas a branch or PR diff touches (exit 3 = needs a review or Jake), and merge step 3.9 now runs it. Tried
on past diffs: it flags PR #65 (console denylist, web UI guards) and the ship.yml change (secrets), and leaves docs PRs
clean.

## [2026-11-09] - Apple handoff: 0.31.2 is live

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `dev/apple-handoff.md`, this changelog.
**Database/API Changes:** None
**Summary:** Apple approved 0.31.2 build 167 on iOS and macOS, both READY_FOR_SALE (read back by `asc-release.yml`
dry runs), and Beta App Review approved build 167 for the public TestFlight group. The RESUME block now says so.

## [2026-11-08] - Playbooks for a DeepSeek coordinator, ship_watch.py

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `dev/coordinator-playbook.md` (new), `dev/rclone-bump-playbook.md` (new),
`tool/ship_watch.py` (new), `dev/store-release-playbook.md`, `dev/README.md`, `AGENT.md`, this changelog.
**Database/API Changes:** None
**Summary:** Once the Opus subscription ends (about a week after 2026-11-08) a DeepSeek model coordinates Airclone and Opus only advises, so the recurring
work is written down for it: a coordinator playbook (cold start, daily check, change to merge, Dependabot,
outside PRs, traps), an rclone bump playbook modelled on PR #65, a carve-out tier and a post-release watch
phase in the store playbook, and the ship-run watcher turned from a scratch loop into `tool/ship_watch.py`.

## [2026-11-08] - ship.yml, and v0.31.2 to test it

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `.github/workflows/ship.yml` (new), `tool/ship_lane.py` and its tests (new),
`tool/asc_build.py` (`--version-state`), `.github/workflows/{ci,release,asc-release,asc-submit-review}.yml`,
the store release playbook and Apple/dev docs (#70); then `app/pubspec.yaml` (0.31.2+167),
`dev/releases/v0.31.2.md`, `docs/store/store-release-notes.txt`, this changelog.
**Database/API Changes:** None.
**Summary:** Jake asked that a release, once tagged, go to every store by itself. A final tag's green
Release run now starts ship.yml, which dispatches the existing lanes in playbook order: Play open
testing then production, Microsoft submit and a live-price watch, and Apple upload, then Add for
Review with releaseType AFTER_APPROVAL, then TestFlight. v0.31.2 is a no-change release, which Jake
approved, to test the path end to end.

## [2026-11-06] - rclone 1.76.0

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** the five rclone pin sites (`.github/workflows/release.yml`,
`dev/android/build-rclone.ps1`, `dev/desktop/build-librclone.{ps1,sh}`,
`dev/ios/build-librclone-ios.sh`), `app/lib/src/webui/webui_param_guards.dart`,
`app/lib/src/state/console/rclone_commands.dart`, `app/test/fixtures/config_flows/*`,
`dev/plans/fd2-probe/{capture_flow.dart,replay_rcd.py}`, `docs/store/store-release-notes.txt`,
`dev/google-shared-client-id.md`, `dev/apple-handoff.md`, `app/pubspec.yaml` (0.31.1+166),
`dev/releases/v0.31.1.md`, this changelog.
**Database/API Changes:** None in the app. rclone adds rc calls `operations/getfile` and
`operations/index` (off the allowlist) and drops `pluginsctl/*` (never used).
**Summary:** Moved rclone from v1.75.2 to v1.76.0 after comparing the two binaries side by side;
the release.yml comment holds what was verified and what was not (no live FUSE mount, no real
OAuth sign-in). The console now refuses `rclone index`, which writes into a remote. Config-flow
fixtures were re-walked through `rclone rcd` by the new `replay_rcd.py`; the flows are unchanged.
The provider fixture picks up the upstream option changes. Requested by Jake: "New rclone version
released. Proceed to cut a new release with it updated".

## [2026-10-26] - Opt-in minimize to tray on Windows

**Agent:** Codex (Sol), reviewed and applied by Claude Code (Claude Opus 5.5)
**Files Modified:** `app/lib/src/state/{close_to_tray,desktop_window}.dart`,
`app/lib/src/ui/{app,tray_settings_section}.dart`, `app/windows/runner/flutter_window.{cpp,h}`,
`app/test/{tray_test,tray_settings_widget_test}.dart`, `docs/guide/tray.md`,
`app/pubspec.yaml` (0.31.0+165), `dev/releases/v0.31.0.md`, this changelog.
**Database/API Changes:** New boolean SharedPreferences key `minimize_to_tray` (default false)
and Windows `airclone/window` method `setMinimizeToTray` with a validated bool argument.
**Summary:** Windows users can opt into hiding the window when minimized. The app pushes the
setting gated by tray availability at startup and on changes; the close setting stays independent.
Native minimize handling preserves base window sizing, and existing tray/second-launch restore
paths restore iconic windows. Added persistence, effective-state and widget coverage plus docs.
Requested by Jake after v0.30.1: "minimize to the tray as well ... on windows".

## [2026-10-26] - v0.30.1: Flatpak tray library builds again (Linux files back)

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:**
- `app/linux/packaging/flatpak-modules/libayatana-appindicator-gtk3.json` (`-DCMAKE_INSTALL_LIBDIR=lib` on the three CMake modules)
- `app/pubspec.yaml` (0.30.1+164), `dev/releases/v0.30.1.md`

**Why:** the v0.30.0 release run failed in both Linux jobs at "Build Flatpak": the GNOME SDK's
CMake installs `ayatana-ido` to `/app/lib64`, so `libayatana-indicator` could not find
`libayatana-ido3-0.4.pc` (pkg-config searches `/app/lib/pkgconfig`). With the Linux jobs failed,
v0.30.0 shipped without tarballs, AppImages and Flatpaks, and without the Docker image. The PR never
ran the Flatpak build: in `linux-runner.yml` that job runs only on a manual dispatch with
`flatpak: true`. Tags are never moved, so this ships as v0.30.1 (like v0.29.1).

## [2026-10-26] - Tray review fixes: menu leak, stable click keys, update quit, close dialogs, Arch, APPIMAGE

**Agent:** Claude Code (Claude Opus 5.5), with OpenCode (DeepSeek V4.1 Flash)
**Files Modified:**
- `app/linux/CMakeLists.txt` (`--as-needed` for tray_manager)
- `app/lib/src/state/autostart.dart`, `app/test/autostart_test.dart`
- `app/lib/src/state/tray_controller.dart`, `app/lib/src/state/tray_status.dart` (comment)
- `app/lib/src/ui/app.dart`, `app/lib/src/ui/settings_screen.dart`
- `app/test/tray_test.dart`
- `docs/guide/tray.md`, `wiki/core/03-user-journey.md`, this changelog
**Database/API Changes:** None
**Summary:** Fixes from the PR #58 review. The tar.gz loads on Arch again (the plugin no longer records Ubuntu-only ayatana libraries as NEEDED). Linux autostart trusts `APPIMAGE` only when the executable runs from inside its own `APPDIR`, so a launch from another AppImage's terminal no longer points autostart at that AppImage. The context menu rebuilds only on a structure change on Windows and macOS, so tray_manager 0.5.3 no longer leaks a Windows submenu handle every 2 s; Linux, which has no tooltip and no leak, still refreshes its status row every 2 s. Clicks dispatch by stable MenuItem key, and only preset rates are accepted. Settings → Update offers Quit when close-to-tray is on, through the tray's quit path (mounts guard included). Repeated closes share one close-to-tray question, and concurrent exit requests share one quit flow.

## [2026-10-25] - System tray and close-to-tray on desktop (#54)

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** new `app/lib/src/state/{tray_controller,tray_status,close_to_tray,autostart,desktop_window}.dart`,
`app/lib/src/ui/{tray_settings_section,close_to_tray_dialog}.dart`, `ui/app.dart`, `ui/settings_screen.dart`,
`headless/cli_info.dart` (`--tray`), `app/assets/tray/`, `dev/desktop/make-tray-icons.py`, `pubspec.yaml` (`tray_manager`),
`windows/runner/{main,flutter_window}.cpp` + `.h`, `windows/installer/airclone.iss`, `macos/Runner/{AppDelegate,MainFlutterWindow}.swift`,
`linux/runner/my_application.cc`, `linux/packaging/com.gigaionllc.airclone.yml` + `flatpak-modules/`, `dev/linux/build-{appimage,flatpak}.sh`,
`docker/Dockerfile`, `.github/workflows/{release,linux-runner,linux-screenshot}.yml`, tests `tray_test`, `autostart_test`,
`tray_settings_widget_test`, `cli_info_test`; docs/guide/tray.md (new), docs/guide/{README,platforms}.md, README.md,
`wiki/features/features-index.md`, `wiki/core/03-user-journey.md`, backlog, cross-platform plan.
**Database/API Changes:** None. New prefs key for the close-to-tray choice (tri-state: unset/true/false).
**Summary:** GitHub discussion #54. A `tray_manager` icon on Windows, macOS and Linux (libayatana-appindicator,
StatusNotifier host checked over D-Bus first) whose menu is a status line throttled to 2 s (also the Windows/macOS tooltip,
clipped to 127 chars), Open, Pause/Resume all (the queue: queued waits, running finishes), a bandwidth-limit submenu, and
Quit (still through the mounts guard). Settings → Tray: "Closing the window keeps Airclone running in the tray", default
off; never chosen + work running asks once and saves the answer. X arrives through `AppLifecycleListener.onExitRequested`
(Windows/Linux) and a `performClose` override on macOS (`airclone/window` channel). Optional start in the tray at sign-in:
HKCU Run value written by the runner from its own module path + `--tray` (uninstaller removes it), `SMAppService.mainApp`
on macOS 13+, XDG autostart entry with a quoted, control-char-refusing Exec of the app's own path (AppImage file if
`APPIMAGE`); hidden on MSIX (needs a startupTask + Windows 10 2004 for parameters), Flatpak (Background portal not wired)
and Snap (no package). Single windowed instance on Windows (named mutex + broadcast show) and Linux (GApplication), headless
runs excluded. Scheduler untouched: it keeps ticking because the app stays open. Mobile and web unchanged.

## [2026-10-25] - Store release playbook for agents

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** new `dev/store-release-playbook.md`; `dev/README.md` (router row, checklist pointer, two stale
`release.yml` claims), `docs/store/README.md` (index entry, stale Play-on-tag claims), `dev/google-play-store.md`
(stale `changesNotSentForReview` note), `AGENT.md` (Task Lookup rows), this changelog.
**Database/API Changes:** None
**Summary:** A linear playbook a lower-tier agent can follow to ship one version to GitHub, Docker, Play, the Microsoft
Store and both Apple stores. It has a who-may-press table, a NEVER list, preflight checks, and 16 phases with exact
commands, checks and STOP points. It also covers known traps and gives a report template. Every workflow input and mode
was checked against the `.yml` source. Fixed in place: the Play 500-byte check and the open-testing verify step live in
`publish-play.yml`, not `release.yml` (since v0.8.3, a tag uploads nothing to Play). No workflow or code changed.

## [2026-10-25] - Scheduled runs never overlap (#55); stall watchdog replaces the 6 h cap (#54)

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** new `app/lib/src/state/task_run_gate.dart`, `scheduler_controller.dart`, `jobs_controller.dart`,
`rclone/models/job.dart` (`work`), `headless/headless_runner.dart`, `windows_task_scheduler.dart`, `ui/tasks_panel.dart`,
`ui/photo_backup_section.dart`; tests `task_run_gate_test.dart`, `headless_overlap_test.dart` (new), `scheduler_tick_test.dart`,
`scheduler_empty_source_test.dart`, `task_history_test.dart`, `reconcile_exec_test.dart`, `due_runner_task_test.dart`,
`windows_task_scheduler_test.dart`, `headless_args_test.dart`; docs/guide/scheduling.md, wiki/features/feat-scheduling.md (§5.6),
wiki/core/07-state-context.md, 10-external-integrations.md, 14-performance-standards.md;
dev/archive-plans/overlapping-runs-and-stall-watchdog-plan.md.
**Database/API Changes:** None. Lock files under `<app support>/run-locks/`; Windows task Description gains `[airclone-def:<hash>]`.
**Summary:** (#55) One run in flight per task across the tick, Run now, photo backup and every headless wake: an exclusive
OS file lock per task (cross-process) plus an IsolateNameServer name (same-process engines on Android), and `TaskRunGate`
mapping task id → local job, released when the real job ends. Run now on a running task shows a SnackBar. A due task still
running is skipped without stamping lastRun (runs once when the earlier run ends), shown in Saved tasks or as headless
`[SKIP]`, exit 0. (#54) `recordRunOutcome` stops a run after 60 min without progress (bytes or engine work) and records why;
the outer cap is 72 h in the GUI, headless default and both Windows XMLs (PT72H). Reconcile rewrites a registered entry whose
definition stamp differs, once; an unreadable definition is left alone. Android/iOS budgets unchanged.

## [2026-10-12] - v0.28.0: edit saved tasks (#51); iOS background time, screen-on, BGTaskScheduler (#52)

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `app/lib/src/ui/tasks_panel.dart` (`editTask`, `promptTaskName`), `app/lib/src/state/tasks_controller.dart`
(`copyWith` endpoints), new `app/lib/src/state/ios_background.dart`, `scheduling_policy.dart` + `registration_policy.dart`
(iOS = background/sharedPoller, iOS wording), `home_screen.dart`, `settings_screen.dart`, `app/ios/Runner/AppDelegate.swift`,
`Info.plist` (UIBackgroundModes processing, BGTaskSchedulerPermittedIdentifiers), docs/guide/platforms.md, `dev/releases/v0.28.0.md`.
**Database/API Changes:** None.
**Summary:** Reddit (iOS): saved syncs can't be edited; no background sync. (#51) Edit reuses From/To picker (seeded by
longest remote-fs prefix), options dialog (`initial:`) and name prompt; keeps id/schedule/history; backups rename only.
(#52) While jobs are queued/running iOS holds `beginBackgroundTask` and optionally `isIdleTimerDisabled` (setting, default
on). Scheduling enabled on iOS: `BGProcessingTaskRequest` (`com.gigaionllc.airclone.due`, network required, earliest =
poll cadence) re-armed per run; a run starts a headless FlutterEngine on `androidWorkEntrypoint` over the `airclone/work_bg`
contract (start/log/done) like DueTasksWorker.kt, skipped when the app is active. librclone Finalize is only `runtime.GC()`,
so a background engine beside a suspended app is safe. Not testable without a device; CI compiles it.

## [2026-10-12] - v0.27.0: iOS opens documents in Quick Look; Share in the file menu (#49)

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `app/ios/Runner/AppDelegate.swift` (airclone/native channel, `quickLook`), `app/lib/src/state/open_external.dart`,
`app/lib/src/ui/{context_menu,browser_pane,preview_dialog,media_preview,quick_look}.dart`, docs/guide, `dev/releases/v0.27.0.md`, `app/pubspec.yaml` (0.27.0+159).
**Database/API Changes:** None.
**Summary:** Reddit (iOS): docx/xlsx don't open; wants a share option. `canOpenExternally` now includes iOS; `handOffToOs`
view on iOS calls a new native `quickLook` method (QLPreviewController, scene-aware top VC) and falls back to the share
sheet when `canPreview` is false. Label is `Open in Quick Look` on iOS (`openExternallyLabel`). New `FileMenuAction.share`
(phones, not Android TV). iOS local files no longer get the desktop-only `Open with default app`. Android/desktop unchanged.

## [2026-10-11] - v0.26.0: iOS streams previews; full Clear cache; mobile export, iOS download, Home button (#44-#47)

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `packages/airclone_rc/lib/src/librclone_object_server.dart`, `dev/ios/librclone_ios.go`,
`app/lib/src/state/{cache_crypto,engine_controller,open_external,download_settings}.dart`,
`app/lib/src/ui/{config_export_dialog,settings_screen,mobile_home}.dart`, `app/pubspec.yaml` (share_plus; 0.26.0+158),
new `packages/airclone_rc/test/object_cache_prune_test.dart`, `librclone_integration_test.dart`, docs/guide, `dev/releases/v0.26.0.md`.
**Database/API Changes:** None.
**Summary:** Reddit (iOS): app data over 7 GB, wants streaming, a Home button, and Export File Config does nothing.
(#45) The in-process engine's object bridge copied every previewed/thumbnailed object in full into `tmp/<sha1>` and
never deleted it; Clear cache missed it. Now the iOS librclone includes `cmd/serve/http` and the bridge proxies Range
requests to a per-remote `serve/start type=http` (loopback, per-session Basic auth; `vfs/forget` + one retry on 404 for
files newer than the dir cache). Without serve (desktop librclone) it falls back to the copy, now in
`Caches/airclone_preview` capped at 1 GB / 1 day (`pruneCache`). Clear cache counts and clears all four cache dirs
plus the legacy `tmp/<sha1>` files, which are also swept at engine start. Verified with a locally built
Windows DLL from `librclone_ios.go`: integration suite 10/10, streaming leaves the cache empty; fallback passes on
the stock DLL. (#44) `getSaveLocation` is desktop-only and threw outside the dialog's try; phones now write to the
share stage and open the share sheet (`share_plus`; iOS `handOffToOs(share)` also fixes Share report). (#46) iOS
Download goes to Documents/Downloads. (#47) Home button in the mobile header; re-tapping Files goes home.

## [2026-10-11] - v0.25.2: AppImage prefers newer system copies of plugin-facing libraries (#42)

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `dev/linux/build-appimage.sh`, new `dev/linux/{prefer-system-groups,check-shadowing,check-appimage-deps,mpv-probe}.py`,
`.github/workflows/{linux-runner,release}.yml` (patchelf), `dev/releases/v0.25.2.md`, `app/pubspec.yaml` (0.25.2+157).
**Database/API Changes:** None.
**Summary:** Reddit (Arch, v0.25.1 AppImage): opening a video froze the app; log showed the ALSA PipeWire plugin
failing on `pw_log_topic_register`. Same class as #38. A scan (`check-shadowing.py`) with a desktop's plugins
installed found 35/46/55 system plugins (Arch/Fedora/Debian 13; Ubuntu 24.04: 0) unable to load, all via the bundled
libpipewire 1.0, GLib and librsvg. An Arch PipeWire session confirmed mpv's pipewire/alsa/jack outputs fail as shipped
and work without our libpipewire/libpulse/libjack; video outputs and hwdec matched Arch's own mpv (no real GPU, freeze
itself not reproduced). Fix: seeds (libwayland x3, libpipewire, libjack, GLib x5, librsvg, libva x4, libvdpau,
libvulkan) plus their whole bundled dependency closure move to `usr/lib/prefer-system/<soname>/` with a version file
and RUNPATH `$ORIGIN/../..`; AppRun uses ours per library only when the system's is absent or older. A first attempt
moved GTK by hand-picked groups and broke startup on all three newer distros (system libpangoft2 beside our libpango);
the closure rule fixes that class. CI `appimage-distros` now also runs the shadowing scan (--strict) and
`check-appimage-deps.py` (missing libraries, --strict; Ubuntu-only compiled-in paths reported) on the AppImage and the
tar.gz. Final run: all four distros start, 0 broken plugins, 0 missing libraries. Runtime is static (no libfuse2).

## [2026-10-11] - v0.25.1: AppImage picks the newer libwayland (#38); cancelled-stream noise dropped (#39)

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `dev/linux/build-appimage.sh`, `.github/workflows/linux-runner.yml`,
`packages/airclone_rc/lib/src/http_rclone_client.dart`, `packages/airclone_rc/test/engine_log_test.dart`,
`docs/guide/troubleshooting.md`, `dev/releases/v0.25.1.md`, `app/pubspec.yaml` (0.25.1+156).
**Database/API Changes:** None.
**Summary:** Reddit (Arch, Intel iGPU): the v0.24.1 AppImage aborted with `No provider of eglGetPlatformDisplayEXT
found`; the tar.gz ran. Checked against Arch's packages: Mesa 26.2.4's `libEGL_mesa.so.0` (built on Wayland 1.26)
imports `wl_display_dispatch_queue_timeout`, `wl_display_create_queue_with_name` and `wl_fixes_interface`, absent
from the Ubuntu 24.04 libwayland-client (1.22) that linuxdeploy put in `usr/lib`, which is searched first. The
libwayland libs stay bundled but move to `usr/lib/fallback-wayland/<soname>/` with a `version` file; AppRun picks,
per library, the newer of the system's and ours (equal keeps the system's, unreadable keeps the system's). The
AppImage needs glibc 2.38, so Ubuntu 24.04 is its floor and has the same 1.22. AppRun's choice was tested in six
cases on Ubuntu 24.04 (WSL). New `appimage-distros` CI job runs the AppImage 20 s under Xvfb in Arch, Fedora,
Debian 13 and Ubuntu 24.04 containers. #39: `isEngineFailureLine` drops lines ending `context canceled` (every
video seek/close); deadline and I/O errors are still kept.

## [2026-10-10] - Problem report: four levels, engine exit recorded, size-aware copy (#36)

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `packages/airclone_rc/lib/src/{engine_exit,http_rclone_client,rclone_log}.dart` (+ export, test),
`app/lib/src/state/{diagnostics,engine_controller,engine_log_bridge}.dart`, `app/lib/src/ui/{app,settings_screen,media_capabilities_dialog}.dart`,
`app/lib/src/{update/update_controller,webui/webui_controller}.dart`, `app/test/{diagnostics,engine_log_bridge}_test.dart`,
`docs/guide/troubleshooting.md`.
**Database/API Changes:** `DiagLevel`/`RcloneLogLevel` are now `notice, warning, error, fatal` (`info` renamed `notice`);
`buildDiagnosticsReport` returns a `DiagnosticsReport` (`.text`, `.summary`) and takes `minLevel`/`maxChars`.
**Summary:** A field report from Android 0.23.1 held one WARN, `no answer from the engine for core/version` /
Connection refused: the rcd child was already gone, almost certainly Android's background killer, but nothing
recorded the exit, so it read like a bug. The client now logs every unexpected exit with its exit code or signal and
uptime (`engine_exit.dart`): Android + SIGKILL is a NOTICE saying it is normal, anything else FATAL; the engine
screen words the restart prompt to match. A non-recovered transport failure waits up to 2 s on the child's exit and is
dropped if the exit explains it. Uncaught framework errors are FATAL. `Copy report` copies everything up to 60,000
chars (GitHub's issue body cap is 65,536), otherwise drops notices, then warnings, then the oldest, and states it in an
`Included:` line and the status text; a menu offers errors-and-fatal or fatal only. Save/Share stay complete.

## [2026-10-10] - v0.24.1 pre-release: unsigned IPA for sideloading (#34)

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `.github/workflows/{release,promote-release}.yml`, `app/lib/src/state/install_source.dart`,
`app/lib/src/ui/settings_screen.dart`, `app/test/install_source_test.dart`, `app/pubspec.yaml` (0.24.1+154),
`dev/releases/v0.24.1.md`, README, `docs/guide/{getting-started,platforms}.md`, `dev/README.md`.
**Database/API Changes:** None.
**Summary:** `release.yml`'s `ios-ipa` job archives iOS unsigned (no Apple secret), asserts the engine symbols are
defined and that there is no signing authority or provisioning profile, and ships `airclone-ios-unsigned.ipa`
(43.5 MB) into `SHA256SUMS`. Its first run reported `_RcloneRPC` missing when it was not: `nm | grep -q` under
pipefail (grep exits early, nm dies of SIGPIPE); the checks now read from variables. iOS reports a copy carrying
`embedded.mobileprovision` as sideloaded, so it gets a text-only update notice (no link: the App Store binary must
not link out). `docker-manifest` pushes only `:X.Y.Z`; `:X.Y` moves with `:latest` on promote. v0.24.1 tagged
(run 38058090796), 18 assets, deliberately left a pre-release: v0.24.0 stays Latest, Docker `:latest`/`:0.24` stay
on 0.24.0, no store or TestFlight action.

## [2026-10-10] - v0.24.0 to every store; replaced 0.23.2 at Microsoft and Apple; TestFlight kept intact

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `app/pubspec.yaml` (0.24.0+153), `dev/releases/v0.24.0.md`, `dev/apple-handoff.md`, this log
**Database/API Changes:** Store state only.
**Summary:** Tag v0.24.0 -> release run 38052043189 green, created as a pre-release; `promote-release.yml` check found
17/17 files and the multi-arch image `ghcr.io/gigaionllc/airclone:0.24.0` (amd64 + arm64, anonymously pullable: the
package inherited the public repo's visibility), then promoted v0.24.0 to Latest and moved `:latest`. Google Play:
beta 153 confirmed, production serves 153 at 100%. Microsoft: `stage` with `delete_pending` cleared the unsubmitted
0.23.2 draft 1152921505702090863 and created **1152921505702093072** (MSIX 0.24.0.0, pricing preserved), NOT
submitted. Apple: build 153 uploaded on both platforms and VALID; added to the public TestFlight group and submitted
for beta review; then the 0.23.2 App Store reviews were cancelled, both versions renamed to 0.24.0 with build 153,
listing refreshed, audit "No gaps", resubmitted (MANUAL). TestFlight 152 and 153 both WAITING_FOR_REVIEW afterwards.

## [2026-10-10] - Interface size setting and AIRCLONE_SCALE (#32); Linux ARM64 (#30) and Docker image (#29)

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** #32: `app/lib/src/state/interface_scale.dart` (new), `app/lib/main.dart`,
`app/lib/src/ui/{app,settings_screen}.dart`, `app/test/interface_scale_test.dart`,
`.github/workflows/linux-screenshot.yml`, `docs/guide/{getting-started,troubleshooting,platforms}.md`.
#29/#30 (PR #31): `.github/workflows/{release,promote-release,docker-image}.yml`, `docker/*`,
`dev/desktop/build-librclone.sh`, `dev/linux/build-{appimage,flatpak}.sh`, `app/lib/src/update/*`, docs.
**Database/API Changes:** None.
**Summary:** #32, from r/rclone: tiny UI on a 4K niri (Wayland) desktop, only fixable through XWayland with
`GDK_SCALE=2`, which doubled the cursor. Desktop builds now install `ScaledFlutterBinding` (scaled view
configuration + pointer packets converted with the scaled ratio) and `MaterialApp.builder` rescales MediaQuery; the
size comes from `AIRCLONE_SCALE` or Settings > Appearance > Interface size (80-250%), read before the first frame.
Proven on the Linux runner via `linux-screenshot.yml`: 100% and 200% screenshots, and a click at the 200% position of
the Settings tab opened Settings. #30/#29 were merged earlier the same day as PR #31: native arm64 Linux builds
(AppImage and Flatpak started on ubuntu-24.04-arm) and a GHCR image smoke-tested on both architectures, whose first
run caught a missing libGLESv2 in the image.

## [2026-10-10] - v0.23.2 sent to all stores; public TestFlight beta kept intact

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `dev/apple-handoff.md` (state table + TestFlight rule), this log
**Database/API Changes:** Store state only.
**Summary:** Release run 38022344836 green, first tag created as a pre-release; `promote-release.yml` check found
14/14 assets, then promoted v0.23.2 to Latest. rclone v1.75.2 in every platform's build log. Google Play: `publish-play`
upload -> beta 152 confirmed, `promote-play` dry run -> `rollout=100` committed, production serves 152 at 100%.
Microsoft: dry run -> `mode=stage` created **1152921505702090863** (MSIX `0.23.2.0`, pricing preserved) - NOT
submitted; press Submit in Partner Center. Apple: iOS 0.23.2 created, listing text, build 152 attached, audit "No
gaps", submitted 05:15Z; macOS build 152 uploaded (VALID in ~6 min), same steps, submitted 05:33Z; both MANUAL. The
public TestFlight beta (build 152) was re-read after the iOS submission and was still WAITING_FOR_REVIEW, so the two
reviews are independent; iOS must not be released until the beta is approved (see apple-handoff.md).

## [2026-10-09] - Releases start as pre-releases; promote-release.yml makes them Latest

**Agent:** Claude Code (Claude Opus 5.5) — `feat/reconnect-remote`
**Files Modified:** `.github/workflows/release.yml`, `.github/workflows/promote-release.yml` (new), `dev/README.md`.
**Database/API Changes:** None.
**Summary:** A tag published the GitHub Release as Latest before any build had attached, so visitors (and, for
v0.23.0, the update check) were pointed at a release with missing files. `release.yml` now always creates a
pre-release; `promote-release.yml` (manual, `check` then `promote`) makes it Latest only when all 14 platform files
are attached and non-empty, with `allow_missing` for a deliberate gap. The app's update check reads
`releases/latest`, which excludes pre-releases, so it offers a version only after promotion.

## [2026-10-09] - "Sign in again": reauthorize an OAuth remote (#27)

**Agent:** Claude Code (Claude Opus 5.5) — `feat/reconnect-remote`
**Files Modified:** `app/lib/src/state/reconnect.dart` (new), `app/lib/src/state/add_remote_controller.dart`,
`app/lib/src/state/console/rclone_commands.dart`,
`app/lib/src/ui/{add_remote_dialog,browser_pane,connection_test_dialog,home_screen,mobile_action_sheets}.dart`,
`app/lib/src/ui/add_remote/{guided_steps,sign_in_step}.dart`; test `app/test/reconnect_remote_test.dart`;
docs `docs/guide/{getting-started,troubleshooting,platforms,console}.md`,
`wiki/features/{feat-add-a-cloud,feat-config-management}.md`.
**Database/API Changes:** None (uses existing `config/update`).
**Summary:** From an iOS user on r/rclone who asked how to reauthorize a token. Edit remote saves non-interactively
and the console refuses `reconnect`, so the only way was to delete and re-add the remote. **Sign in again** (remote ⋯ menu
on desktop and phone, OAuth backends only, plus a button on a browse error or failed Test connection that reads like an
expired sign-in) drives `config/update` with `config_refresh_token=true` and the sign-in method's `config_*` answers and
nothing else, which is what `rclone config reconnect` does. Checked against rclone v1.75.1 with `rc --loopback`: without
the answer, Drive asks "Token already configured - replace it?"; with it the flow goes straight to the auth webserver.
It is an edit, so cancel deletes nothing and returns to the reconnect screen. Follow-up questions (Drive Shared Drive,
OneDrive drive type) use the existing question screens. Not yet tested on a device against a live provider.

## [2026-10-05] - v0.23.0 desktop builds failed on the Web UI; fixed and re-released as v0.23.1

**Agent:** Claude Code (Claude Opus 5.5) — `main`
**Files Modified:** `app/lib/src/native/mpv_access{,_io,_web}.dart` (new),
`app/lib/src/ui/{media_preview,media_capabilities_dialog,tv_player_keys}.dart`, `.github/workflows/ci.yml`,
`app/pubspec.yaml`, `dev/releases/v0.23.{0,1}.md`.
**Database/API Changes:** None.
**Summary:** The v0.23.0 tag built Android only: Windows, macOS, Linux and the Mac App Store lane all compile the
Web UI, and the player code merged in #25 called `NativePlayer.getProperty/setProperty/command`, which media_kit's
web stub lacks. Nothing on the PR compiled for the web, so it went green. The three mpv calls now go through one
conditional-import seam (`mpv_access.dart`, like `native_probes.dart`), and `ci.yml` builds the Web UI on every
push/PR. v0.23.0 was marked pre-release (not Latest) so the update check would not offer a release with no
desktop files; v0.23.1+151 ships the same content.

## [2026-10-04] - Android TV player: remote fixes and a real capability dump, from emulator testing

**Agent:** Claude Code (Claude Opus 5.5) — `feat/search-and-player`
**Files Modified:** `app/lib/src/ui/{tv_video_controls,tv_player_keys,track_picker,media_preview}.dart`,
`app/lib/src/state/{media_tracks,media_capabilities,media_formats}.dart`; tests
`app/test/{tv_video_controls,tv_player_keys,track_picker,media_tracks,media_capabilities,media_formats}_test.dart`,
`app/test/tv_playback_fake.dart`; docs `dev/media-support-matrix.md`, `docs/guide/{browsing,troubleshooting}.md`,
`wiki/core/20-explorer-design.md`.
**Database/API Changes:** None.
**Summary:** Drove the search + player branch on the API 36 Android TV emulator by remote only, with a generated test
library. Fixed: one BACK did two things (Android 16 delivers it as a key event AND a route pop; BACK is now handled
at the PopScope only); a TrueHD default track failed the whole film (no TrueHD decoder on Android; falls back to the
next audio codec and says so); subtitles drawn under the controls (now drawn by the overlay, lifted above the row);
OK-to-pause from a hidden overlay hid the row again (auto-hide armed on the stale playing state); the full-screen focus
surface was a D-pad target (RIGHT/UP from play/pause went nowhere visible); previous/next left focus on the top bar;
LEFT/RIGHT along the row did not restart the auto-hide. A regression test pins an InkWell trap met on the way (a
passed-in FocusNode latches an ancestor's "not traversable" as its own `skipTraversal`). The Media capabilities dump
replaced the Android column of the support matrix: no MXF or raw E-AC-3 demuxer and no RealVideo/Cook decoders, so
`.mxf`, `.eac3`, `.rm`, `.rmvb` left the playable tables; Musepack is present, so `.mpc` joined. The dump no longer
reports subtitle codecs as missing (mpv's decoder list never holds them) and notes that `hwdec` reads `no` on a bare
player. Sidecar `.srt`, embedded subtitles and AC-3/DTS/E-AC-3 track switching verified live. On 2026-10-05: all
12 test videos and 7 audio files play on the TV emulator; a libass spike showed the bundled-font wiring loads but
libass output cannot be judged on an emulator (reverted, notes at `kLibassSubtitles`); and the phone emulator pass
fixed unreadable Subfolders results on a phone (`file_row.dart` `NameWithSubtitle`, `pane_search_box.dart`).

## [2026-10-04] - Pane search: this folder by default, subfolders one step away

**Agent:** Claude Code (Claude Opus 5.5) — `feat/search-scope`
**Files Modified:** `app/lib/src/state/{pane_search,browser_controller}.dart`,
`app/lib/src/ui/{pane_search_box,browser_pane,home_screen,mobile_home,mobile_action_sheets,file_row,context_menu,shortcuts_dialog}.dart`,
`packages/airclone_rc/lib/src/rc_api.dart`; removed `app/lib/src/ui/search_dialog.dart` + its test; tests
`app/test/{pane_search,browser_search_controller,pane_search_box,mobile_search}_test.dart`,
`packages/airclone_rc/test/rc_api_test.dart`; docs `docs/guide/browsing.md`, `wiki/features/feat-file-browser.md`,
`wiki/core/{06-design-system,10-external-integrations}.md`, `dev/android-tv.md`, `dev/plans/search-scope-plan.md`.
**Database/API Changes:** `RcOperations.listAsync` + `RcOperations.parseList` (same `operations/list`, `_async`).
**Summary:** From a Google TV customer who did not find recursive search (it existed, behind a dialog labelled
`Search this folder`). One search box per pane on every shell replaces the desktop Filter box and the Search
dialog: `This folder` filters live (every word in the name), `Subfolders` (scope switch, a fixed
`Search subfolders for "…"` row, or Ctrl+Shift+F) scans the folder once as an async job with Cancel — the old
synchronous recursive list hit the 30 s rpc timeout on big remotes — and re-filters the cached scan as you type.
Results show in the pane with their folder, every action resolves from the hit's full path, flat selection and
select-all are inert on results, crypt skips are reported, navigation resets the scope, Back/Esc step out.
Device pass on a real Google TV still open. 1932 app tests + 127 package tests pass, analyze clean.

---

## [2026-10-04] - Player format support: track pickers, sidecar subtitles, wider formats (branch `feat/player-formats`)

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `app/lib/src/state/{media_capabilities,media_tracks,sidecar_subs}.dart` (new),
`app/lib/src/ui/{media_capabilities_dialog,track_picker}.dart` (new), `app/lib/src/ui/{media_preview,tv_player_keys,
tv_video_controls,preview_dialog,quick_look,browser_pane,home_screen,settings_screen,file_icon,open_external_action}.dart`,
`app/lib/src/state/{media_formats,media_prefs,open_external,thumbnail_service}.dart`, tests (5 new files + 7 extended,
`tv_playback_fake.dart`), `dev/media-support-matrix.md` (new, provisional), `tool/make-test-media.sh` (new, not run),
`dev/plans/player-format-support-plan.md`, `dev/plans/tv-playback-plan.md`, `dev/android-tv.md`, `dev/README.md`,
`docs/guide/{browsing,mount-and-share,platforms,troubleshooting}.md`, `wiki/features/{feat-media-playback,features-index}.md`,
`wiki/core/20-explorer-design.md`, this log
**Database/API Changes:** None. New SharedPreferences keys `media_audio_language`, `media_subtitle_language`.
`packages/airclone_rc` unchanged.
**Summary:** Plan A0.1 + A1-A8 with libass OFF (A0.2 needs a real TV): audio/subtitle pickers on desktop (menu), touch
(sheet) and TV (focus-trapping side panel that holds the overlay), hidden on web; remembered languages as mpv
`alang`/`slang`/`sid=no`; picks re-applied after Retry; image subtitles listed as "can't be shown here" and an
auto-selected one switched off; TV subtitle text 28dp; `.srt/.ass/.ssa/.vtt` sidecars (2 MiB cap, loopback URL only)
`sub-add`ed after start; 14 video + 13 audio extensions (no `.mpc`, `.ts` stays code), heavy containers never
thumbnailed, thumbnail timeouts remembered; desktop Open in another app opens from an active mount; Settings ->
Diagnostics -> Media capabilities (Advanced) dumps libmpv's lists. Verified: analyze clean, 2007 tests pass (+100),
check-docs clean. NOT verified on any device: A0.1 dumps, A0.2, A0.3, the matrix rows, the TV pass - plan Phase 8.

## [2026-10-02] - v0.22.2 live on Apple, in Microsoft certification

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `dev/apple-handoff.md` (state table), `dev/releases/v0.22.2.md` (Where to get it), this log
**Database/API Changes:** Store state only.
**Summary:** Apple approved both platforms; `asc-release` dry runs read PENDING_DEVELOPER_RELEASE, `mode=release`
published iOS and macOS first time (no 500 this round), follow-up dry runs read READY_FOR_SALE. Microsoft: submission
1152921505702016058 (MSIX `0.22.2.0`) submitted by a human, now in Certification. Play production already 149 at 100%.

## [2026-10-01] - v0.22.2 sent to all three stores

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `dev/apple-handoff.md` (state table), this log
**Database/API Changes:** Store state only.
**Summary:** Release run 36799357041 (first through the least-privilege release.yml) green; all 14 assets present with
v0.22.1's names, SHA256SUMS verifies, rclone bundled (Windows/Linux), librclone.dylib in the mac app, app + DMG notarized,
exe + installer Azure-signed. Google Play: `publish-play` upload -> beta 149 confirmed, `promote-play` dry run ->
`rollout=100` committed, production serves 149 at 100%. Microsoft: dry run (last published 1152921505701979502, pricing
Base/advanced) -> `mode=stage` created **1152921505702016058** with MSIX `0.22.2.0`, pricing preserved - NOT submitted;
the tool noted priceId reads Free vs Base live (legacy projection of advanced pricing) - confirm Pricing in Partner Center,
check What's new (cloned), then press Submit. Apple: `asc-release` dry runs showed both lanes free (0.22.1
READY_FOR_SALE); runbook steps 0, 1, 3-7 on both (screenshots skipped - only the Serve dialog changed), build 149 VALID
(iOS within minutes, macOS a few minutes later), audit "No gaps", both submitted, releaseType MANUAL.

## [2026-09-30] - v0.22.2 cut (security hardening)

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `app/pubspec.yaml` (0.22.2+149), `dev/releases/v0.22.2.md`, this log
**Database/API Changes:** None.
**Summary:** Release of the 2026-09 security review fixes (PR #24, squash `125528a`). Coordinator re-review before
merge: app analyze clean + 1907 tests, airclone_rc analyze clean + 127 tests, AppImage tool SHA-256 pins re-checked
against fresh downloads, release.yml staging traced so no failure path drops an asset. First tag through the
restructured release.yml (platform jobs hand `release-<platform>` artifacts to `checksums`) - verify every asset
landed. Store lanes not run; they stay buttons.

## [2026-09-29] - Security review fixes (2026-09 review)

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `app/lib/src/webui/webui_param_guards.dart`, `webui_server.dart`, `webui_rc_policy.dart`,
`app/lib/src/rclone/rclone_engine.dart`, `app/lib/src/state/archive_service.dart`, `serve_controller.dart`,
`app_info.dart`, `app/lib/src/ui/serve_panel.dart`, `settings_screen.dart`, `app/lib/src/update/update_fetch.dart`,
`packages/airclone_rc/lib/src/http_rclone_client.dart`, `.github/workflows/{release,ci,rclone-bump,publish-airclone-rc}.yml`,
`.github/workflows/rclone-bump-body.md`, `.github/dependabot.yml`, `dev/ios/build-librclone-ios.sh`,
`dev/linux/build-appimage.sh`, `app/pubspec.lock`, tests beside each, `docs/guide/{web-ui,mount-and-share,browsing}.md`,
`wiki/core/{10-external-integrations,14-performance-standards}.md`, `dev/README.md`, this log
**Database/API Changes:** Web UI `/api/rc` refuses more parameters (see below); no app API change.
**Summary:** Web UI: every forwarded RC call now refuses options that make rclone run a program on the host
(`ssh`, `bearer_token_command`, `password_command`, `metadata_mapper`, `name_transform command=`, anything else
ending in `command` except sftp's remote-side `server_command`/`*sum_command`), in `parameters`, `_config` and
flat top-level keys, plus on-the-fly/connection-string remotes and JSON-object `fs` in `fs`/`srcFs`/`dstFs`/bisync
paths and wrapper `remote`/`upstreams` (only `:local` and `copy_links` pass - what `listFsFor` sends); an unchanged
saved value passes so editing an ssh-configured remote still works; `/api/object` is `CSP: sandbox` and never renders
HTML/SVG/JS inline. Engine: the newer of managed and bundled rclone runs; below 1.75.1 only archive extract is refused
(Settings warns), the 1.73.5 start floor is unchanged. Serve: fresh loopback serves come with a visible random
password (clear to opt out). iOS librclone 1.75.0 -> 1.75.1 and it is now in the drift check and bump PR. Reaper:
verifies a PID is still an `rclone rcd` of ours before SIGKILL; Linux markers move to `$XDG_RUNTIME_DIR` (old /tmp
markers still reaped under the old lock). CI: release.yml token read-only except `release` and `checksums`
(platform jobs hand `release-<platform>` artifacts to `checksums`, which attaches them), no persisted credentials,
AppImage tools SHA-256 pinned; rclone-bump's `\n` bug; pub.dev OIDC only on a tag-only publish job. Update check:
signed-comment tag matched as a token, release URL restricted to this repo. `pubspec.lock`: 27 patch/minor bumps,
pdfrx/pdfium, mobile_scanner and the major transitive ones deliberately held back. Deferred: Flutter 3.47.5 (repo rule
wants a release.yml dispatch first), L2 Mark-of-the-Web (Office Protected View is a visible change), L3, L5, L6,
L7 keystore/environments/artifact exposure, I3-I8. Verified: app analyze clean + 1907 tests, airclone_rc analyze + 127 tests, Windows release
build, and a headless `--webui` smoke run of that build (engine 1.75.1 up, 18 remotes listed, local listing in both fs forms,
three malicious payloads 403 with nothing created, loopback serve 401 without / 200 with creds, object CSP sandbox, no
orphan rcd after a hard kill).

## [2026-09-28] - v0.22.1 live in all three stores

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `dev/apple-handoff.md` (state table, 500 trap), `dev/releases/v0.22.1.md` (Where to get it), this log
**Database/API Changes:** Store state only.
**Summary:** Apple: `asc-release` dry run showed 0.22.1 PENDING_DEVELOPER_RELEASE on both platforms; `mode=release`
published iOS first time, macOS got HTTP 500 on `/v1/appStoreVersionReleaseRequests`, a dry run confirmed still
pending, one retry -> READY_FOR_SALE. Google Play: `promote-play` dry run -> production already serves 148 at 100%,
no change. Microsoft: `submit-msstore` dry run -> submission 1152921505701979502 (MSIX `0.22.1.0`, in Certification
on 2026-09-26) is now the last published submission, nothing pending, advanced pricing intact (`priceId Base`).

## [2026-09-25] - v0.22.1 sent to all three stores

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `dev/apple-handoff.md` (state table), this log
**Database/API Changes:** Store state only.
**Summary:** Google Play: `publish-play` upload → beta 148 confirmed, then `promote-play` dry run →
`rollout=100` → production serves 148 at 100%. Microsoft: dry run showed 0.22.0's submission
1152921505701946719 already PUBLISHED and nothing pending, so a plain `mode=stage` (no
`delete_pending`) created **1152921505701979502** holding MSIX `0.22.1.0`, pricing preserved — NOT
submitted; a human presses Submit in Partner Center, and its What's new is cloned from the previous
submission, so check it first. Apple: `asc-release` dry run showed 0.22.0 READY_FOR_SALE on both, so the
lane was free; runbook steps 0–7 on both platforms (screenshots skipped, UI unchanged on Apple), build
148 VALID within ~4 min of upload, audit "No gaps", submitted 23:43Z, WAITING_FOR_REVIEW, releaseType
MANUAL. Gotcha for the next poller: ERE `+` in `grep -c` without `-E` never matches, so a
"wait until VALID" loop spun 20 minutes after both builds were already VALID.

## [2026-09-25] - v0.22.1: TV ⏪/⏩ skip repeatedly, and hold to scan

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** `app/lib/src/ui/tv_player_keys.dart`, `app/lib/src/ui/tv_video_controls.dart`,
`app/test/tv_playback_fake.dart`, `app/test/tv_player_keys_test.dart`,
`app/test/tv_video_controls_test.dart`, `app/pubspec.yaml` (0.22.1+148), `dev/releases/v0.22.1.md`,
`dev/android-tv.md`, `wiki/features/feat-media-playback.md`
**Database/API Changes:** None
**Summary:** Field report on v0.22.0: the on-screen ⏩ skipped once, then "returns to the Play button".
`seekBy` switched browsing → scrubbing, which hands focus to the video surface, so the next OK was
play/pause and focus went back to Play; a held OK's repeats toggled playback over and over. `seekBy` now
keeps browsing mode; ⏪/⏩ (buttons via `_TvSeekHold`, and the media keys) are a hold — tap = 30s, held
past 400ms scans with acceleration, one seek on release, 1.2s watchdog for a lost key-up; OK/⏯ repeats
are swallowed. Mutation (old scrubbing switch) turns 3 new tests RED. Known, left alone: after a scrub
commits while playing, the overlay does not auto-hide until the next key (pre-existing).

## [2026-09-23] - Docs: a per-platform feature checklist, linked prominently from the README

**Agent:** Claude Code (Claude Opus 5.5)
**Files Modified:** new `docs/guide/platforms.md`; `README.md` (header link, new "What works on each
platform" section, Downloads note, Documentation row); `docs/guide/README.md` (the partial
five-column capability table replaced by a pointer to the new page, plus an index row)
**Database/API Changes:** None
**Summary:** One page now lists every feature across ten builds (Windows, MS Store, macOS, Mac App
Store, Linux, Flatpak, Android Play/APK, Android TV, iPhone/iPad), marks the Advanced-mode ones, and
explains each gap as "the platform can't", "the store forbids it" or "not built yet". Every cell was
checked against the gates in code (`HostPlatform`, `build_flavor.dart`, `mount_policy`,
`serve_policy`, `scheduling_policy`, `native_actions_policy`, `install_source`, `advancedModeProvider`).
The page gives the INTENDED behaviour, so two cells are currently wrong in the app: Mount and Serve
still show on an Android tablet or iPad in the desktop layout (no platform gate), and the Mac App
Store build still offers an rclone engine update (`isStoreManaged()` covers only MSIX + Flathub).

## [2026-09-21] - TV playback: the remote can run the player, and the buttons were never the problem

**Agent:** Claude Opus 5 - `feat/tv-playback-remote`
**Files Modified:** new `ui/tv_player_keys.dart`, `ui/tv_video_controls.dart`,
`ui/tv_now_playing.dart`; `ui/media_preview.dart` (TV branches for both surfaces, `title`, the
shared clock), `ui/preview_dialog.dart` (+`isAudioPreview`/`isVideoPreview`), `ui/quick_look.dart`
(+`sameKindNeighbour`); `dev/android-tv.md` (the gap above it closed, plus the key table),
new `wiki/features/feat-media-playback.md` + the features index, new
`dev/plans/tv-playback-plan.md`. Five new test files (`tv_player_keys_test.dart`,
`tv_video_controls_test.dart`, `tv_now_playing_test.dart`, `same_kind_siblings_test.dart`,
`tv_playback_fake.dart`).
**Database/API Changes:** none. No new dependencies, no pubspec changes beyond the version bump.
**Summary:** A Google TV user reported that they could not change track in the music player, nor
seek in a video. The video half was a total gap — `AdaptiveVideoControls` routes Android to
media_kit's touch controls, which have no key handling and appear only from `onTap`. The music half
was not a missing feature at all: the skip buttons shipped in v0.8.0 and production was already
serving them. Both halves were the same missing thing, and it was the KEYS. 1828 app tests (from
1777), analyze and format clean.

**Five things worth keeping**

1. **Do not reason about "is this fix live?" from a version number.** The music buttons were
   assumed missing from production. They were not: `git merge-base --is-ancestor 2a26933 v0.13.8`
   is YES, and Play serves 143 = v0.13.8. The tags in this repo are **not chronological** —
   v0.13.9 was cut ten days after v0.8.0 — so the number tells you nothing. Use `merge-base`, and
   read `store-feedback.yml` for what Play actually serves.
2. **A probe that cannot render looks exactly like a key that was not delivered.** The first two
   spike runs reported every transport key as undelivered — including the D-pad, which
   demonstrably works in the shipping shell. The cause was the probe: a fresh Flutter *debug* app
   never produced a first frame on the TV image, so `InputDispatcher` logged "no window has focus"
   and ANR-killed it. Airclone's own build renders on that AVD. Gate any rig on a focused window
   and re-check the process is alive after every key, and keep the D-pad codes in as a control.
3. **Rule 9 caught me, on my own build.** `flutter build apk --debug ... 2>&1 | tail -6` discarded
   both the Gradle error and the exit code, so the wrapper reported success — and a full emulator
   session was then spent driving a **v0.7.0** APK left on the AVD, old enough to predate the skip
   buttons. The "old audio card with no skip buttons" screenshot was not evidence about this work
   at all. Never pipe a build through `tail`.
4. **A layout tested at the wrong size fits.** `TvNowPlaying` overflowed by 7px at real television
   metrics: a 1080p set reports **960x540dp** at xhdpi and `tvOverscan` takes 27dp off each end, so
   the screen has **486dp** of height, not 540. Every size in that file is now derived from the
   constraints. Same mistake as the fixed-width dialogs that clipped their own buttons on a phone.
5. **A passing test can pass for the wrong reason.** The first coalescing test survived a mutation
   that removed the debounce entirely, because ten presses fired back-to-back collapse even at zero
   delay — each press cancels the pending commit. The fix was to pump BETWEEN presses. Four
   mutations are confirmed red; shrinking `commitDelay` is deliberately not one of them, because
   the tests scale with the constant and pinning 350ms would pin a tuning, not a behaviour.

**Known limitation:** verified by tests and by an emulator measurement of key delivery, **not** on a
physical television, and the local Android build could not be used to check the wiring end to end
(a guava/`ListenableFuture` compile-classpath conflict that CI does not have). Said plainly in
`dev/releases/v0.22.0.md` rather than implied away.

## [2026-09-20] - Add a cloud: guided by default, and rclone 1.75 made half the plan unnecessary

**Agent:** Claude Opus 5 - `feat/guided-remote-setup` (PR #20)
**Files Modified:** new `state/remote_setup_recipes.dart`, `ui/add_remote/` (5 files),
`packages/airclone_rc/lib/src/oauth_flow.dart`; rewritten `state/add_remote_controller.dart` and
`ui/add_remote_dialog.dart`; `http_rclone_client.dart` (+`AuthUrlObserver`), `models/provider.dart`
(+`Provider` gating), `AndroidManifest.xml` (browser `<queries>`), `MacAppStore.entitlements`
(comment), `feat-add-a-cloud.md` (new) + three doc indexes + the backlog. Six new test files, two
captured fixtures, the probe harnesses under `dev/plans/fd2-probe/`.
**Database/API Changes:** none. New RC methods consumed: `config/oauthstatus`, `config/oauthstop`
(rclone 1.75+), with the pre-1.75 path kept.
**Summary:** Adding storage is now a guided flow by default — ten curated tiles, hand-written
essentials for the backends rclone asks nothing about, and OAuth as a real screen — with the old
option form intact behind Advanced. Both are one driver over rclone's own interactive config
machine. 1771 app tests (from 1684) and 91 package tests pass.

**Four things worth keeping**

1. **Reading the source pinned to the wrong version cost a whole subsystem.** §2.1 of the plan was
   read from rclone **1.74.4**; the app ships against **1.75.1**. 1.75 added `config/oauthstatus`
   and `config/oauthstop`, which hand over the sign-in URL and cancel it as first-class RC methods.
   The plan had instead designed a way to *scrape* that URL out of the engine's stderr through a
   pipe — and a full day's verification proving that mechanism works on POSIX and, on Windows,
   silently **destroys** the engine's logging. All of it was unnecessary. Read the source for the
   version you ship, and when a design needs something heroic, check whether the dependency has
   since grown a way to just ask.

2. **`opt.all: true` was the whole reason this felt like an interrogation.** It makes rclone walk
   every option as a separate question, and only non-empty values count as pre-answered — so every
   field left blank in the form came straight back as a question. Dropping it is most of what made
   the flow guided. The other half is that rclone strips `config_*` answers before saving and
   rebuilds its answer map from `parameters` on every call, so an ephemeral answer given once is
   forgotten two steps later and must be re-sent every time. Passwords are the exact opposite and
   must never be.

3. **`config/delete` cannot tell you it failed.** It calls rclone's `DeleteRemote`, which is `void`;
   deleting a section that is not there is a silent no-op, and `SaveConfig()` swallows its own error
   after retrying. It answers `200` whether it deleted the remote, deleted nothing, or could not
   write the file. Cancelling a half-finished sign-in therefore re-reads the config and says so if
   the remote survived. Rule 9, one level down: the status code is not evidence the thing happened.

4. **The widget tests found two layout bugs that no amount of reading would have.** The curated tile
   overflowed by 73 px at phone width and the select's escape hatch by 11 px. Screen capture is
   impossible from this session, so layout is verified at 375 dp by widget test — and it works.
   Separately, a unicode escape written into a source file arrived as a **literal NUL byte**, which
   is AGENT.md rule 18 happening again; it was caught by `od -c`, replaced with index-based dropdown
   values, and every touched file was then scanned for NUL and backspace bytes.

**Still open:** the security-focused adversarial review the plan gates merge on (user-triggered), and
a manual pass on real Google/Backblaze accounts across Windows, Android and iOS. Nothing is
committed.

## [2026-09-20] - v0.20.0: the engine layer became a package, and told on itself

**Agent:** Claude Opus 5 - `refactor/airclone-rc-package`, `feat/airclone-rc-typed-api`,
`fix/package-redacts-its-own-credentials`, `chore/pub-publish-prep`, `release/v0.20.0`
(PRs #7, #8, #9, #12, #13, #14)
**Files Modified:** new `packages/airclone_rc/` (the whole rclone transport layer, moved with
`git mv`: `RcloneClient`, `HttpRcloneClient`, `FfiRcloneClient`, `LibrcloneObjectServer`,
`WindowsChildJob`, the wire models, plus new `rc_api.dart`, `rc_options.dart`,
`log_redaction.dart`, `rclone_log.dart`, `platform.dart`); ~56 app files re-pointed at it;
new `app/lib/src/state/engine_log_bridge.dart`; new `app/integration_test/typed_engine_smoke_test.dart`;
new `.github/workflows/windows-runner.yml` and `publish-airclone-rc.yml`; `ci.yml` (a
`package-airclone-rc` job); `librclone.yml`, `ios-verify.yml`, `mas-verify.yml` (`paths:`);
`tool/check-workflows.py`; `wiki/core/04`, `wiki/core/08`, `AGENT.md`, `dev/README.md`,
`dev/plans/airclone-rc-*`, `dev/releases/v0.20.0.md`; `app/pubspec.yaml` (0.20.0+145).
**Database/API Changes:** none in the app. New public API in the package (`RcApi` and its eight
namespaces, `RcOptions`, `redactEngineLine`); `HttpRcloneClient` gained a REQUIRED `instanceTag`.

**Four things worth keeping**

1. **Making code reusable is how you find out what it assumed.** The orphan-`rcd` reaper killed
   PIDs from temp files named `airclone_rcd_*`. Correct while Airclone was the only program
   doing it; the moment a second app used the package, each would have killed the other's live
   engine mid-copy. `instanceTag` is required with no default, so a host cannot inherit the
   hazard by forgetting. Two more of the same shape: the package handed RAW engine lines to a
   host's sink (rclone announces the rc password from the environment at `-vv`, three lines
   before it serves a request), and `operations/list` reported "the answer had no listing" as
   "the folder is empty" - which is what let a copy overwrite a file without asking, and is
   also what a crypt remote with the wrong `password2` returns.

2. **A green run badge is not a green job, and a fake is not an engine.** Every app test answers
   `rpc` with a fake - 1686 of them in a minute, and none can tell you whether app, package and
   a real rclone still fit together. `windows-runner.yml` now boots the REAL app on a
   windows-latest runner and asserts engine start, typed rc calls, app state and rendered
   widgets; `package-airclone-rc` downloads the pinned rclone, checksum-verified, and drives
   the spawned engine live. Both were proven on real runners before being called wired - see
   point 4.

3. **`yaml.safe_load` accepts what GitHub rejects.** An edit script run twice left two `with:`
   blocks on one step. Every local gate passed, because PyYAML silently keeps the last
   duplicate key; GitHub rejected the whole file and reported it the way `check-workflows.py`'s
   docstring already described - a `push`-triggered run named after the file PATH, no logs.
   The script now parses with a loader that treats a duplicate key as the error YAML says it
   is, and it earned its keep within the hour, on someone else's seven inserted `with:` blocks.

4. **`workflow_dispatch` cannot reach a workflow that is not on the default branch yet.** So a
   new workflow cannot be run on the branch that introduces it, and "it will work when you need
   it" is not a claim to make about a publishing workflow. Both new workflows were proven by
   temporarily pasting the job into `ci.yml` (which IS dispatchable), dispatching once, and
   deleting it in the next commit. For the publish copy the publish step was `if: false`, not
   merely ref-guarded.

## [2026-09-20] - The actions are pinned, and the run badges were lying

**Agent:** Claude Opus 5 - `main`
**Files Modified:** all 13 workflows calling a third-party action, `.github/dependabot.yml` (new),
`AGENT.md` (Core Development Rule 19 + the workflow row), `dev/README.md` (pinning policy, six
missing workflow rows, `ci.yml`'s job count).
**Database/API Changes:** none. Repository: Dependabot enabled for `github-actions`; its first
grouped pull request (#10, six first-party majors) reviewed and merged; a throwaway pull request
(#11) opened and closed to exercise the CLA gate.
**Summary:** Third-party actions are pinned by commit SHA, Dependabot keeps them fresh, and checking
CI job-by-job rather than by run badge found a job that had been failing for five days.

**Three things worth keeping**

1. **A run badge is not a job result.** `285dfe2` reported six green runs and one red. At job level
   there were two failures: the red was a macOS runner flake (it passed on a rerun and on a
   contemporaneous pull request carrying the same code), and the second was `popout` in
   `linux-runner.yml`, which carries `continue-on-error: true` and had therefore failed on **every
   push to main since 2026-09-15** while every badge stayed green. Rule 9 already distrusted a green
   step; it applies to the badge above it too. `gh run view <id> --json jobs` is the honest view.
2. **`pull_request_target` runs the BASE branch's workflow file, so a change to `cla.yml` cannot be
   proven before it is merged.** Bumping `actions/checkout` v5 -> v7 inside it mattered, because v7
   now refuses to check out fork pull request code under exactly that trigger. Our call site is
   immune (it has no `ref:` - it takes the trusted base), but the bump's own pull request was
   checked by the OLD file and proved nothing. The way to close that is a throwaway pull request
   built entirely through the git API - an empty commit against main's own tree, then a ref, then
   `gh pr create` - which never touches the shared working tree other agents are using.
3. **Pinning a SHA can drop meaning as well as risk.** `dtolnay/rust-toolchain` chooses the toolchain
   by which BRANCH you reference, each branch's `action.yml` defaulting the input to its own name.
   Pinning the `stable` head keeps `default: stable`, so nothing broke - but the ref no longer tells
   a reader what gets installed, and `master` and the lone `v1` tag declare that input required with
   no default. Every call site now passes `with: { toolchain: stable }`, and Dependabot is told to
   leave that one alone, since it would resolve the pin backwards onto the tag.

## [2026-09-19] - Contributions become Gigaion's, and the actions beside our keys stop floating

**Agent:** Claude Opus 5 - `main`
**Files Modified:** `CLA.md`, `CLA-CORPORATE.md`, `CONTRIBUTING.md` (new),
`.github/workflows/cla.yml` (new), `tool/cla_check.py` + `tool/test_cla_check.py` (new),
`.github/workflows/ci.yml`, `tool/check-docs.py`, `README.md`, `AGENT.md`,
`wiki/core/00-system-index.md`, then all 13 workflows that call a third-party action,
`.github/dependabot.yml` (new) and `dev/README.md`.
**Database/API Changes:** none in the app. Repository settings: private vulnerability reporting
enabled; two rulesets added - `main` now requires the `Airclone CLA` status, and `cla-signatures`
refuses deletion and non-fast-forward with no bypass.
**Summary:** Every outside contributor now assigns their copyright to Gigaion before a pull request
can merge, checked by our own script, and every third-party action is pinned to a commit SHA.

**Two things worth keeping**

1. **A licence cannot defend code it does not own.** GitHub's terms make an unaccompanied
   contribution inbound=outbound, which here means AGPLv3 and nothing more - enough to put the App
   Store builds at risk, since we can ship there only while one party holds every copyright.
   `CLA.md` is therefore an assignment, in the present tense, with a tiered fallback for
   jurisdictions where an assignment cannot take effect, and a licence back so contributors keep
   the right to reuse their own work. The check is `tool/cla_check.py` (stdlib only, 25 tests in
   the `docs` job): it requires every commit author rather than the opener, fails closed on
   unlinked commit emails, and records each signature on the orphan `cla-signatures` branch with a
   permalink to the exact text signed.
2. **A version tag is a pointer its owner can repoint.** `subosito/flutter-action@v2` resolved to
   whatever that tag pointed at on the morning of the run, in jobs that also hold the Azure signing
   credentials, the Play service account and the Apple identities - and a retagged action is how
   the best-known CI supply-chain compromise of March 2025 reached thousands of repositories at
   once. All four third-party actions are now pinned to a full commit SHA, with the version in a
   trailing comment. `dtolnay/rust-toolchain` also gained `with: { toolchain: stable }` at every
   call site - not because the pin broke it. That action ships one branch per toolchain, and each
   branch's `action.yml` carries its own default for the input, so pinning the `stable` branch HEAD
   brought `default: stable` along with it. What a SHA drops is the ref NAME telling a reader which
   toolchain the job installs - and both `master` and the repo's lone `v1` tag declare that input
   required with no default, so the day someone moves the pin there, an unstated toolchain becomes
   an exit 1. The input says it out loud instead.

## [2026-09-19] - v0.13.8 sent to all three app stores

**Agent:** Claude Opus 5 - `main`
**Files Modified:** `dev/apple-handoff.md` (state table), `dev/releases/v0.13.8.md` (store line).
**Database/API Changes:** none. Store-side only, all from the existing workflows:
- **Apple:** 0.13.8 created, build 143 attached, and submitted on both platforms. Now
  WAITING_FOR_REVIEW with releaseType MANUAL.
- **Google Play:** code 143 went to open testing, then production at 100%.
- **Microsoft Store:** Microsoft Store submission `1152921505701934161` is STAGED and waits for a
  human to press Submit in Partner Center.

**One thing worth keeping**

1. **A tag ships to no store, and each lane has a step that nothing does implicitly.** The
   2026-09-16 attempt failed on two of them. Apple had no version record, because
   `asc-submit-review.yml` only submits what `asc-version.yml -f mode=create` made. Microsoft ran
   `mode=submit`, which `store_submit.py` rightly refuses for the advanced-pricing product. Dry-run
   every store first (`asc-release` / `submit-msstore` / `publish-play` / `promote-play`). They read
   real state and write nothing.

## [2026-09-19] - v0.13.9: a remembered drive letter never survived a restart

**Agent:** Claude Opus 5 - `main`
**Files Modified:** `state/mount_letters.dart`, `ui/mount_panel.dart`, `test/mount_letters_test.dart`,
`test/mount_point_dialog_test.dart`.
**Database/API Changes:** none - the `mount_letters_v1` preference is unchanged.

**One thing worth keeping**

1. **An async-loaded `Notifier` reads as EMPTY until it loads, and empty is not the same as "none".**
   `MountLetters.build()` returned `{}` and filled in from SharedPreferences later. Nothing warmed it,
   so after a restart the first reader was the mount dialog, on the remote pick that needed a pin. It
   saw no pin, unticked the box, and the Mount that followed called `forget` and erased the stored pin.
   The unit tests never restarted anything (one container, write then read), so they could not see
   it. The fix is the `TasksController.ready` pattern: writes wait for the load, and the one reader
   that acts on the answer re-checks once it lands. Check other build()-returns-empty stores with the
   same shape before trusting what they say in their first microtasks.

## [2026-09-15] - v0.13.8: a self-updater, and a crash that was never ours

**Agent:** Claude Opus 5 - `main`
**Files Modified:** new `update/` (minisign, sums, version_compare, self_update_target,
update_trust, update_fetch, update_controller, install_appimage, install_windows), new
`headless/update_cli.dart`, `ui/settings_screen.dart`, `ui/popout_image_args.dart`, all three native
runners, `release.yml` (a `checksums` job), new `dev/linux/test-popout.sh` + `patch-dmw.py` +
`popout_control_main.dart`, new `dev/update/signing-key-setup.md`, `dev/plans/self-update-plan.md`.
**Database/API Changes:** releases now carry `SHA256SUMS` (signed once `MINISIGN_SECRET_KEY` exists
- it does not yet, so the updater is inert by design). iOS and macOS 0.13.3 released to the App
Stores; issue #5 closed.

**Four things worth keeping**

1. **A user report is not a diagnosis, and a control app is.** "Closing a pop-out window closes the
   whole app" looked like ours. `dev/linux/test-popout.sh` builds a bare `flutter create` app whose
   ONLY dependency is desktop_multi_window and kills it the same way - so the fix was to stop
   offering pop-out on Linux, not to hunt through our code. The same harness tried a PATCHED plugin:
   it hangs instead of crashing (exit 124, not a signal), which is why there is no fork. Read the
   exit code before calling something dead.
2. **The updater's order is the design.** Signature over the manifest FIRST, then the release tag
   inside the signed comment (so an old but genuine manifest cannot be replayed), then the hash for
   THIS asset looked up BY NAME (so one platform's build cannot install as another's), then a
   streamed download hashed as it arrives. Every refusal deletes what it wrote.
   `update_fetch_test.dart` drives a server that lies in eight ways.
3. **Test fixtures must not come from the code under test.** The minisign fixture is generated in
   Python (`dev/update/make-test-fixture.py`), verified by the Dart implementation, and checked by
   the real `minisign` binary in CI. Three implementations agree or the test means nothing.
4. **CI harnesses fail for their own reasons.** This batch alone: `xdotool` exiting 1 when it finds
   nothing ended a step ON SUCCESS under `bash -e`; `wait` on a killed process returned 143;
   capturing the output of a command that is SUPPOSED to exit 1 ended a step before its code could
   be read; a control step ran before the step installing its tools; and a rewrite dropped a
   `timeout`, so one hung app ate a 40-minute job budget and the verdict with it. Bound every run,
   and read the failure before believing what it says failed.

**Still a person's job:** the release signing key (`dev/update/signing-key-setup.md`). Until it
exists the updater refuses to install anything, which is the safe half of not having one.

## [2026-09-14] - v0.13.7: nobody could type on Linux, and how that was proved

**Agent:** Claude Opus 5 - `main`
**Files Modified:** `state/window_backdrop.dart`, `linux/runner/my_application.cc`,
`macos/Runner/AppDelegate.swift`, `macos/Runner/MainFlutterWindow.swift`, new `ui/input_log.dart`,
new `state/build_kind.dart`, new `update/` (minisign, sums, version_compare, self_update_target,
update_trust, update_fetch), new `dev/linux/test-keyboard.sh` + `keycontrol_main.dart` +
`keycontrol_acrylic_main.dart`, new `dev/macos/test-webui-window.sh`, new
`.github/workflows/macos-runner.yml`, `linux-runner.yml`, `release.yml`, the Flatpak manifest.
**Database/API Changes:** Flatpak runtime 48 -> 50. release.yml now publishes `SHA256SUMS`
(+ `.minisig` when `secrets.MINISIGN_SECRET_KEY` exists - it does not yet).

**Five things worth not rediscovering**

1. **flutter_acrylic cost every Linux user their keyboard.** Its Linux `SetEffect` does
   `gtk_widget_hide` on the WINDOW AND THE VIEW and then shows them again; a hidden widget stops
   being the toplevel's focus widget, and nothing gives that back. Airclone called it at startup,
   so from v0.10.0 the app could be clicked but not typed into - anywhere. Clicks kept working
   because a click goes by position, not focus, which is exactly why it looked like a WSL problem.
   On Linux the plugin could never do anything useful anyway: mica and acrylic are Windows 11
   effects and everything else resolves to `disabled`.
2. **The proof came from a control, not from reasoning.** `dev/linux/test-keyboard.sh` runs the
   real binary on Xvfb, types with XTEST and reads the app's own `--log-input` lines. The number
   that mattered was the comparison: stock Flutter app 8 key events, stock app + flutter_acrylic 0,
   Airclone 0, Airclone after the fix 8. An earlier version of that harness compared SCREENSHOTS
   and reported "typing did not reach the app" while measuring zero pixels of change on an IDLE
   app - it could not capture the GL surface at all. **A measurement that cannot see the working
   case cannot report on the broken one.**
3. **`--webui` opened a window on both desktops, for two different reasons.** On Linux
   `fl_register_plugins` shows it (flutter_acrylic's registrar ends in `gtk_widget_show`), so not
   connecting "first-frame" was never enough. On macOS the window comes from the nib - and HIDING
   it there is wrong too, because AppKit loads the content view lazily and the engine lives in
   that view: a hidden window is an app that never runs. macOS now starts a headless engine
   (`allowHeadlessExecution`) and builds no window at all. `--version` on macOS never answered
   before this, for the same reason; Swift answers it now, as C++ does on Linux.
4. **Four CI scripts failed for their own reasons before they measured anything.** Under
   `bash -e`: `xdotool` exiting 1 when it finds no window ended the step ON SUCCESS; `wait` on a
   process the script had just killed returned 143; capturing the output of a command that is
   SUPPOSED to exit 1 ended the step before the exit code could be read; and a control step ran
   before the step that installed its tools. Read a CI failure before believing what it says
   failed.
5. **The update check was never a version comparison.** It asked whether the latest tag CONTAINED
   the running version, so `v0.9.10` "contained" `0.9.1` and every 0.9.1 user was told they were up
   to date. `update/version_compare.dart` replaces it, and the updater is built on it.

**Not verified on real hardware:** the WSL machine typing again (fixed and proven under Xvfb, not
on the reporter's box), mounting from a Flatpak with the host permission granted, and anything
about mounting on macOS.

## [2026-09-13] - v0.13.6: mounting never worked on Linux, and the Flatpak can mount after all

**Agent:** Claude Opus 5 - `main`
**Files Modified:** new `state/mount_point.dart`, `state/flatpak_host_access.dart`,
`linux/packaging/fusermount-wrapper.sh`, `dev/linux/test-apprun.sh`,
`dev/linux/test-fusermount-wrapper.sh`, `.github/workflows/linux-runner.yml`; changed
`ui/mount_panel.dart`, `ui/settings_screen.dart`, `state/build_flavor.dart`, `state/mount_policy.dart`,
`state/console/rclone_commands.dart`, `linux/runner/my_application.cc`, `dev/linux/build-appimage.sh`,
`dev/linux/build-flatpak.sh`, the Flatpak manifest, the mount guide, troubleshooting, README.
**Database/API Changes:** tags `v0.13.4`, `v0.13.5`, `v0.13.6`, GitHub only - no store submission.
v0.13.4 shipped with no Linux downloads (see below); its and v0.13.5's notes now carry corrections.

**Four things a future session should not have to rediscover**

1. **Mounting never worked on Linux or macOS through the app.** The dialog offered only `*` and
   drive letters on every platform, and rclone honours those on Windows alone. Proven on real Linux
   by `linux-runner.yml`'s `mount-probe` job, through the same RC call the app makes: `*` and `D:`
   fail with `cannot open`, an empty folder mounts. The guide had said so honestly ("One real
   limitation today") while its own table said Linux mounting was "Yes". **macOS is still unproven**
   - official darwin rclone builds are cross-compiled with cgo off, and `cmount` needs cgo there.
2. **CI on push never compiled the Linux C++.** `ci.yml` is format, analyze and Dart tests;
   `flutter build linux` ran only in `release.yml`. That is how v0.13.4 shipped a runner calling
   `fl_engine_start`, a PRIVATE flutter_linux symbol - the public header (3.47.0) exports four
   functions and none starts an engine. `linux-runner.yml` now builds, packages and probes on every
   Linux change. **The public API cannot run Dart on Linux without a GL context**; `--version` and
   `--help` are answered in C++ before GTK starts, and `--webui` checks for `libGLESv2` first.
3. **A Flatpak CAN mount**, through a fusermount wrapper run on the host with
   `flatpak-spawn --host`, which needs `org.freedesktop.Flatpak` - a grant to run ANY host command.
   The manifest must never request it (a test reads `finish-args`); the user grants it, the app reads
   `/.flatpak-info`. Precedent is rclone-manager on Flathub (Zarestia-Dev/rclone-manager#52, #113).
   Earlier copy saying "no permission setting changes that" was false and is gone.
4. **Tests that return early pass hollowly, and several did.** Four folder-preparation tests skipped
   themselves on every platform because every temp dir fails the path rules; a launcher test harness
   passed because a Windows `C:` path split `PATH` and the fake `ldconfig` was never reached; a `sed`
   mutation "proved" a test while changing nothing. Use `skip:` so a skip reports as skipped, confirm a
   mutation actually applied before trusting what it shows, and never pass `$TEMP` from this Windows
   shell to a POSIX `PATH`.

**Not verified on real hardware:** a mount from a real Flatpak with the permission granted (and
whether rclone unmounts it on exit - it checks `/proc/self/mountinfo` first, which may not see a host
mount), the AppImage's spare `libGLESv2` on a machine that needs it, and anything about macOS mounting.

## [2026-09-12] - v0.13.2: two user-found bugs, and v0.13.2 to all three stores

**Agent:** Claude Opus 5 - `main`
**Files Modified:** `rclone/models/remote.dart`, `ui/media_preview.dart`,
`ui/quick_look.dart`, `docs/guide/browsing.md`, `docs/guide/troubleshooting.md`,
`dev/releases/v0.13.1.md` + `v0.13.2.md`, `dev/plans/advanced-file-manager-research.md`,
`dev/backlog/backlog-index.md`, plus four new test files.
**Database/API Changes:** tags `v0.13.1`, `v0.13.2`. Issue #4 answered and closed. Apple: v0.12.0
submissions **withdrawn** on both platforms, v0.13.2 (build 137) attached and submitted, both
`WAITING_FOR_REVIEW`. Play: **v0.13.2 live in open testing** (code 137, verified against the track
listing); production still 0.8.0. Microsoft: submission `1152921505701879359` **staged**, the
v0.12.0 draft cleared, waiting on a human to press *Submit for certification*.

**Two bugs a user found in v0.13.1 within minutes of each other, both worse than they read**

1. **rclone SKIPS a reparse point** when listing its parent - no error, no warning, no entry. On
   Windows that meant `OneDrive`, `iCloudDrive`, and because of Known Folder Move **`Desktop` and
   `Music`**, were invisible. 83 entries vs 97 with `-L` on the reporter's home directory. The fix
   is `copy_links` on the LISTING call only, via `listFsFor()`; see
   [[airclone-reparse-points-hidden]] for the drive-letter trap and why not globally.
2. **The player error card printed the engine's live RC password**, because libmpv echoes the URL it
   failed to open and that URL carries the credential by design. Diagnostics redaction had been
   correct the whole time; the UI had never been wired to it.

**The lesson worth carrying**, and the reason both are logged rather than just fixed: redaction at
ingest does not protect a second rendering path, and `rclone lsjson` proving a behaviour is not the
same as proving the RC accepts it over HTTP. The listing fix was re-verified by spawning a real
`rcd` and POSTing `operations/list` to it.

**Also in this run:** issue #4 finished (preview operations reachable on every platform, not just a
phone - they were absent entirely on iOS and in the Web UI), and
`dev/plans/advanced-file-manager-research.md` written as RESEARCH ONLY.

## [2026-09-12] - v0.8.3 through v0.13.1: a browser, a security audit, and the disk you do not have

**Agent:** Claude Opus 5 - `main`
**Files Modified:** 255 across the v0.8.0→v0.13.1 range, 109 of them new, +19.7k/-3.7k. Seven
releases, logged as one entry because nothing was logged at all for six of them and a gap is worse
than a summary. `dev/releases/v0.8.3.md` through `v0.13.1.md` are the per-version record; this is
what a future session needs to know that those do not say.
**Database/API Changes:** tags `v0.8.3`, `v0.9.0`, `v0.10.0`, `v0.11.0`, `v0.12.0`, `v0.13.0`,
`v0.13.1`. Apple: v0.9.0 released to the App Store and Mac App Store, v0.12.0 submitted. Microsoft:
v0.12.0 **staged and waiting on a human** to press *Submit for certification* in Partner Center.
Play: open testing published per tag by hand; **production is still on 0.8.0** (code 126) because
promoting is a deliberate act, not a side effect of a tag.

**What shipped**

- **v0.8.3** — [issue #3](https://github.com/GigaionLLC/Airclone/issues/3): an empty card reader
  blanked the window. See [`bug-reports.md`](../bug-reports.md), whose worked example is this fix.
- **v0.9.0** — the **Web UI**. Airclone serves its own Flutter web build over an authenticated
  local server. Linux also began shipping its own engine.
- **v0.10.0** — network stream playback, and one media-format table
  (`state/media_formats.dart`) instead of five drifting extension lists.
- **v0.11.0** — file transfer through the Web UI, and the Web UI became **HTTPS-only** with a
  generated self-signed certificate and an import directory for a real one.
- **v0.12.0** — online-only cloud files are marked rather than silently downloaded, including a
  macOS `SF_DATALESS` probe, and folders carry the marker too.
- **v0.13.0 / v0.13.1** — [issue #4](https://github.com/GigaionLLC/Airclone/issues/4): file
  operations from inside the preview.

**The security audit (v0.10–v0.11), because it changed rules rather than lines**

Three findings are worth carrying forward, all of them in code that had already been reviewed:

1. **media_kit's DEFAULT protocol whitelist includes `file`**, with `allowed_extensions=ALL`
   hardcoded. A crafted `.m3u8` naming a local path could therefore open it. Preview now passes an
   explicit protocol list with **no `file`** (`kPreviewProtocols`), and network streaming gets a
   wider one only because the user typed the URL.
2. **mpv's `http-header-fields` is GLOBAL**, so engine credentials were replayed to any host a
   manifest named. Headers now cross `sendableHeaders`, which returns `{}` for anything that is not
   loopback.
3. **A redaction rule silently died** because a word-boundary escape written through an unquoted
   heredoc arrived as a literal backspace byte instead of the two characters it was typed as. It compiled, analysed clean, and disabled the rule. `cat -A` found it.

Rules 15–18 in [`AGENT.md`](../../AGENT.md) came out of this run: invariants get a comment saying
*why*, secrets never go in argv, a library's default is not a safe default, and invisible characters
are real. Rule ordering in `state/diagnostics.dart` is load-bearing — the PEM rule must run first
or the generic `key = value` rule mangles the header before it matches.

**What a future session should not have to rediscover**

- **Apple's `PENDING_DEVELOPER_RELEASE` looks exactly like "still queued"** through
  `asc-version.yml`, which answers every non-editable state with the same refusal. That misread cost
  hours on a version that was approved and waiting on us. `asc-release.yml -f mode=dry-run` prints
  the real state; `tool/asc_build.py --release` then releases it.
- **Play open testing is manual since v0.8.3** (`publish-play.yml`). It fired on every tag before
  that, which is the kind of thing you find out by seeing a build in testing you did not send.
- `dev/plans/advanced-file-manager-research.md` is **research, not a task list** — bulk transfers,
  multi-user and federation, with the finding that transfers are already parallel and unbounded.

## [2026-09-09] - v0.8.0: backups, a scheduler you can find, and the runs nobody is watching

**Agent:** Claude Opus 5 - `main`
**Files Modified:** 90 across the v0.7.7→v0.8.0 range, 60 of them new. New Dart state:
`backup_task`, `backup_prune`, `backup_restore`, `backup_retention`, `photo_backup`, `task_kind`,
`tree_state`, `scheduler_pause`, `scheduler_registration`, `scheduling_policy`,
`registration_policy`, `poll_cadence`, and the four `android_work_*` files. New UI:
`backup_wizard`, `backup_actions`, `photo_backup_section`, `from_to_picker`, `tree_view`,
`file_row`, `tv_row_actions`. New Kotlin: `DueTasksWorker`, `WorkChannel`, `NativeChannel`,
`AircloneApplication`. 27 new test files. Plus `.github/workflows/store-feedback.yml` and
`tool/play_reviews.py` (new), `app/windows/installer/airclone.iss`, `app/pubspec.yaml`
(`0.8.0+126`), `dev/releases/v0.8.0.md` and `dev/archive-plans/tree-view-plan.md` (new), and the
`wiki/features/feat-backup.md` + `feat-scheduling.md` pair.
**Database/API Changes:** tag `v0.8.0` pushed (722ec03), which is what creates the GitHub Release
and uploads to Play **open testing**. No store submission for this version is recorded in this
repo — read the live answer rather than assuming one: *Store feedback*
(`.github/workflows/store-feedback.yml`) prints every Play track's serving version, and
`asc-version.yml -f mode=builds` is the same question for Apple.

**Summary:** Scheduling had been shipping for several releases and a user could not find it. Every
door sat behind advanced mode, behind a 700 dp shell, and behind a two-pane layout you had to
arrange first. This release makes it findable, makes it safe to leave running, and builds backups on
top of it.

**A backup is a task with its dangerous options taken away.** Copy only, keep what it replaces,
never a dry run — applied at creation *and* re-applied every run, so a task edited through the raw
advanced dialog cannot run as something other than what its name says. Backups land under
`<destination>/Airclone/Backups/<device>/<folder>`; the device segment exists because two machines
backing up to one remote would otherwise merge, and the first sign of that is a restore putting a
laptop's files on a phone. Restore is deliberately **not** a bespoke path: the button opens the
backup's destination in the other pane and copying back out goes through the same conflict
preflight as every other transfer. A private restore path would have had to grow its own version of
that guard, later and worse.

**The prune resolves every uncertainty to "do not delete".** The current file is never touched; a
version whose current file is gone is kept, because it is the only copy left; no modification time
means unknown age, not old enough; more than 500 to delete and it refuses **entirely** rather than
deleting some, because a pass that large is more likely a bug than a backlog; an unreadable folder
deletes nothing. The confirm dialog *is* the dry run — `prune()` defaults to reporting, so the list
you approve was produced by exactly the code that will act on it.

**Code with no door is not a feature.** An audit before tagging (e7443c5) found that nothing in the
UI called `backupPrunerProvider`, `backupRetentionProvider`, `canRestoreFrom` or `versionBytes`.
Backup, retention and restore were all built, all tested, and all unreachable. Worth repeating as a
check rather than a story: after the tests pass, grep for a caller.

**The circuit breaker ignored the runs it most exists for.** `state/scheduler_pause.dart` is global,
persisted and has no auto-resume; it was hooked at `recordRunOutcome` and checked at the top of
`tick()`. That covers the in-app tick and nothing else — a Windows Scheduled Task or an Android
WorkManager wake would have kept going while a human was being asked to look. 505b765 added the
check to `headless_runner.dart` during warm-up, before any task is selected, and b26543b is the test
that pins it (`app/test/headless_breaker_test.dart`). 505b765 fixed the other half too:
`scheduling_policy.dart`
mapped Android to background support while `registration_policy.dart` had no Android branch at all,
so the platform was told it could schedule and then denied a registration shape.

**Android background execution, without the `workmanager` plugin.** `DueTasksWorker.kt` is our own
`CoroutineWorker` that boots a headless `FlutterEngine` and runs `androidWorkEntrypoint`. The
prerequisite landed first — the `airclone/native` channel moved out of `MainActivity` into the
Application-scoped `NativeChannel.kt`, so `nativeLibraryDir` resolves with no Activity. Measured on
Android 15: Android 12+ refuses to promote a background-started periodic wake to the foreground
(`mAllowStartForeground false`), so a wake runs inside the plain worker's budget with the Dart run
capped at 8 minutes, and a large first backup proceeds in slices, one per wake. No `BOOT_COMPLETED`
receiver — WorkManager re-arms its own requests, and ours would be a second wakeup source with
nothing to add. `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` is deliberately never requested (Play policy).

**Windows registration became a rule, not a preference.** `registration_policy.dart`: a schedule
that names a wall-clock time gets an exact OS trigger, one that names only a gap joins a single
shared poller (15 minutes by default, 5–60). And **uninstalling now removes the tasks** (3033597) —
they used to be left behind, firing forever at an executable that no longer existed, on a machine
the user believes is clean. Same shape as the Store 10.2.7 finding that already cost a certification
round, just not about files.

**The tree view was built around the invariant it could break.** v0.5.0's stale-path rule says a
pane clears its entries on navigate, because an operation built from `state.path` + a stale entry
list resolves to the wrong object. A tree holds many folders' listings at once and does *not* clear
them, so every operation resolves its parent from the **node**, never from `state.path` — pinned by
`test/tree_node_paths_test.dart`. `ViewMode` is now `{list, grid, media, tree}`, desktop only.

**Monitoring, because the repo has no watchers.** A Google TV user sent a three-bug report out of
band — a persistent focus ring over every film (our own, drawn around a video surface measured at 36
px under the loading spinner and never re-measured), D-pad focus landing on the row overflow menu,
and no way to change track in the audio player. All real, all fixed the same day (2a26933,
fc14ffb), and none of it visible through any channel this repo watched. `store-feedback.yml` now
runs daily; Play serves roughly the last week of reviews, so a run that only happens when somebody
remembers is not a substitute for a scheduled one.

## [2026-09-09] - v0.7.7: five bugs from one user session on the flow that shipped the day before

**Agent:** Claude Opus 5 - `main`
**Files Modified:** 36. In `app/lib/src/state/`: `sync_preview`, `file_ops`, `remotes_provider`,
`cloud_placeholder`. In `app/lib/src/ui/`: `sync_preview_dialog`, `sync_here_action`,
`preview_dialog`, `remove_all_remotes`, `overflow_name`. In `app/test/`:
`cloud_placeholder_wrapper`, `overflow_name`. Plus `app/pubspec.yaml`, `dev/releases/v0.7.7.md`
(new), and the docs pass that ran alongside: four root docs, six `dev/` docs, twelve `wiki/` pages
and `docs/store/README.md`.
**Database/API Changes:** tag `v0.7.7` pushed (63f8c2c). No store submission for this version is
recorded here, and the `store-feedback.yml` header notes that establishing that fact afterwards took
reconstructing it from three workflows' start times — which is the digging that lane now prevents.

**Summary:** Everything here came from one user exercising the "mark a folder, sync into it" flow
that had shipped in v0.7.6, plus one guard that was closed and quietly reopened.

**A preview that cannot finish is a preview that lies.** Comparing two locations ran as a single
request under a 30-second limit, and 13,356 files do not compare in thirty seconds — so the preview
failed on exactly the folders big enough to need one. It runs as a background job now, with no
deadline to miss, and **cancel actually stops the job** rather than only closing the window and
leaving the work running.

**"Sync … to here" looked like a dead button.** It walked the whole source recursively before
anything appeared on screen. It now asks the source one quick question, and both steps say which is
running. The thorough walk is not gone — it still guards a one-way Sync you have chosen to run
against a source that looks populated but contains no files, which would otherwise empty the
destination. It just happens after you have said what you want, and it can be cancelled.

**One fault, three surfaces.** The un-draggable scrollbar in the preview list turned out to be the
same fault in the remove-all-remotes list and in **every text-file preview**, where it had been
broken since it shipped. Worth the habit: when a widget-level bug shows up once, grep for the
pattern before fixing only the instance you were shown.

**Absent and null are not the same thing, and the difference was a multi-GB download.**
`isLocalBacked()` is tri-state on purpose — null means UNRESOLVED and a tree-walking caller must
treat it as "might be local". `union` and `combine` take a list of upstreams rather than one remote,
so this module cannot follow them and they were meant to stay **absent** from the map. But
`remotes_provider` built the map inline over every name in the config, so they arrived
present-with-null, which reads as a definitive "not online-only" — and a union sitting on a sync
folder went straight past the dedupe consent prompt into a recursive hashing pass. Introduced while
closing the previous bug in the same area, and found by a docs pass looking for drift.

**Its test had been green the whole time, for the wrong reason.** The assertion was right — an
unfollowable remote stays unknown — but the test built its input by hand instead of the way the app
builds it at runtime, so it never exercised the path that broke. It now builds its input the same
way the app does, and it fails against the old code. A test that constructs its own fixture is
testing the fixture.

## [2026-09-09] - v0.7.6 out to every store, and two guards that were made to fail before they were kept

**Agent:** Claude Opus 5 - `main`
**Files Modified:** 19. In `app/lib/src/ui/`: `browser_pane`, `inspector_panel`,
`selection_actions`, `dedupe_dialog`. In `app/lib/src/state/`: `add_remote_controller`,
`encrypt_remote_controller`, `remotes_provider`, `cloud_placeholder`, `transfer_options`. In
`app/test/`: `download_conflict`, `create_overwrite_guard`, `cloud_placeholder_wrapper`,
`transfer_options_build`. Plus `.github/workflows/ios-release.yml`, `app/pubspec.yaml`,
`dev/releases/v0.7.6.md` (new), `dev/google-play-store.md`, `dev/apple-handoff.md` and
`wiki/core/14-performance-standards.md`.
**Database/API Changes:** GitHub release **v0.7.6** published with 11 artifacts. Google Play: build
**124 promoted from beta to production at a 10% staged rollout** — the dry run first, then
`committed — production now serving 124`. Microsoft Store: submission **1152921505701850674**
STAGED and deliberately not committed. App Store Connect: 0.7.6 version records **created** on both
IOS and MAC_OS, `PREPARE_FOR_SUBMISSION`, `releaseType` MANUAL from creation; the two build lanes
were still uploading when this was written, so nothing is attached or submitted yet. Four
certificates revoked through `apple-revoke-cert.yml` in four separate runs: `3NWQMKV4UB` plus the
three DEVELOPMENT ids `K9HRGKWVT4`, `QF79989974`, `LN52H3LGTM`. Four load-bearing ones remain.

**Summary:** Everything shipped here has one shape — an operation that destroyed or hid something
and reported success.

**Five transfer paths overwrote the destination with no prompt.** `showCopyConflictDialog` had
exactly one caller. Paste, "Copy to…" and "Move to…" went through `transferNamesIntoFolder` and
asked before replacing; Download (toolbar, inspector, selection), an OS drag-and-drop in, and the
pane-to-pane transfer button went straight at `TransferService`, and rclone replaces by default.
All five now route through the same helper, which lists the destination, offers
Skip / Replace / Keep both, and **refuses when the destination cannot be read** rather than assuming
it is empty. Two shape details worth keeping: a drop can carry paths from several source folders
while the helper takes one source folder per call, so the drop groups by folder
and runs one checked transfer per group; and the pane-to-pane path now clears the selection only
when a transfer was actually dispatched, because cancelling a prompt used to be indistinguishable
from succeeding.

**`config/create` on an existing name silently REPLACES that remote** — exit 0, no diff, nothing in
the response to tell it apart from a create. Both wizards called it unchecked. On a `crypt` remote
that is data loss with no error anywhere: the files stay put, the new key cannot decrypt their
names, rclone skips them and returns an empty listing, and the pane faithfully draws "Empty folder".
The encryption wizard's own round-trip canary does not catch it either — it only ever proved the NEW
key was self-consistent. A user hit exactly this. Both paths now consult one shared
`existingRemoteNames()` in `remotes_provider.dart` and fail **closed**: an unreadable `config/dump`
refuses the create rather than assuming the name is free.

**The cloud-hydration guard was bypassed by the case it exists for.** It resolved a path only when
`remote.type == 'local'`, so a `crypt`, `alias`, `chunker` or `compress` remote sitting on a local
path reported the wrapper type, `localAbsolutePath()` returned null, and `wouldHydrateOnRead()`
turned that into "safe to read" at all five consult sites. Dedupe was the sharp edge — both its
placeholder probe and its consent dialog sat behind that same type check, so it went straight to a
recursive `operations/list` with `showHash`, reading every file in a subtree end to end.
`resolveLocalBackingRoot()` now follows the chain; `isLocalBacked()` is deliberately **tri-state**,
where null means unresolved and a tree-walking caller must treat it as "might be local". A peer
session then found the live case that was missed: a named local remote with no root of its own
(`localdisk:`) resolved nothing on a relative browse path, so dedupe counted **zero** placeholders
and read that confident zero as "nothing is online-only". Dedupe now counts how many entries it
could resolve at all, and zero-resolved-with-files-present asks about the whole scan.

**The iOS export step was still authorising Xcode to mint signing assets.** `ios-release.yml` passed
`-allowProvisioningUpdates` and the App Store Connect key to `-exportArchive` on every signing mode
including the default. The *archive* step had been gated to the `automatic` experiment on 2026-09-06
and the 0.7.5 entry below records the export flag as gone too — for `mas-release.yml` that was true,
for this lane it was not, and the code is what settled it. `secrets` and `ephemeral` both sign
manually from an identity already in the keychain against a profile already on disk; neither needs
the flag or the key. Both now go only to `automatic`.

**Four certificates revoked, after checking rather than after guessing.** `3NWQMKV4UB` had carried an
unsatisfiable condition — "revoke once 0.7.4 is live" — and 0.7.4 was renamed to 0.7.5 and carries
build 123, not the 122 it signed. A rule that can never be met gets read as "no longer applies",
which is the dangerous direction: revoking early is what returned INVALID BINARY minutes after the
first iOS Add for Review. The test actually used was **wait until the version is live**, then
confirm with `--list-certs` which id signs the shipped build. The three DEVELOPMENT ids went the same
way, and only after verifying that neither active profile embedded any of them.

**Two lessons, and they are the part that generalises.**

**A regression test that has never failed proves nothing.** Both new guards were run RED against the
old code before being kept — the download prompt genuinely absent ("Found 0 widgets with text 1 of 1
already exist here"), and `config/create` genuinely firing on a name already present and again on a
config that could not be read. One of those red runs then earned its keep by exposing a real bug in
the fix itself. `resolveLocalBackingRoot`'s cycle test (`a:` → `b:` → `a:`) failed, and not because
the depth guard was missing: a remote named `b` is written `b:`, which is indistinguishable from a
drive letter by shape, so the resolver returned the literal path `"b:"` and ended the cycle by
accident. **The CONFIG has to be the authority, not the string shape** — look the head up in
`config/dump` first, and fall back to a drive letter only when no such remote exists and the
separator a bare remote reference never carries (`C:/x`, `C:\x`) is present. Had that test been
written green-first it would have passed for the wrong reason and hidden the bug it was aimed at.

**With several sessions committing into one working tree, stage by path.** Three others were landing
work here — eight commits interleaved with mine, including the empty-folder notice, the sync-source
flow, the import replace option and remove-all-remotes. `git add -A` in that situation silently
sweeps up somebody else's half-finished work; at one point the tree held a test file that did not
compile, which also makes a local full-suite run meaningless until it lands. Stage the paths you
touched, and treat CI on the pushed commit as the real check. The same crowding hit the release
notes: six follow-up passes after they were first written, five of them because something had landed
in the meantime. A tag cut from HEAD takes everything on main whether the notes mention it or not —
which is also why the release title stopped calling 0.7.6 a fix release.

Also removed `TransferOptions.extraFlags`: it was rendered into the "rclone cmd" tab and dropped by
`buildRcCall`, by design and by its own doc comment. Nothing ever set it, so it never actually lied
— but the only thing a dead field like that can do is make the preview describe a command that is
not the one that runs, and that tab is what people copy out and run by hand.

**Verified:** **831 tests** pass in a local full-suite run on HEAD; CI green on every commit of the
release, which is what actually runs `flutter analyze` and `dart format --set-exit-if-changed`; the
published v0.7.6 release carries all 11 artifacts.

## [2026-09-06] - 0.7.5 submitted to Apple from CI, and a documentation library brought back to the tree

**Agent:** Claude Opus 5 - `main`
**Files Modified:** 82. `tool/asc_listing.py`, `tool/asc_build.py`, `tool/store_submit.py`,
`.github/workflows/{asc-listing,asc-submit-review,asc-version,ci,ios-release,mas-release}.yml`,
seven plans moved `dev/plans/` -> `dev/archive-plans/` with their inbound references, and
corrections across `dev/`, `docs/store/`, `wiki/` and the four root entry-point docs.
**Database/API Changes:** App Store Connect - `whatsNew` written for IOS and MAC_OS 0.7.5; both
platforms **submitted for review** (submissions `22150b3e...` and `f144ba7c...`), both now
WAITING_FOR_REVIEW, `releaseType` MANUAL. Microsoft submission `1152921505701820746` was staged by
CI and then submitted by hand in Partner Center by the repo owner.

**Summary:** Apple refused both 0.7.5 submissions with *"English (U.S.) - What's New in This
Version - This field is required"*, minutes after a dry run of the submit workflow printed
**"No gaps"**. Two independent holes: `asc_listing.py` never sent the field, and the audit never
checked it. `whatsNew` is the one listing field that is per-VERSION rather than per-listing, so it
starts empty every release and never carries forward; Apple accepts the same generic line the other
stores get. Both are fixed, and `asc-submit-review.yml` now refreshes the listing from the repo docs
before it audits, pinned with `--version` to the string the operator confirmed.

Wiring that in exposed a second hazard: `asc_listing.py` took the FIRST version the API returned for
a platform, with no state filter and no pin. iOS lists 0.7.5 *and* 0.6.8, so every previous run was
ordering luck - a reordered response would have written new notes onto the live version. It now
takes `--version` and refuses a version that is not editable.

**The documentation pass.** 17 agents audited every doc against the tree and verified each finding
before it was acted on; 181 survived, 96 of them able to make a reader take a wrong action. Nine
agents then applied them across disjoint file groups, and a checker read every diff back looking for
deleted setup knowledge, new falsehoods and leaked identifiers. That check earned its place: it
caught a claim that `asc-submit-review.yml` "makes you type the version twice" (it has one field,
typed once) which had been written into six files, a pointer to an export-compliance heading renamed
in the same batch, and a restored-then-lost `az login` Graph scope whose doubled slash cannot be
re-derived.

The three instructions that mattered most are gone: the Apple runbook no longer tells anyone to mint
an ephemeral certificate per release, to answer export compliance by hand, or to press Add for
Review in the console. None of those is true any more and following them causes real damage - ten
certificates accumulated against Apple's cap before anyone noticed.

**Also:** `ci.yml` gained a `docs` job running `tool/check-docs.py` (its own docstring had promised
CI that never existed) and `compileall` over `tool/`, where nine scripts first execute against live
store APIs. Three workflows interpolated a free-form dispatch input straight into a shell; they now
pass it through `env:`, quoted. And `librclone_object_server.dart` held a literal NUL byte in a
string, which made git and grep treat the whole file as binary - written as `\u0000` it is text
again and its diffs can be reviewed.

**Verified:** 740 tests pass, `flutter analyze` clean, `dart format` clean, `check-docs.py` reports
0 broken links across 114 docs.

## [2026-09-06] - v0.7.5, and the Apple release lanes stop minting a certificate per run

**Agent:** Claude Opus 5 - `main`
**Files Modified:** `app/lib/src/ui/destination_picker.dart`,
`app/test/destination_picker_test.dart` (new), `app/pubspec.yaml`,
`dev/releases/v0.7.5.md` (new), `.github/workflows/{mas-release,ios-release,asc-version}.yml`,
`.github/workflows/apple-revoke-cert.yml` (new), `tool/asc_build.py`, `tool/asc_ios_signing.py`,
`dev/apple-handoff.md`, `dev/plans/apple-appstore-plan.md`
**Database/API Changes:** Play open testing serves **123**. Microsoft submission
**1152921505701820746** STAGED (superseded the uncommitted 0.7.4 draft - the Store allows one
pending). App Store Connect: 0.7.4 RENAMED to 0.7.5 on both platforms, build 123 attached, both
audits **no gaps**. Nine certificates revoked.

**Summary:** "Copy to doesn't show the option to copy to one of the internal or local drives." The
picker read `remotesProvider` alone - cloud remotes plus one synthetic home folder - so a disk in
the sidebar two inches away could not be chosen. It now shows the sidebar's own LOCATIONS / DISKS /
CLOUD, and local disks survive an engine that is down, because they never needed it.

Then 0.7.5 was used to test the release automation end to end, and it found things.

**Both Apple lanes were minting a development certificate on every archive and never revoking it.**
Ten accumulated between 2026-08-20 and 2026-09-06 until the account hit Apple's cap, and the macOS
lane failed with "Your account has reached the maximum number of certificates" - unrelated to
anything that had changed, which is why it read as sudden. NONE was ever needed: both lanes re-sign
or re-export with the real distribution identity, so the archive signature never reaches the shipped
artifact. Both now archive unsigned, and the export's `-allowProvisioningUpdates` - a second minting
path it did not need, since the plist names every identity - is gone too. Verified by artifact: a
full run now leaves the certificate count unchanged. Two comments in that file had drifted into
being FALSE ("no .p12 is stored" when stored MAS certs are imported), which is how three weeks of
minting read as deliberate to anyone who looked.

**Export compliance: I was wrong twice and Apple settled it.** `POST /v1/appEncryptionDeclarations`
returns "Cannot create unless either containsProprietaryCryptography is True or
containsThirdPartyCryptography and availableOnFrenchStore are both True". Airclone uses only
published algorithms and France is already excluded (confirmed: 174 of 175 territories, France
false), so there is nothing to declare - the encryption is EXEMPT, and
`usesNonExemptEncryption=false` is correct, exactly as the three shipped builds already had it. The
earlier claims that those were "very likely wrong" and that a declaration needed the UI were both
mistaken.

---

## [2026-09-05] - rclone 1.75.1 security update, two diagnostics fixes, v0.7.3 + v0.7.4 shipped to every store

**Agent:** Claude Opus 5 - `main`
**Files Modified:** `.github/workflows/release.yml`, `dev/android/build-rclone.ps1`,
`dev/desktop/build-librclone.{ps1,sh}`, `packages/airclone_rc/lib/src/http_rclone_client.dart`,
`app/test/{engine_log,rc_retry}_test.dart`, `app/pubspec.yaml`,
`dev/releases/v0.7.{3,4}.md` (new), `dev/apple-handoff.md`
**Database/API Changes:** Play open testing serves **121** (v0.7.3) then **122** (v0.7.4), both
confirmed by Play's own API. Microsoft Store submission **1152921505701820202** STAGED, not
submitted. App Store Connect: build 122 uploaded for **both** iOS and macOS.

**Summary:** rclone 1.75.1 landed as a SECURITY release and several advisories hit surfaces we
ship - archive zip-slip (we ship archive extract), local symlink escapes and a panic on a Range read
past a symlink's end (previews ARE Range reads), listing entries escaping the root, and headers
leaking across hosts on redirect. Plus two `accounting` memory leaks specific to a long-running rcd
with stats groups, which is exactly our engine. All four pin sites moved together. Verified against
a real binary first, per the standing rule in that pin comment: SHA-256 matched upstream, Range
serving still answers 206, `config/create` still demands `parameters`, and the v0.7.2 mount options
still reshape. The MSIX was then unpacked and its bundled rclone.exe RUN - v1.75.1 - because three
Windows releases once shipped with no rclone at all behind a green log.

v0.7.4 carries two fixes that came out of ONE user diagnostics report, the first time that log has
paid for itself. An `operations/about` refusal from crypt-over-S3 was sitting at the top of a
problem report wearing the word ERROR while being entirely correct behaviour; capability probes we
make on our own initiative are now filtered out, matched on METHOD NAME so it survives rclone
rewording and cannot swallow a failure the user actually asked for. And a dropped keep-alive socket
is now retried once - read-only methods only, allowlist fails closed, timeouts excluded because a
timeout means the engine is still working. A recovered blip is still recorded, at info, with its own
rate-limit budget: going silent would have destroyed the evidence this fix was built from.

**Apple is blocked on a human and the doc now says so loudly.** 0.6.8 is READY_FOR_SALE on both
platforms and no 0.7.4 version record exists; `asc_build.py` never creates one. Also established:
`signing=secrets` for iOS CANNOT work - those secrets do not exist in the org and never did - so
`ephemeral` is the only path, and it retains a certificate each run. Two are now outstanding.

---

## [2026-09-05] - v0.7.2 shipped (mount tuning)

**Agent:** Claude Opus 5 - `main`
**Files Modified:** `app/pubspec.yaml` (0.7.2+120), `dev/releases/v0.7.2.md` (new)
**Database/API Changes:** Google Play open testing (beta) now serves version code **120** -
Play's own API answered `beta [120] completed at 100%  v0.7.2`. GitHub Release v0.7.2 published
with 11 assets. Production promotion remains manual.

**Summary:** Tagged the mount-tuning work. CI was green on the exact commit before the tag rather
than after it, and all four platform jobs passed.

The release notes are deliberately split between what was established and what was not. The mount
settings are **verified** - each read back off a running engine via `vfs/stats` and confirmed to
have arrived - because rclone silently ignores an option key it does not recognise, so "no error"
proves nothing. The **improvement is not measured**: no before/after timing, no percentage claimed,
and the notes say so in their own section rather than implying a win the release cannot show. The
measurement genuinely could not be done here - it needs a real cloud remote with a live upload, and
a local-to-local mount has no network to contend for - so it stays open rather than being faked.
Users are told plainly that if a mount still stalls, that is worth reporting, because it would mean
the cause is elsewhere.

Also surfaced rather than buried: the new disk cache is **per mount**, so three mounted drives can
use three times the 10 GiB cap.

---

## [2026-09-04] - Mount tuning: good defaults, and one place to change them

**Agent:** Claude Opus 5 - `main`
**Files Modified:** `app/lib/src/rclone/models/mount_options.dart` (new),
`app/lib/src/state/mount_defaults.dart` (new), `app/lib/src/ui/{disclosure,mount_options_editor}.dart`
(new), `app/lib/src/state/mount_controller.dart`, `app/lib/src/ui/{mount_panel,settings_screen,
add_remote_dialog}.dart`, `app/test/{mount_options,mount_options_ui,mount}_test.dart`,
`wiki/core/14-performance-standards.md`, `dev/archive-plans/mount-tuning-plan.md`
**Database/API Changes:** `mount/mount` now carries the full `vfsOpt` set plus a `mountOpt`, where it
previously sent only `vfsOpt.CacheMode`.

**Summary:** "When something is uploading from the mount, Explorer won't load other folders or
thumbnails — is it because we didn't set reasonable parallel transfers?" The direction was right and
the lever was not. `--transfers` would make it WORSE: the VFS writeback queue already runs that many
uploads at once. The stall is on the READ side, and we were sending rclone exactly one option and
taking stock defaults for the rest. `--vfs-cache-mode writes` means, in rclone's own words, "files
opened for read only are still read directly from the remote" - so every thumbnail was an uncached
network read, every time; `--vfs-read-chunk-size` is 128Mi with no doubling limit, so reading a
thumbnail's first few KB started a 128 MiB request; `--attr-timeout` is 1s.

Now `full` with a 10Gi/24h cap, 32Mi chunks doubling to 1Gi, a 5s attr timeout and fast
fingerprinting - every knob behind ONE editor widget used in two places. Settings holds the defaults
for new mounts; the mount dialog holds a transient copy behind a disclosure whose collapsed line
doubles as the summary ("Cache: full · 10Gi · 24h") and says "(N changed)" with a reset when it
deviates. That is what keeps two places to set a thing from being confusing. `_AdvancedSection` was
promoted out of `add_remote_dialog.dart` to `ui/disclosure.dart` rather than copied.

**The verification is the part worth remembering.** rclone reshapes `vfsOpt`/`mountOpt` through
`encoding/json`, so an unknown key is SILENTLY DROPPED - mounting with a misspelled `ChunkSizee`
returns a clean `{"mountPoint": "Z:"}`, no warning, option ignored. Proven, not assumed. So the
options were read back off a live `rcd` via `vfs/stats` and every one had arrived in rclone's own
units (`CacheMaxSize` 10737418240, `ChunkSize` 33554432, `CacheMaxAge` 86400000000000ns). Mount
options are not in `vfs/stats`, so `AttrTimeout`/`NetworkMode` were confirmed the other way round: a
bad value is REJECTED naming the Go struct field, which an ignored key could never do. Both rules
are now in the performance standards. **Still outstanding, and deliberately not claimed:** a
before/after measurement on a real mount with an upload running. The options demonstrably take
effect; that they fix the stall is still reasoning from rclone's documented behaviour.

---

## [2026-09-04] - v0.7.1 shipped, and the TV fixes verified with a remote

**Agent:** Claude Opus 5 - `main`
**Files Modified:** `app/pubspec.yaml` (0.7.1+119), `dev/releases/v0.7.1.md` (new),
`dev/android-tv.md`
**Database/API Changes:** Google Play **open testing (beta) now serves version code
119** - Play's own API answered `beta [119] completed at 100%  v0.7.1`, which is the
release job's verification step, not a green check. GitHub Release v0.7.1 published with
11 assets (per-ABI + universal APKs, .aab, signed Windows zip/installer/MSIX, notarized
macOS .dmg/.zip, Linux tarball). Production promotion deliberately NOT automatic.

**Summary:** Tagged v0.7.1 with the three field-report fixes, after driving the reported
flows on a real Android TV emulator (API 36, 1080p) with **D-pad keys only** - a mouse
click in the emulator proves nothing, because it is an input a remote cannot produce.
Confirmed frame by frame: an encrypted config's **Unlock** button reached by pressing
DOWN from the passphrase field and activated (the literal bug reported), and "Add a
remote" opened with a seeded focus ring, its search field left in one press, a storage
type selected, and the form's primary button reached the same way. Both the modal
bottom sheet and the dialog got a visible ring and a starting focus - the two things
every dialog previously had none of.

That run also turned up a gap that is NOT ours and NOT a regression: a stock Android TV
image has **no document picker**, so `ACTION_OPEN_DOCUMENT` resolves to
`com.android.tv.frameworkpackagestubs/.Stubs$DocumentsStub` and "Import File Config"
silently does nothing on such a device. The reporter clearly has a file manager
installed (they reached the passphrase step), so it is not their bug. Recorded in
`dev/android-tv.md` and under "Known gap" in the release notes; making the app SAY so,
and point at QR import, is queued separately.

---

## [2026-09-03] - Three field reports: a mount freeze, a cramped transfers list, and a TV remote that could not press Unlock

**Agent:** Claude Opus 5 - `main`
**Files Modified:** `packages/airclone_rc/lib/src/http_rclone_client.dart`,
`app/lib/src/state/config_transfer_controller.dart`, `app/lib/src/state/pane_layout.dart`,
`app/lib/src/ui/{tv,app,mobile_home,home_screen,jobs_dock,jobs_panel,stats_panel,pane_split}.dart`
(`jobs_dock.dart` is new), `app/test/{tv_dpad,transfers_panel,engine_log}_test.dart` (new),
`wiki/core/{05-app-structure,14-performance-standards}.md`, `dev/android-tv.md`
**Database/API Changes:** None
**Summary:** Three reports, three different causes.

**The Windows mount freeze is ours, and it is a pipe.** `rcd`'s stderr was only read
`if (kDebugMode)` and its stdout was never read at all. An unread pipe blocks its WRITER once the
buffer fills, and Dart's Windows pipes hold **1 KiB**; rclone logs under Go's one global `log` mutex,
so a single blocked line stalls every goroutine that logs next - including the ones serving an OS
mount. That is exactly the reported shape: a burst of transfers, Explorer wedged on the mounted
drive, recovering only when Airclone is killed (which closes the read end and takes `rcd` with it).
Release builds - the only builds that mount - were the ones holding the pipe shut. Both streams are
now drained unconditionally; retention stayed conservative (ERROR/CRITICAL only, de-duplicated,
100 a session) because `-vv` echoes the rc credentials. `config_transfer_controller` had the same
unread stdout. A timed-out RC call now also leaves one diagnostics line a minute, so a future freeze
can be told apart from "Airclone is slow" from the outside.

**"The transfers list is compacted and I couldn't resize it" was a fixed 100px box.** The dock HAS
been resizable since v0.6; what did not resize was the live per-file strip inside it, pinned at 100px
while the job list underneath took every pixel a drag added. It now takes half the surface and
scrolls, shared by the desktop dock and the phone/TV tab (`TransfersTabBody`), the divider lights up
under the pointer, double-clicking it or the new chevron toggles tall/default, and a job moving more
files than its row shows has a tappable expander instead of a dead "+N more". Pulling `JobsDock` out
of `home_screen.dart` made the real dock testable, which immediately found a pre-existing overflow:
`kMinJobsDockHeight` was 90, less than the panel header it had to hold. Now 140, with a compacted
header to match.

**The Google TV remote could not reach a dialog at all**, for two independent reasons. The TV focus
theme, ring and seed wrapped the home screen's `Scaffold` body - but a `showDialog` route is a
SIBLING in the Navigator's overlay, not a descendant, so every dialog had no ring, no seeded focus,
and Material's invisible-across-a-room wash. They now wrap the whole app from `MaterialApp.builder`
(`TvShell`), with `TvFocusSeed` seeding whichever route just took focus. Separately, Flutter binds a
bare ArrowUp/ArrowDown to a text-editing intent on Android and `EditableText` enables it whenever the
selection is valid - always - so the passphrase field consumed the key to move its caret and the
D-pad could never leave it. `TvDpadEscape` rebinds the two vertical arrows to
`DirectionalFocusIntent(ignoreTextFields: false)`, which the field's own action honours. Every trap
has a paired test of the UN-wrapped widget, so a refactor that drops a wrapper fails in CI rather
than in a living room. analyze/test/format green (707 tests).

---

## [2026-08-29] - Airclone submitted to the Mac App Store and the iOS App Store

**Agent:** Claude Opus 5 - `main`
**Files Modified:** `tool/asc_build.py`, `tool/asc_screenshots.py`,
`tool/asc_ios_signing.py`, `.github/workflows/{asc-version,asc-listing,ios-release,ios-screenshots}.yml`,
`app/integration_test/**`, `docs/store/apple/ios/**`,
`dev/apple-appstore-and-macos.md`, `dev/apple-handoff.md`, `dev/vault/vault.enc`
**Database/API Changes:** macOS 0.6.8 (build 119) and iOS 0.6.8 (build 118) both
WAITING_FOR_REVIEW. Copyright, MANUAL release type, export compliance and four
iOS screenshots per device set on both.
**Summary:** Both platforms submitted. Three things I had already called finished
turned out not to be. The audit reported "no gaps" while release type was
AFTER_APPROVAL - the setting that makes approval and publication one event -
because copyright and release type live on the version and the audit only checked
localization fields. The screenshot fallback shipped a picture of the iOS home
screen to the App Store, because it ran unconditionally after flutter drive had
uninstalled the app and overwrote the real capture; it now runs only when the
driver produced nothing and refuses to save a screenshot if the launch fails. And
the first iOS submission came back INVALID BINARY because signing=ephemeral
revoked the certificate that signed the build under review - a safety claim I had
written into a commit message without testing it at the only step where it could
fail. Build 118 with a retained certificate was accepted.

## [2026-08-28] - Both stores driven as far as a machine can take them

**Agent:** Claude Opus 5 - `main`
**Files Modified:** `tool/asc_build.py` (new), `tool/asc_ios_signing.py`,
`tool/asc_listing.py`, `tool/asc_screenshots.py`,
`.github/workflows/{asc-version,asc-listing,ios-screenshots}.yml` (new),
`.github/workflows/ios-release.yml`, `docs/store/apple/listing-ios-en-US.md` (new),
`docs/store/apple/ios/**` (new), `app/lib/src/ui/{home_screen,home_view}.dart`
**Database/API Changes:** macOS build uploaded to App Store Connect; macOS review
notes set; iOS version corrected 1.0 to 0.6.8; iOS listing text, review notes and
both screenshot sets published. Nothing submitted.
**Summary:** macOS: built, signed, Apple-validated and uploaded
(UPLOAD SUCCEEDED, delivery UUID issued); review notes and sign-in-NO set through
the API. iOS: the whole listing is complete except the build - version, copy,
notes, and iPhone/iPad screenshots at Apple's exact sizes, captured on
simulators. The iOS signing blocker turned out to be real and unavoidable (dev
profiles need a registered device; cloud signing cannot mint a distribution cert
with an App Manager key) so the lane now mints a certificate through the
Certificates API per run and revokes it on the way out - VERIFY SUCCEEDED on a
57MB ipa, with no distribution key stored anywhere. The screenshots also found
two live UI defects: an empty DISKS header rendering over nothing (present in the
sandboxed Mac build too) and an iPad calling itself "This computer".

## [2026-08-28] - iOS: librclone RUNS - engine reaches ready on a simulator

**Agent:** Claude Opus 5 - `main`
**Files Modified:** `app/ios/Runner.xcodeproj/project.pbxproj`,
`.github/workflows/ios-verify.yml`, `.github/workflows/ios-release.yml`,
`dev/plans/apple-appstore-plan.md`, `dev/apple-handoff.md`,
`dev/vault/vault.enc`
**Database/API Changes:** None
**Summary:** Two real defects and three broken diagnostics stood between "the
archive builds" and "the engine answers". `-force_load` does not survive
`-dead_strip`: nothing references the Go exports, so the linker loaded the archive
and threw it away - fixed with `-Wl,-u,_Rclone*` roots on all three Runner
configurations. And every check that reported this was itself wrong at least once:
one truncated by `head -20`, one aborted by `grep -c` exiting 1, one aborted
because GitHub runs `run:` as `bash -e {0}` so `set -uo pipefail` never disabled
errexit. Each looked exactly like "the symbols are missing". Both lanes now print
every rclone symbol nm can see, on every Mach-O, pass or fail. Result: the Release
device archive keeps all four exports, and the simulator build launches and
reaches EnginePhase.ready - proven by the screenshot, since the UI renders
EngineGate until it does.

## [2026-08-28] - iOS: fat simulator archive, a real local pane, a TestFlight lane

**Agent:** Claude Opus 5 - `main`
**Files Modified:** `dev/ios/build-librclone-ios.sh`,
`app/ios/Runner.xcodeproj/project.pbxproj`, `app/ios/Runner/Info.plist`,
`app/lib/src/state/local_locations.dart`, `app/lib/main.dart`,
`app/lib/src/ui/home_screen.dart`, `app/lib/src/rclone/rclone_engine.dart`,
`app/test/mas_locations_test.dart`, `.github/workflows/ios-release.yml` (new),
`.github/workflows/ios-verify.yml`, `.github/workflows/mas-verify.yml`,
`dev/plans/apple-appstore-plan.md`, `dev/apple-handoff.md`
**Database/API Changes:** None
**Summary:** The first integration run linked cleanly and produced a binary with
none of the four Go symbols in it. `flutter build ios --simulator` always emits a
fat x86_64+arm64 binary, the archive was arm64 only, and `-force_load` of an
archive missing an architecture is a WARNING - so the link succeeded over an
empty slice. Fixed by building a third `ios/amd64` slice and lipo-ing one fat
simulator archive, and by linking stable `device/` and `simulator/` paths instead
of the xcframework's slice directories, which renamed themselves to
`ios-arm64_x86_64-simulator` on this very change. ios-verify now prints the
resolved OTHER_LDFLAGS/STRIP_STYLE/ARCHS before building, keeps the build log so
linker warnings survive, checks symbols per architecture, and fails when the app
is not running. iOS also gained an honest local pane - the container's Documents,
exposed to the Files app - and `ios-release.yml`, whose dry-run mode needs no
Apple credential and exists to prove the DEVICE slice links.

## [2026-08-28] - iOS: link librclone into the app and prove it at runtime

**Agent:** Claude Opus 5 - `main`
**Files Modified:** `packages/airclone_rc/lib/src/librclone_ffi.dart`,
`app/lib/src/state/engine_controller.dart`, `app/lib/src/ui/settings_screen.dart`,
`packages/airclone_rc/test/ffi_rclone_client_test.dart`, `app/ios/Runner.xcodeproj/project.pbxproj`,
`app/ios/Runner/Info.plist`, `.github/workflows/ios-verify.yml` (new),
`.gitignore`, `dev/plans/apple-appstore-plan.md`
**Database/API Changes:** None
**Summary:** The iOS c-archive is now linked into the Runner target and Dart
resolves its symbols from the process instead of a file. Three build settings do
the linking - the two sdk-conditional `OTHER_LDFLAGS` (CoreFoundation, Security,
libresolv and a `-force_load`, because Go does not apply its own cgo_ldflags for
c-archive and nothing in Swift references the exports) plus
`STRIP_STYLE = non-global`, without which Release would strip the Go symbols and
break `dlsym`. `ios-verify.yml` builds for the simulator, asserts the four symbols
survive into the linked binary, then installs, launches and screenshots the app,
because the link, the strip and the runtime lookup fail differently and only
running it tells them apart. `ITSAppUsesNonExemptEncryption` was deliberately left
unset: it is a US export-control declaration, the app does encrypt user config
with a passphrase, and the questionnaire puts that answer in front of a human.

## [2026-08-21] - Mac App Store screenshots captured on CI; iOS librclone builds

**Agent:** Claude Opus 5 - `main`
**Files Modified:** `.github/workflows/mas-screenshots.yml` (new),
`librclone-ios.yml` (new), `dev/ios/{build-librclone-ios.sh,librclone_ios.go,clangwrap.sh}` (new),
`docs/store/apple/mac/store-ready/*` (new, 5 PNGs + MANIFEST),
`docs/store/apple/listing-en-US.md`, `dev/plans/apple-appstore-plan.md`
**Database/API Changes:** macOS App Store version string set to 0.6.8 via the App
Store Connect API, matching the app instead of the placeholder 1.0.
**Summary:** Five store-ready Mac screenshots, all exactly 1280x800, captured on a
GitHub runner with no Mac in the building - including a gallery view of real CC0
photographs. And librclone now builds for iOS: both device and simulator slices,
all four FFI symbols exported, packaged as an xcframework.

The screenshot work took ten runs, and the instructive failures were all the same
shape - **macOS automation reporting success while doing nothing**. `osascript`
clicks and keystrokes silently no-op without accessibility permission; System
Events' `click at` returns no error and delivers no click; and a `|| true` hid both
for four runs. Flutter renders its own widgets, so System Events cannot address
them by name at all (-1728). `cliclick` posts real CGEvents and works - which is
what this repo's Windows screenshot rig already did.

Other traps now recorded: the runner's display offers none of Apple's exact sizes
(fixed by setting 1920x1080, pinning the window to 1280x800 centred, and letting
sips centre-crop); macOS 26 raises a screen-recording consent prompt that lands IN
the frame (killing UserNotificationCenter clears it); and the toolbar re-lays out
once a remote is open, so coordinates must be read off captured frames.

The seeded demo remote failed for three runs because path_provider keys
application-support by BUNDLE IDENTIFIER on macOS - I identified that correctly,
then talked myself out of it when an unrelated edit dropped the copy, and looked
elsewhere. The step now asserts the file is non-empty.

On iOS: the simulator slice was expected to be blocked by golang/go#57442, and the
community -target ...-simulator triple produced a correct platform 7 stamp. The
trimmed wrapper (avoiding cmd/mount2, importing fs/sync explicitly) and the
storj.io/common linkname patch both worked first time. This does NOT prove it
runs - linking into Runner and a real RPC round-trip are still ahead.

---

## [2026-08-20] - Mac App Store lane validated by Apple

**Agent:** Claude Opus 5 - `main`
**Files Modified:** `.github/workflows/mas-release.yml` (new), `mas-verify.yml` (new),
`app/macos/Runner/{SecurityScopedBookmarks.swift,MainFlutterWindow.swift,MacAppStore.entitlements,Info.plist}`,
`Runner.xcodeproj/project.pbxproj`, `app/lib/src/state/{mac_bookmarks.dart,local_locations.dart,native_actions_policy.dart,archive_service.dart,os_integration.dart}`,
`app/lib/src/ui/{home_screen,context_menu}.dart`, `docs/store/apple/listing-en-US.md` (new),
`dev/apple-appstore-and-macos.md`, `docs/store/README.md`
**Database/API Changes:** Distribution certificates and the Mac App Store
provisioning profile created through the App Store Connect API. Org secrets added:
`APPLE_MAS_APP_P12_BASE64`, `APPLE_MAS_INSTALLER_P12_BASE64`, `APPLE_MAS_P12_PASSWORD`,
`APPLE_MAS_PROVISIONING_PROFILE_BASE64`. `APPSTORE_ISSUER_ID` moved from variable to
secret after it was printed in a public CI log.
**Summary:** `xcrun altool --validate-app` returns **VERIFY SUCCEEDED with no errors**
for a 136 MB signed `Airclone.pkg`. Nothing uploaded, nothing submitted.

Security-scoped bookmarks landed (Swift + Dart + schema), so a sandboxed build can
read the folders a user grants. `mas-verify.yml` proves on real Apple hardware that
the sandboxed app launches with `engine ok - rclone v1.75.0` and zero denials - the
App Sandbox is enforced by signature+entitlement, not by the App Store, so an ad-hoc
signature on a CI Mac reproduces exactly what a customer gets.

Nine failed runs preceded the green one. The instructive ones: `open -a` resolves an
app NAME not a path; a workspace-wide `CODE_SIGN_ENTITLEMENTS` is applied to every
SPM plugin target; `set -e`+pipefail kills `X=$(...|grep)` at the assignment so the
guard below is unreachable; a locked keychain makes `-allowProvisioningUpdates`
create nothing and report no error; and "Cloud signing permission error" restricts
only Xcode's cloud path, not the Certificates API - testing that boundary is what
kept the CI key at App Manager instead of Admin.

Apple's two rejections were declarative, not structural: a missing
`LSApplicationCategoryType`, and `keychain-access-groups`, which is unsupported on
macOS and had been added here on a correct-for-iOS assumption.

---

## [2026-08-19] - Apple App Store account configured; MAS build foundation; encrypted notes vault

**Agent:** Claude Opus 5 - `main`
**Files Modified:** `app/lib/src/state/build_flavor.dart` (new), `engine_controller.dart`,
`mount_policy.dart`, `serve_policy.dart`, `app/lib/src/ui/settings_screen.dart`,
`app/macos/Runner/MacAppStore.entitlements` (new), `app/test/engine_mode_test.dart`,
`config_override_test.dart`, `tool/vault.py` (new), `dev/vault/` (new),
`dev/plans/apple-appstore-plan.md` (new), `dev/secrets/dev-profile.example.env`, `.gitignore`
**Database/API Changes:** App Store Connect API now reachable from CI. Org secret
`APPSTORE_API_PRIVATE_KEY` plus org variables `APPSTORE_ISSUER_ID` and `APPSTORE_API_KEY_ID`
added (visibility `all`, matching the existing `APPLE_*` credentials). The key is an
App Store Connect **Team Key** with the **App Manager** role - not Admin, which would give a
CI secret control of users, roles and agreements.

**Summary:** Took the Apple track from "app record exists" to "everything Apple gates on
paperwork is done": categories, content rights, age rating (4+ globally), App Privacy
(Data Not Collected), subtitle, bank account, Paid Apps Agreement, EU DSA trader status,
$1.49 in 175 countries, availability, and Public/discoverable distribution verified by
reading the selected radio rather than trusting the "(default)" label.

Two traps worth remembering. An updated **Apple Developer Program License Agreement** blocks
App Store Connect and presents as *"We can't process your request"* on one sub-page while
others load fine - the banner naming the cause appears only on the Apps list, never on the
failing page. And **$1.49 is not in Apple's default price dropdown** (it jumps $0.99 to
$1.99, and searching "1.49" returns $14.99); it exists only behind "See Additional Prices".
Without that link the obvious move is to break price parity with the other two stores.

On the build: `build_flavor.dart` adds the compile-time `AIRCLONE_MAS` flag, so the spawn
path is const-folded out of a store build, plus two pure predicates -
`subprocessAllowedFor` and `configMustBeAppPrivateFor` - that make the sandbox policy
unit-testable with no Mac. Mount and Serve gate off through the existing one-line policy
providers. `MacAppStore.entitlements` is new, and its first draft was WRONG: it omitted
`com.apple.security.network.server` on the reasoning that Serve was the only consumer. It
is not - `librclone_object_server.dart` binds a loopback socket and is the ONLY source of
preview, thumbnail, video, audio and PDF bytes under the in-process engine, so that build
would have shipped with no media at all.

`resolveConfigPath` lost its Android-specific parameters: the constraint was never about
Android but about platforms that cannot spawn `rclone config file` to locate their own
config, which would break config backup, restore and export on an otherwise-working
sandboxed build. `flutter analyze` caught a third call site that would have shown a
confidently wrong config path in Settings.

Also added `tool/vault.py` and `dev/vault/`, an encrypted notes vault modelled on the
sibling RD-API-Server repo (ported to Python; this repo has no Node). `vault.enc` is
committed, `notes/` and the passphrase are not: scrypt N=2^16 to AES-256-GCM, fresh salt and
IV per lock, verified by round-trip checksum and by confirming a one-byte ciphertext flip
fails loudly. The split from `dev/secrets/` is deliberate and is the security argument -
sensitive **notes** go in the vault, **credentials** never get committed in any form,
because this repo is public and a leaked passphrase would expose every historical revision.

---

## [2026-08-17] - Microsoft Store submission automated; v0.6.7 submitted for certification

**Agent:** Claude Opus 5 — `main`
**Files Modified:** `.github/workflows/submit-msstore.yml`, `tool/store_submit.py` (new),
`dev/msstore-ci-setup.md`, `dev/microsoft-account-setup.md` (new),
`dev/windows-signing-and-store.md`, `dev/README.md`, `.gitignore`
**Database/API Changes:** Microsoft Store submission REST API now driven from CI. Org secret
`STORE_SELLER_ID` added; `STORE_CLIENT_SECRET` rotated (old secret destroyed by `credential reset`).
The Entra app `GigaionLLC-StoreSubmit` granted the **Developer** role on the Partner Center account,
and the Partner Center account associated with the surviving Entra tenant.
**Summary:** The Store lane had been written but never executed, and running it surfaced fault after
fault. In the workflow: the `MSStore.CLI` dotnet tool no longer exists on nuget.org, and
`msstore <cmd> --help` needs credentials so it cannot run before `reconfigure`. In the credential:
the Entra app had never been added in Partner Center at all, and the stored secret was unusable —
most likely the CRLF a PowerShell stdin pipe appends, which fails identically to a wrong secret.
Both produce the same opaque `Really failed to auth`. Then the CLI itself proved a dead end: it
refuses to update a **paid** product, so `tool/store_submit.py` drives the submission REST API
directly (create → retire old packages → upload to the SAS URL → commit → bounded poll), with a
package-identity check first because identity mismatches cost this app four review cycles.

**The pricing incident — the app was published FREE, and the lesson is the expensive part.** For a
product on the advanced pricing model the v1 API cannot express the real price: it returns
`priceId: "Base"`, refuses that value on write, refuses an omitted pricing object, and accepts only a
payload that reads back as `Free`. A first submission was cancelled mid-certification on the strength
of that readback. Then a staged draft was observed still showing $1.49 in Partner Center, the alarm
was declared a false positive, the guard was loosened, and v0.6.8 was API-committed. It published at
**$0**.

Both observations had been correct; the variable nobody isolated was **stage vs commit**. The PUT is
harmless — a staged draft keeps the real price. It is `commit` that applies the submission's pricing
block, and the only block the API accepts says Free. Submitting from Partner Center instead
re-derives pricing from the pricing module, which is why the v0.6.7 stage-then-submit path published
correctly. Once a submission reaches *Publishing* nothing can stop it, and the API cannot even clear
a submission in `Certification` (409). Recovery was a fresh submission restoring $1.49, during whose
certification the app remained free.

`store_submit.py` now refuses `--commit` for an advanced-pricing product, checked before creating
anything. AGENT.md gains rules 10-13 covering this, Partner Center's silent-save and viewport traps,
the cp1252 stdout crash that killed a run mid-submission, and the meta-rule: a contradiction between
two observations is evidence of a missing variable, not proof one was wrong.

**Also fixed while in the pricing module:** the product was set to *available but not discoverable*
(direct link only), so it never appeared in Store search or browse — unrelated to any release, and
silently capping discovery since launch.

Also added: `mode: stage`, which uploads the package and leaves an editable draft for a human to
check and submit (the practical middle ground); superseding a submission still in certification so a
newer build never queues behind an older one; and `dev/microsoft-account-setup.md`, the from-nothing
runbook for the whole Microsoft identity layer. Two earlier claims were corrected rather than left
standing: the role is Developer (not Manager, which would give a CI secret control of users, roles
and tenants), and the app registration was never destroyed by the tenant deletion.

---

## [2026-08-16] - Android video thumbnails, repeat playback, Flutter 3.47, and automated Play publishing

**Agent:** Claude Opus 5 — `main`
**Files Modified:** `app/lib/src/state/thumbnail_service.dart`, `android_native.dart`,
`media_prefs.dart` (new), `pane_layout.dart`, `app/lib/src/ui/media_preview.dart`, `home_screen.dart`,
`pane_split.dart`, `paste_action.dart`, `MainActivity.kt`, `res/xml/network_security_config.xml` (new),
`AndroidManifest.xml`, `app/pubspec.yaml`, `settings.gradle.kts`, `gradle-wrapper.properties`,
5 new test files, `.github/workflows/release.yml`, `promote-play.yml` (new), `ci.yml`,
`tool/play_promote.py` + `play_tracks.py` (new), `dev/play-ci-setup.md` (new),
`dev/plans/transfer-coordinator-plan.md` (new), `AGENT.md`, `README.md`, wiki + store docs
**Database/API Changes:** New `airclone/native` channel method `videoThumbnail`. Google Play
Developer API now used from CI (service account, org-level GCP project, no billing attached).
**Summary:** Video tiles were empty on Android for two independent reasons: libmpv decodes into a
Surface so its `screenshot` has no CPU-readable frame, and Android's media stack refuses cleartext
even to `127.0.0.1`, so `MediaMetadataRetriever` could not read the engine's own object URL
(symptom: `Unable to instantiate an extractor`, no exception reaching Dart). Fixed with a native
frame grabber plus a loopback-only cleartext exemption, and a blank-frame guard (`isFlatRgba`) so a
flat capture is never cached as a thumbnail. Added repeat playback (`PlaylistMode.single`, persisted,
applied after `open()` and re-applied on toggle) and a resizable Transfers dock. Moved the toolchain
to Flutter 3.47 (pdfrx 2.x, Gradle 8.14.3, AGP 8.11.1, Kotlin 2.2.20) after floating `channel:
stable` broke every platform job mid-release — CI is now version-pinned. Truth pass on the README
removed three claims the code does not support. Google Play publishing is automated end-to-end: every
tag uploads to open testing, production ships from a `workflow_dispatch` button that promotes the
existing version code, with guards that refuse to narrow a live rollout or downgrade users, and a
verification step that asks Play what it actually holds rather than trusting a green check. Releases
v0.6.3 → v0.6.6 shipped; 678 tests pass, analyze + doc linter clean.

---

## [2026-08-11] - "Survive uninstall": an opt-in, encrypted config backup outside the sandbox

**Agent:** Claude Opus 5 — `main`
**Files Modified:** `app/lib/src/state/external_config_backup.dart` (new),
`app/lib/src/ui/external_backup_dialogs.dart` (new), `settings_screen.dart`, `home_screen.dart`,
`config_import_dialog.dart`, `app/test/external_config_backup_test.dart` (new),
`wiki/core/15-security.md`
**Database/API Changes:** None.
**Summary:** Closes the "a reinstall loses every remote" gap left by `allowBackup=false`, without
weakening it. Settings → Config → **Survive uninstall** mirrors the config to
`<shared storage>/Airclone/`, which uninstall does not delete. Turning it on **asks for a
passphrase** and seals an ACFG2 envelope (AES-256-GCM over Argon2id, in `compute()` so the automatic
refresh never janks the UI); continuing without one is possible but only behind a danger screen
listing what it means plus a checkbox acknowledgement. Off by default. The backup refreshes itself
whenever remotes change (SHA-256 digest guard), only one file may ever exist (a failed delete of a
*plaintext* file is raised, not swallowed), turning it off deletes the file, and writes are
`.part`-then-rename. Restore reuses the normal import wizard via a new `initialBytes` parameter, so
it gets the same passphrase prompt, mandatory preview and collision handling; the offer fires
reactively because a fresh install has no storage permission when it launches. Verified end-to-end
on Android 15: enable → uninstall (file survives, no plaintext secrets) → reinstall (app data gone)
→ automatic offer → passphrase → merge → remotes back. 649 tests pass, analyze clean.

---

## [2026-08-11] - Store-compliant updates, Android hand-off + import fixes, local diagnostics

**Agent:** Claude Opus 5 — `main`
**Files Modified:** `app/lib/src/state/{install_source,diagnostics,app_info,open_external}.dart`,
`app/lib/src/ui/{dialog_body,settings_screen,config_import_dialog,open_external_action,app}.dart`
(+ 20 dialogs re-wrapped), `app/android/.../MainActivity.kt`, `res/xml/file_paths.xml`,
`app/test/{install_source,diagnostics}_test.dart`, `wiki/core/{10-external-integrations,15-security}.md`
**Database/API Changes:** New `airclone/native` method `installerPackage`; new `openExternal` error
code `not_shareable`.
**Summary:** Fixes the **Microsoft Store v0.6.0 certification failure (policy 10.2.5)** — the update
check now detects its install channel (MSIX / Play / Amazon / F-Droid / Galaxy / App Store / Flathub
/ Snap / direct) and a store-managed build makes **no GitHub request at all**, offering only the
store's own page; `UpdateStatus` is sealed so no build can fall through to a download link. Also
fixes "Open in another app" on Android local files (`file_paths.xml` had only the cache staging dir,
so a `/storage/emulated/0/DCIM/…` path threw *"Failed to find configured root"*; shared storage is
now a root, with a staged-copy fallback for SD/USB volumes), and the Android config-import failure
(every dialog was a fixed desktop pixel width, so the preview's action Row clipped **Merge** off the
right edge — `DialogBody` clamps width app-wide and the action rows now wrap). Adds a no-telemetry
**diagnostics log** (redaction at ingest, copy/share a report) wired to the import, hand-off and
uncaught-error paths. Verified on an Android 15 emulator that the config does **not** survive
uninstall/reinstall (by design — `allowBackup=false`); the Config section now says so before the
user finds out. 642 tests pass, `flutter analyze` clean.

---

## [2026-07-15 20:12] - Reliability and product hardening audit handoff

**Agent:** Codex (GPT-5)
**Files Modified:**
- `dev/backlog/hardening-audit-2026-07-15.md`
- `dev/backlog/backlog-index.md`
- `dev/backlog/beta-quality-review.md`
- `dev/backlog/feature-backlog.md`
- `dev/logs/agent-changelog.md`
**Database/API Changes:** None
**Summary:** Added a durable, prioritized handoff for the v0.5 audit with 18 evidence-linked candidate
fixes, acceptance notes, implementation order, and cross-links from the master and historical beta
backlogs; no product code changed.

## Everything before 2026-07-15 — the alpha run

Entries for `v0.1.0-alpha.85` back to the repository's first commit used to sit here: about 1,800
lines, roughly two thirds of this file, covering 2026-06-28 to 2026-07-02.

They were removed on 2026-09-12 because they were the SECOND copy. The consolidated table of all 88
alpha builds is [`version-history.md`](version-history.md), which opens by calling itself *"the one
consolidated table of the alpha run, kept because nothing else lists those 88 builds in one place"* —
a claim this file quietly falsified while nobody was reading that far down.

Nothing is lost. The table is there, every one of those commits is in `git log`, and this file keeps
the span that rule 5 makes mandatory reading. If you need the prose for one alpha build rather than
its row, `git log --follow dev/logs/agent-changelog.md` will find it.

Worth knowing about the remaining span, because it looks continuous and is not: nothing was logged
between 2026-07-02 and 2026-07-15, or between 2026-07-15 and 2026-08-11 — that second gap is
`v0.2.0-beta.1` through `v0.6.1`, some two dozen releases. `dev/releases/` is the record for those.
