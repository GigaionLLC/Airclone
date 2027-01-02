---
type: "core"
name: "Performance & Reliability Standards"
status: "stable"
dependencies: ["08-core-architecture", "07-state-context", "10-external-integrations"]
description: "The concurrency budgets, content-read guards, and lifecycle invariants that broke real releases when violated — each with the failure it prevents and how to check you have not broken it."
---

# ⚡ Performance & Reliability Standards

The load-bearing performance and reliability invariants in Airclone: what they are, which incident
produced them, where they are enforced in code, and how to verify a change still honours them.

**When to read this:** before you add or change anything that reads a file's bytes, spawns a
process, drives libmpv, fetches thumbnails, mutates browser-pane listing state, or replaces the
rclone binary. Also read it when a review flags "this could hang / download too much / show the
wrong folder".

> ### 🛑 If you are adding a feature that reads file CONTENT, read this first
>
> "Content" means anything that fetches a file's **bytes** — thumbnails, previews, checksums,
> content-hash scans, media playback, uploads of a local file. Listing and stat are free; content is
> not. Before the first byte is fetched you must:
>
> 1. Call `wouldHydrateOnRead(remote, pathWithinRemote)` and skip the file when it returns true —
>    see [§1](#1-content-reads-the-cloud-hydration-guard). A missed call silently downloads
>    multi-GB cloud placeholders.
> 2. Bound the size (§1.2) and the concurrency (§2) — no unbounded `Future.wait` over a folder.
> 3. Make the failure observable (§4) — an unobserved async failure reads to the user as a hang.
>
> New content-read call sites must be added to the guard list in §1.1.

---

## 1. Content reads: the cloud-hydration guard

On Windows (Cloud Files API — Proton Drive, OneDrive, iCloud, Dropbox, Google Drive) a synced file
can be an online-only **placeholder**: listing and stat are free, reading its content forces the OS
to download the whole file. Airclone browses local paths that may sit inside such a sync root.

### 1.1 Consult the guard before touching bytes

**RULE — Never read a file's content without first calling `wouldHydrateOnRead(remote, pathWithinRemote)`; treat a `true` result as "skip this file" or "ask the user first".**

- **Why:** a thumbnail grid, a checksum dialog or a dedupe scan over a sync root would otherwise
  trigger unexpected multi-GB downloads with no user action and no visible cause.
- **Enforced in:** [cloud_placeholder.dart](../../app/lib/src/state/cloud_placeholder.dart) —
  `localAbsolutePath()` resolves the entry to an absolute path, then
  `isOnlineOnlyPlaceholder()` probes `GetFileAttributesW` for
  `FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS | RECALL_ON_OPEN | OFFLINE`.
- **A `crypt`/`alias`/`chunker`/`compress` remote can sit on a LOCAL path**, and its type is then the
  wrapper's, never `local`. Resolving only `type == 'local'` meant those bypassed the guard
  completely — the exact case it exists for, since an rclone config often lives inside the sync root
  it points at. `resolveLocalBackingRoot()` follows the chain (the config decides, not the string
  shape: a remote named `b` is written `b:` and is indistinguishable from a drive letter by pattern),
  and `remotes_provider` publishes the map on every load by calling `resolveBackingRoots()`.
  That function owns the ABSENCE rule, which is what makes the tri-state below work:
  `union`/`combine` take a *list* of upstreams, cannot be followed, and are therefore **omitted
  from the map entirely** rather than published with a null value. Absent means unknown; a name
  present with a null value means known-to-be-cloud. Building that map inline instead is how a
  union over a local sync root once read as a definitive "not local" and walked straight past the
  dedupe consent prompt.
- **Check:** the PER-FILE guard is deliberately **fail-open** — Windows-only, returning `false` on
  any error, on other platforms, and for an unresolvable path. A false positive costs one thumbnail.
  Do not "improve" that into a fail-closed check.
  **A whole-tree read is the opposite**, because there the cost of being wrong is the tree. Use
  `isLocalBacked(remote)`, which is TRI-STATE: `true`/`false` are definitive, and `null` means
  unresolved and must be treated as "might be local" — ask before scanning. `dedupe_dialog` gated
  its consent prompt on `type == 'local'` and so skipped both the probe AND the prompt on a
  crypt-over-local remote, going straight to a recursive `showHash: true` pass that reads every
  file end to end. It now treats anything other than a definitive `false` as "might be local".
  Note a crypt remote's paths are the DECRYPTED names, which do not exist on disk under those names,
  so per-file probing cannot work there — that is why the tree case asks once for the whole scan
  instead of pretending to enumerate. Behaviour is covered by
  [cloud_placeholder_test.dart](../../app/test/cloud_placeholder_test.dart) and
  [cloud_placeholder_wrapper_test.dart](../../app/test/cloud_placeholder_wrapper_test.dart).

**The complete consult list today.** Adding a content-read path means adding a row here and a call
there:

| # | Call site | What it does on a hit |
| :--- | :--- | :--- |
| 1 | `buildThumbRequest` — [thumb_request.dart](../../app/lib/src/ui/thumb_request.dart) | Returns null; the tile shows the kind icon. |
| 2 | Folder cover composition — [folder_preview.dart:311](../../app/lib/src/state/folder_preview.dart) | Filters the file out (a cover would hydrate up to 4 files *per folder*). |
| 3 | Inspector preview box — [inspector_panel.dart:256](../../app/lib/src/ui/inspector_panel.dart) | Falls back to the kind icon. |
| 4 | Checksum dialog — [checksum_dialog.dart:103](../../app/lib/src/ui/checksum_dialog.dart) | Sets `_needsConsent` in `initState` instead of fetching on open. |
| 5 | Dedupe scan — [dedupe_dialog.dart:103](../../app/lib/src/ui/dedupe_dialog.dart) | Metadata-only recursive list first, then a consent dialog naming file count + total bytes before the content-hash pass. |

**RULE — For a BULK content read, probe with a metadata-only listing first, then ask for consent with the count and total size.**

- **Why:** a per-file skip is right for a thumbnail (silent, cheap fallback) but wrong for a scan the
  user explicitly started — silently skipping half the folder produces wrong dedupe results.
- **Enforced in:** [dedupe_dialog.dart](../../app/lib/src/ui/dedupe_dialog.dart) — a
  `showHash: false` list (never hydrates) counts online-only files and bytes, then `_confirmHydrate`
  gates the `showHash: true` pass.
- **Check:** the probe list must not set `showHash`; cancelling must leave the status text saying
  nothing was downloaded.

### 1.2 One rule decides what is downloaded for a thumbnail

**RULE — `ThumbRule.refuses` is the only place that decides; `ThumbnailService` asks it before every download, whoever wants the picture.**

- **What it says, in order:** the place or everything is off; a kind this device cannot decode; an
  online-only placeholder nobody asked for (§1.1); an image over 128 MiB. Then, only for a remote and
  unless the user asked for this very file: size unknown; over 10 MB; and on mobile data over 1 MB or
  any video (`MobileData.check` makes every caller wait for the phone's answer). Videos are not size-gated, because a keyframe is streamed. What is stored already is shown whatever
  the rule says, unless thumbnails are off.
- **Kinds:** HEIC, AVIF and TIFF depend on the system and what is installed on it, so `DecodableKinds`
  tries a tiny built-in sample of each once per start. Never a list per platform: that was wrong on
  the first machine it was checked on.
- **Enforced in:** [thumbnail_rule.dart](../../app/lib/src/state/thumbnail_rule.dart). Covered by
  [thumbnail_rule_test.dart](../../app/test/thumbnail_rule_test.dart).

**RULE — Build thumbnail requests through `buildThumbRequest`, not by constructing a `ThumbRequest` inline.**

- **Why:** it carries the `ThumbSource` the rule judges, and derives the identical URL and cache keys
  for the tiles, the details pane and "Load all" — divergence there silently doubles the cache.
- **Enforced in:** [thumb_request.dart](../../app/lib/src/ui/thumb_request.dart) and [media_view.dart](../../app/lib/src/ui/media_view.dart).

---

## 2. Thumbnail concurrency and caching

How many run at once is set in [thumbnail_queue.dart](../../app/lib/src/state/thumbnail_queue.dart), the timeouts in
[thumbnail_service.dart](../../app/lib/src/state/thumbnail_service.dart):

| Budget | Value | Applies to |
| :--- | :--- | :--- |
| `ThumbPlace.files` | 4 | Everything that reads files, for each remote and for this computer |
| `ThumbPlace.folders` | 3 | Folder pictures, for each place |
| `ThumbQueue.all` | 8 | All of it together |
| `ThumbQueue.video` | iOS 1 / Android 2 / desktop 2 | Video keyframe captures only |
| Folder listing timeout | 60 s | `FolderPreviewService`, so a listing that hangs gives its slot back |
| `FolderPreviewService.recheckAfter` | 15 min | Age at which a remote folder's cover is checked again (§2.8) |
| `_videoFirstFrameTimeout` | mobile 30 s / desktop 12 s | `waitUntilFirstFrameRendered` (libmpv) — and the whole native call on Android |
| `screenshot()` timeout | 6 s | Keyframe grab after the first frame |
| `kThumbPatience` | 20 s without a byte | [thumbnail_download.dart](../../app/lib/src/state/thumbnail_download.dart); not a limit on the whole download |
| Sizes made | 256 and 512 px, from one download | `kThumbPx`, `kLargeThumbPx` |
| Disk | 1 GB; phones and televisions 250 MB | [thumbnail_disk.dart](../../app/lib/src/state/thumbnail_disk.dart), least recently looked at first |
| "Load all" at once | 8 asked, 4 running | [thumbnail_load.dart](../../app/lib/src/state/thumbnail_load.dart) |
| Tile retry | 4 attempts, backoff 400 ms / 1.2 s / 3 s (last repeats) | [thumbnail_image.dart](../../app/lib/src/ui/thumbnail_image.dart) |

`_isMobile` is `Platform.isAndroid || Platform.isIOS`.

### 2.1 Special gate first, then the place, then all

**RULE — Take gates from `ThumbQueue.gates(place, …)`, which lists them as video, folder, files of the place, all.**

- **Why:** each video keyframe spins a whole libmpv `Player` that streams and decodes real media.
  Several at once starve the player the user is actually watching — the recorded cause of unreliable
  cloud video previews on Android. Each remote has its own places, so one that hangs holds up only
  itself. One fixed order for every caller is what makes the scheme deadlock-free.
- **Enforced in:** [thumbnail_queue.dart](../../app/lib/src/state/thumbnail_queue.dart), which releases
  in a `finally` and hands a freed slot straight to the next job, so a limit is never exceeded.

### 2.1.1 What is on screen goes first, and what is not wanted never starts

**RULE — A tile takes a `ThumbWant` when it starts loading, passes it to every attempt, and releases it in `dispose` and when it moves to another file.**

- **Why:** with a first-come line, a fast scroll through 200 folders made 200 listings and 768
  downloads, and the tiles in view were served last. With wants it is about 80 listings and 300
  downloads for the same scroll, and the visible tiles come first.
- **How the line is ordered:** the newest batch (tiles built in one frame) first, top to bottom inside
  a batch. A retry reuses its want, so it keeps its place. "Load all" takes one want with
  `last: true`, which waits behind everything on screen.
- **What is dropped:** a job that is still waiting when its last want is released. A download
  that is running is stopped too, unless more than half has arrived: then finishing is cheaper than
  starting over. A folder picture also stops between listing the folder and downloading.
- **Enforced in:** [thumbnail_queue.dart](../../app/lib/src/state/thumbnail_queue.dart). Covered by
  [thumbnail_queue_test.dart](../../app/test/thumbnail_queue_test.dart), and counted in network calls by
  [thumbnail_scroll_cost_test.dart](../../app/test/thumbnail_scroll_cost_test.dart).

### 2.1.2 Giving up really stops

**RULE — Download for a thumbnail only through `downloadThumbSource`; never put a `.timeout` on an `http.get`.**

- **Why:** `.timeout` stops the waiting, not the download. On a slow remote the abandoned downloads
  went on beside their retries: 8 photos of 90 s each made 32 requests, 20 at once, and no picture.
- **What it does:** aborts after 20 s without a byte, however long the whole takes. The service then
  remembers the file and does not ask again until the user refreshes or picks "Load missing
  thumbnails".
- **Enforced in:** [thumbnail_download.dart](../../app/lib/src/state/thumbnail_download.dart). Covered
  by [thumbnail_download_test.dart](../../app/test/thumbnail_download_test.dart) over a real
  connection and [thumbnail_slow_remote_test.dart](../../app/test/thumbnail_slow_remote_test.dart).

### 2.2 Do not collapse the mobile/desktop split

**RULE — Keep the platform-split video budgets (`ThumbQueue.video`, `_videoFirstFrameTimeout`) as separate mobile/desktop values.**

- **Why:** on a phone the bytes come from a cloud backend over a phone connection, and a capture that
  times out costs the same work again on the next scroll — so mobile gets a *longer* budget and
  *fewer* parallel captures, not the same numbers as desktop.
- **Exception, and why it is one:** Android allows 2 concurrent captures because it does not use
  libmpv for them (see §2.2.1) — the starvation the mobile cap exists to prevent is a libmpv
  `Player` competing with the player the user is watching, and there is no such `Player` here.
- **Check:** a single hardcoded constant for either value is a regression, regardless of which value
  it is.

### 2.2.1 Android captures keyframes natively, not with libmpv

**RULE — On Android, a video thumbnail comes from the `videoThumbnail` platform channel (`MediaMetadataRetriever`); libmpv is used everywhere else.**

- **Why:** libmpv on Android decodes into a Surface, so its `screenshot` command has no CPU-readable
  frame to hand back — captures returned nothing (or, on the emulator, a black frame that got cached
  and looked permanently broken). The platform grabber decodes straight to a Bitmap, applies the
  track's rotation, and costs ~0.2–2 s per file instead of spinning a whole player.
- **Also required:** the engine's object URL is cleartext loopback, which Android's media stack
  refuses without `network_security_config.xml` — see
  [external integrations §3](10-external-integrations.md#3--platform-channels). Without that
  exemption the capture fails silently, no exception reaches Dart, and the tile just stays empty.
- **Enforced in:** `_captureVideoFrame` in
  [thumbnail_service.dart](../../app/lib/src/state/thumbnail_service.dart) dispatches on
  `Platform.isAndroid`.
- **Check:** verifying this on the **emulator** is only meaningful for the native path. The emulator
  cannot render video through libmpv at all (`eglCreateContext` → `EGL_BAD_ATTRIBUTE`), so a libmpv
  capture there proves nothing.

### 2.2.2 A frame with no picture in it is not a thumbnail

**RULE — A capture whose pixels are all one shade (`isFlatRgba`) is treated as a failure: never returned, never cached.**

- **Why:** a black rectangle in the grid is indistinguishable from a broken app, and once written to
  the encrypted disk cache it stays that way until a forced rebuild. Videos legitimately open on
  black (fade-in, slate, camera warm-up), and a failed decode produces a flat frame too.
- **Enforced in:** `isFlatRgba` (pure, unit-tested in
  [video_thumbnail_blank_test.dart](../../app/test/video_thumbnail_blank_test.dart)); the libmpv path
  seeks ~10% in and grabs once more before giving up, and the Android side picks between candidate
  timestamps with the same threshold in `MainActivity.kt`.
- **Check:** the test is *uniformity*, not darkness — a night shot with detail must survive. Keep the
  Kotlin and Dart thresholds (`kBlankLumaRange` / `BLANK_LUMA_RANGE`, 12) in step.

### 2.3 A fetch that decodes to nothing is permanent

**RULE — When bytes download fine but will not decode, record the cache key in `_undecodable`; only a forced rebuild clears it.**

- **Why:** without it the 4-attempt retry loop and every scroll re-mount re-download a multi-MB
  original that will never render (a damaged file, or a kind the rule in §1.2 could not know about). This is a permanent failure, not a transient one.
- **Enforced in:** `_fetchAndDecodeImage` sets it when `scaleThumb` returns null; `_captureVideoFrame`
  sets it when the captured frame has no picture in it (§2.2.2); `load()` checks it first and
  `force: true` removes it.
- **Check:** the mark means "we got the bytes and there is nothing to show". A video capture that
  *fails* — a timeout, a dead engine, a slow remote — must not be marked here; a timeout goes to `_gaveUp`, the rest is retried.
  Keep it session-scoped (an in-memory `Set`); persisting it would strand files a codec update later
  fixes.

### 2.4 Dedup in flight; key the cache on identity + size

**RULE — One job per key at a time: everyone who asks for the same picture shares its result.**

- **Why:** a grid scroll fires many identical requests; without dedup each one re-downloads.
- **Enforced in:** `ThumbQueue.run` in
  [thumbnail_queue.dart](../../app/lib/src/state/thumbnail_queue.dart). A dropped job leaves the table in the same
  step, so a tile that asks again right after starts a new one.
- **Check:** the key is `sha1('fs|path|modTime|size|px')` (`thumbCacheKey`), so any change to
  mod-time or size invalidates the cached thumb automatically — do not drop components from it.
  Cache blobs are AES-GCM sealed via `CacheCrypto`; with `cacheMemoryOnlyProvider` on, both the
  cache read and the cache write are skipped and nothing touches disk. Both sizes have their own key
  but one job.

### 2.5 Load a whole folder a few at a time

**RULE — "Load all" keeps `_atOnce` (8) requests going; never a single `Future.wait` over the whole listing.**

- **Why:** a whole-folder `Future.wait` pins every decoded thumbnail in RAM at the same time, and the
  queue gates *generation*, not cache reads and decrypts, so those would all run at once.
- **Enforced in:** [thumbnail_load.dart](../../app/lib/src/state/thumbnail_load.dart). It asks first,
  shows how far it is, and ends on Stop or when the pane shows another folder.

### 2.6 The reload signal carries an epoch, nothing else

**RULE — `ThumbnailReloadSignal` carries only `tick`, `force` and `failedOnly`; tiles `ref.listen` it, never `ref.watch`.**

- **Why:** a per-completion progress counter on this provider would fan thousands of no-op
  notifications across every mounted tile. Reload epochs are rare, and listening avoids rebuilding
  every tile on unrelated notifier churn.
- **Enforced in:** [thumbnail_reload.dart](../../app/lib/src/state/thumbnail_reload.dart) and
  [thumbnail_image.dart](../../app/lib/src/ui/thumbnail_image.dart).
- **Check:** `reload()` is soft (re-attempts only tiles still showing a placeholder); `rebuild()`
  sets `force` (bypass **and** overwrite the disk cache); `refreshed()` is for a refresh by hand and wakes only what was given up. Covered by
  [thumbnail_reload_test.dart](../../app/test/thumbnail_reload_test.dart).

### 2.7 Guard every async write-back

**RULE — Before any `setState` after an await in a recycled widget, check both `mounted` and a generation token captured at the start of the attempt.**

- **Why:** grid/gallery tiles are recycled onto different files, and a reload can supersede an
  in-flight attempt. Without the token a stale fetch writes the *wrong image* into a tile that has
  moved on.
- **Enforced in:** `_ThumbnailImageState._start` bumps `_gen` and returns early whenever
  `!mounted || gen != _gen` — including after the backoff delay. `didUpdateWidget` drops stale bytes
  and refetches when the recycled tile's `cacheKey` changes.
- **Also:** both tile widgets key their `AnimatedSwitcher` on the file or folder, or the old picture
  would fade out under the new name.
- **Check:** each `await` in such a method must be followed by the guard, not just the first one.

### 2.8 A folder cover is looked up before anything is listed

**RULE — Look a folder cover up by `sha1('cover3|fs|path')`, which needs no listing, and list the folder only when there is no cover or it is due for a check.**

- **Why:** the old key included the number of files, so every folder tile listed its folder on the
  remote each time it appeared, cached or not.
- **When a cover is checked again:** the folder's modification time in its parent's listing changed;
  or the last check is more than 15 minutes old (many cloud backends never change a folder's time when
  a file is added to it); or a pane has listed the folder since and seen other images
  (`folderListed`, which costs no request); or the folder is local, which is checked whenever its tile
  appears. The old
  cover stays up meanwhile. A check costs one listing, and downloads an image only when the first one
  that may be shown is not the same file (name, size, time). `Rebuild` redraws from scratch; `Reload` checks the tiles
  that have no picture. So a cover on a cloud
  remote can be up to 15 minutes behind, and longer if the tile stays on screen, because the age is
  looked at when a tile appears.
- **"Nothing to draw" is cached too.** Most folders hold no images. A failed listing is not cached.
- **Mobile data is no answer.** Which image a cover is made from does not depend on the network. One that may not
  be downloaded now leaves the stored cover as it is, and the folder is not listed again until the
  phone is back on Wi-Fi.
- **Off on remotes by default.** A screen of 66 albums used to list 88 folders and download 352 photos.
  `ThumbnailPrefs.showsFolderPictures` decides, and is asked again before the listing.
- **The choices come before the network.** They load a moment after startup, so anything about to use
  the network awaits `ThumbnailPrefsController.ready`; the state reads as "on everywhere" until then.
- **File format:** sealed by `CacheCrypto` as before; inside is one line of JSON (`checked`, `mod`,
  `picked`), then the PNG. The 2x2 covers of 1.1.0 and older are not read any more; the disk
  limit removes them.
- **Enforced in:** [folder_preview.dart](../../app/lib/src/state/folder_preview.dart). Covered by
  [folder_thumbnail_test.dart](../../app/test/folder_thumbnail_test.dart).

---

## 3. The browser listing race

Pane operations build paths as `state.path + entry`, so a **stale entry list produces preview 404s
and copy "object not found"**. That is the downstream bug this section exists to prevent. §3.1–§3.4
are the rules for the **flat** listing — one folder in `state.path` + `entries`; the tree view holds
many folders at once and meets the same hazard a different way (§3.5).

### 3.1 Navigation clears; refresh does not

**RULE — `_navigate` clears the FLAT `entries` (and selection + filter) as it starts loading; `refresh()` deliberately keeps the current list on screen.**

- **Why:** clearing on navigate means the pane shows a spinner rather than the *previous* folder's
  list while the new listing lands. Not clearing on refresh means a same-folder reload (including
  pull-to-refresh) does not blank the content.
- **Enforced in:** `_navigate` / `refresh` in
  [browser_controller.dart](../../app/lib/src/state/browser_controller.dart).

### 3.2 Bail on superseded responses

**RULE — Snapshot `remote` + `path` before the RPC, and after EVERY await re-check them and commit nothing if navigation moved on.**

- **Why:** loads overlap — fast folder clicks, pull-to-refresh, the jobs-done auto-refresh, and slow
  cloud lists racing thumbnail traffic on the one engine. Whichever RPC returns last would otherwise
  win, clobbering the current folder with a stale or empty response and flashing "Empty folder".
- **Enforced in:** `_load` in
  [browser_controller.dart](../../app/lib/src/state/browser_controller.dart) —
  `bool superseded() => state.remote != remote || state.path != path;`, checked on **both** the
  success and the catch path. This is one of **two** supersede guards in that file; the tree's node
  loader carries its own, keyed differently (§3.5).
- **Check:** a new early-return or a new await inside `_load` needs its own `superseded()` check. The
  catch path matters as much as the success path — a stale error would also clobber the pane.

### 3.3 Gate the full-screen spinner on "nothing to show"

**RULE — Derive `initialLoad = state.loading && state.visibleEntries.isEmpty` and gate the full-screen spinner on that, never on raw `loading`.**

- **Why:** gating on `loading` blanks the listing during a pull-to-refresh, which unmounts the
  `RefreshIndicator`'s own inline spinner mid-gesture.
- **Enforced in:** [media_view.dart](../../app/lib/src/ui/media_view.dart) — the same flag also
  decides the wrap: `isTouchPrimary && !initialLoad ? RefreshIndicator(...) : content`.

### 3.4 An empty list is not proof of an empty folder

**RULE — Before rendering "Empty folder", account for the entries rclone withheld: sample
[`undecryptableNameCount`](../../app/lib/src/state/undecryptable_names.dart) either side of the
`operations/list` and attribute the delta with `hiddenForBackend`.**

- **Why:** a `crypt` remote whose password or salt does not match its data constructs, reports quota,
  and answers `operations/list` with HTTP 200 — but every name fails to decrypt, so rclone skips the
  entries, logs one `NOTICE: <encrypted>: Skipping undecryptable file name: …` per entry, and returns
  the listing without them. Six directories arrive as `{"list":[]}`. "Empty folder" is then a
  confident lie, and the expensive kind: a real user read it as data loss, and the cause took a full
  session to find because the notice never left the engine log.
- **Enforced in:** `_load` in
  [browser_controller.dart](../../app/lib/src/state/browser_controller.dart) sets
  `BrowserState.hiddenUndecryptable`; [media_view.dart](../../app/lib/src/ui/media_view.dart),
  [explorer_file_area_views.dart](../../app/lib/src/ui/explorer/explorer_file_area_views.dart),
  [mac_file_area_views.dart](../../app/lib/src/ui/mac/mac_file_area_views.dart) and
  [linux_file_area_views.dart](../../app/lib/src/ui/linux/linux_file_area_views.dart)
  render the count instead of "Empty folder", and as a strip above a listing that came back only
  partly short.
- **Check:** the notice is a **NOTICE**, and release builds retain only ERROR/CRITICAL — count it in
  `_onEngineLine` *before* either filter, and record it in the diagnostics ring **once per session**,
  not once per name, or one broken folder spends the whole ring on repetitions.
- **Attribution:** the notice carries the encrypted name and no remote, so a pane may only claim skips
  seen inside its own request window **and** only when its own backend is `crypt` — anything else is
  another listing's skip. A crypt reached through an alias or union is therefore missed. Erring
  toward a miss is deliberate: telling a user data is hidden when it is not is the worse failure.

### 3.5 The tree view holds many listings at once

**RULE — A tree row's target is built from its OWN `TreeRow.parentPath`, never from `state.path`; and a tree node load is superseded by a per-folder generation token, not by remote + path.**

- **Why:** the tree caches a listing per expanded folder and — unlike the flat listing —
  deliberately does *not* clear them on navigate, because collapsing and re-expanding a folder must
  cost nothing. That is precisely the condition §3 was written against, so the flat rules cannot
  apply unchanged: `state.path + entry.name` on a row three levels down would target `root/name`
  instead of `A/B/C/name`, and a single `remote`+`path` snapshot cannot tell one folder's in-flight
  listing from another's.
- **Enforced in:** [tree_state.dart](../../app/lib/src/state/tree_state.dart) is pure data + pure
  functions and reads `state.path` nowhere; `_loadTreeFolder` in
  [browser_controller.dart](../../app/lib/src/state/browser_controller.dart) stamps
  `ses.treeGen[folder]` from one session-wide counter and bails on
  `ses.state.remote != remote || ses.treeGen[folder] != gen`; the UI threads an `_EntryLoc`
  (parent path + file + siblings) through every per-entry handler in
  [explorer_file_area_tree.dart](../../app/lib/src/ui/explorer/explorer_file_area_tree.dart) and
  [explorer_file_area_views.dart](../../app/lib/src/ui/explorer/explorer_file_area_views.dart), so the
  flat view and the tree supply the same handlers a different parent.
- **`selectedEntries` is EMPTY by construction in tree mode**, so every consumer that only knows
  that getter — Delete, F2, Ctrl+C, the inspector, Quick Look — sees no selection rather than acting
  on the wrong path. A tree selection lives in `tree.selected` as full paths and is reached through
  `selectedTreeRows`. See [07-state-context.md](07-state-context.md) for the state shape.
- **Check:** any new await inside the tree loader needs its own generation re-check, and any new
  consumer of a tree row must take the parent from the row. Covered by
  [tree_state_test.dart](../../app/test/tree_state_test.dart) and
  [tree_controller_test.dart](../../app/test/tree_controller_test.dart).

---

## 4. Async media failures must be surfaced

libmpv reports almost nothing by throwing. Anything unobserved reaches the user as a black rectangle
that never plays — indistinguishable from a hang. Nearly all of
[media_preview.dart](../../app/lib/src/ui/media_preview.dart) exists for this.

**RULE — Always `await` `Player.open` inside try/catch; never fire it unawaited.**

- **Why:** `open()` rejects **asynchronously**, so a bare call leaves the failure unobserved.
- **Check:** grep for an unawaited `player.open(` in any new media path.

**RULE — For video, the success signal is a rendered FRAME (`waitUntilFirstFrameRendered`); only for audio is `stream.playing` the signal.**

- **Why:** libmpv reports playing while its video output never comes up — the Android emulator does
  exactly this (`eglCreateContext` fails with `EGL_BAD_ATTRIBUTE` and every frame is dropped).
  Trusting `playing` there cancels the watchdog and hands the user the black rectangle.
- **Check:** the buffering listener sets `_loading = buffering || !_started`. The `|| !_started` is
  load-bearing: libmpv stops "buffering" as soon as it has demuxed enough, well before — and
  sometimes instead of — a frame reaching the screen.

**RULE — Arm a start watchdog (`_startTimeout`, 45 s) that fires only when `mounted && _error == null && !_started`, and stop treating `PlayerStream.error` as fatal once `_started` is set.**

- **Why:** the watchdog exists to kill the *infinite* black screen, not to be strict — cloud objects
  come through the local engine and can genuinely take a while. After playback is up, libmpv also
  reports non-fatal problems on the error stream; tearing a playing video down for one would be a
  worse bug than the one this class fixes.
- **Check:** all four observation paths (awaited `open()`, `stream.error`, `stream.buffering`, the
  watchdog) must land on the same error card, which always offers Retry and — when the host supplies
  `onOpenExternally` — a hand-off to another app.

**RULE — Increment `_generation` in `_teardown()` before disposing, and ignore any callback whose token is stale; `_retry()` awaits `_teardown()` before `_start()`.**

- **Why:** a `waitUntilFirstFrameRendered` future that resolves *after* Retry swapped the player out
  would otherwise clear the NEW attempt's loading/watchdog state. Awaiting teardown also guarantees
  two libmpv instances never overlap.
- **Check:** the first-frame `.catchError((_) {})` is swallowed on purpose — the watchdog is what
  surfaces a frame that never arrives. Do not "fix" it into an error path.

**RULE — Repeat is libmpv's playlist mode (`PlaylistMode.single`), applied AFTER `open()` and re-applied when the preference changes mid-playback.**

- **Why:** the preview opens exactly one `Media`, so `single` (loop the current file) is the mode that
  matches the button; `loop` would mean the same thing today and something different the moment a
  playlist exists. Applying it after `open()` keeps it off the path that decides whether playback
  starts — a failure to set repeat must never be able to fail a file.
- **Enforced in:** `_applyRepeat` in
  [media_preview.dart](../../app/lib/src/ui/media_preview.dart), called once after `open()` and again
  from a `ref.listen` on [`repeatPlaybackProvider`](../../app/lib/src/state/media_prefs.dart).
- **Check:** the call is unawaited-with-`catchError` on purpose. Toggling must affect the *playing*
  file, not just the next one — verify by watching `stream.position` wrap instead of
  `stream.completed` firing.

Off-screen thumbnail players obey the same reasoning from the other direction — see §2.1.

---

## 5. Engine binary lifecycle: stage, then swap

**RULE — Download and SHA-256-verify into a `.new` STAGING file BEFORE stopping anything; only then quit the engine, swap, and restart.**

- **Why:** on Windows the running engine holds its own executable open, so an in-place write fails
  with "used by another process" — exactly what made in-app engine update *always* fail once an
  engine had been downloaded. Staging first also means a failed download costs nothing: the working
  engine is still up and untouched.
- **Enforced in:** `downloadLatestToStaging()` in
  [rclone_engine.dart](../../app/lib/src/rclone/rclone_engine.dart) writes
  `rclone.exe.new` / `rclone.new` beside the managed engine and never touches the managed path;
  `EngineController.updateEngine` in
  [engine_controller.dart](../../app/lib/src/state/engine_controller.dart) sequences
  stage → `quit()` → `installStaged` → restart.

**RULE — Keep the previous binary as `<managed>.old`, roll it back and restart if the new engine will not come up, and only then discard it.**

- **Why:** a bad rclone release must not leave Airclone permanently broken. A failed *swap* likewise
  restarts the old engine rather than leaving the user with nothing running.
- **Enforced in:** `swapEngineBinary` / `restoreEngineBackup` / `discardEngineBackup` in
  [rclone_engine.dart](../../app/lib/src/rclone/rclone_engine.dart); the post-update
  `state.isReady` check in `updateEngine` triggers `rollbackEngine()` + restart and rethrows, so
  Settings cannot report "Engine updated." while the engine is down.
- **Check:** [engine_binary_swap_test.dart](../../app/test/engine_binary_swap_test.dart) covers
  install, stale `.old` replacement, a missing staged file, rollback, and swap-then-rollback
  round-tripping to the original bytes.

**RULE — Verification is fail-closed: no checksum, no install.**

- **Why:** an engine we cannot verify is a supply-chain hole. Any failure to fetch *or* parse the
  official `SHA256SUMS`, a missing entry for the zip, or a mismatch throws with an actionable
  message instead of trusting the bytes.
- **Pinned older program (direct desktop downloads):** `BetaEngines.installStable` checks the
  archive and program SHA-256 values pinned in the app, probes the program's reported version,
  stages under `engine-beta/stable-<version>.part`, and removes staging on any failure or Cancel;
  it never stops the running engine before that succeeds. A downloaded program is checked again
  against the pinned program hash before every start (`BetaEngines.installStable` / `intact`).
- **Related gates in the same method:** Android has no downloadable engine (it must ship in the APK),
  and the packaged Microsoft Store/Flathub build refuses to download executable code — the signal is
  `isStoreManaged()`, not the presence of a bundled binary. MSIX, marked Flathub and Docker carry
  the older program inside instead. See [dev/README.md](../../dev/README.md) for the packaging side.

---

## 6. Spawned-process lifetime

**RULE — Every `Process.start` of rclone must be followed by `WindowsChildJob.adopt(proc.pid)`.**

- **Why:** Windows does not kill child processes when their parent dies. A disorderly exit (crash,
  Task Manager "End task", a killed debug session) leaves the daemon running forever — and the orphan
  holds an open handle on `rclone.exe` **inside the install directory**, so the uninstaller cannot
  delete it. **Microsoft Store certification failed the product for exactly this on 2026-07-29
  (policy 10.2.7, clean removal).**
- **Enforced in:** [windows_child_job.dart](../../packages/airclone_rc/lib/src/windows_child_job.dart) — one
  process-wide unnamed Job Object with `JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`, whose handle is held
  open for the process lifetime on purpose. Current call sites:
  [http_rclone_client.dart:149](../../packages/airclone_rc/lib/src/http_rclone_client.dart),
  [archive_service.dart](../../app/lib/src/state/archive_service.dart) (two),
  [config_transfer_controller.dart](../../app/lib/src/state/config_transfer_controller.dart) (two).
- **Check:** `grep -rn "Process.start" app/lib` — every rclone spawn should have an `adopt` within a
  few lines. The class is best-effort by design (every failure swallowed and latched), so callers
  must never branch on the result.

**RULE — Keep the PID-marker reap as the second line of defence, and keep it single-PID.**

- **Why:** the Job Object only helps a process that is still alive to hold it; the marker lets the
  *next* launch kill a leftover from a force-killed prior run. It records only the one PID we
  spawned — never a broad process-name match, which would kill the user's own rclone processes.
  And a PID is not an identity: it is recycled after a crash, and a Linux marker used to sit in the
  shared `/tmp`. So `looksLikeOurRcd` re-checks that the PID is still an `rclone … rcd` of ours
  before the kill, and fails safe (no kill) when it cannot tell.
- **Enforced in:** `_markerFile` / `_reapPreviousRcd` in
  [http_rclone_client.dart](../../packages/airclone_rc/lib/src/http_rclone_client.dart), called at the top of
  `start()`. Skipped on Android, where `systemTemp` is not app-writable and the OS kills the process
  group anyway.

**RULE — An OS mount's READ path is tuned deliberately; never ship rclone's stock VFS defaults.**

- **Why:** a mount served stock defaults stalls a desktop file manager the moment it uploads. Three
  of them compound: `--vfs-cache-mode writes` means (rclone's words) *"files opened for read only
  are still read directly from the remote"*, so every thumbnail is an uncached network read EVERY
  time; `--vfs-read-chunk-size` is 128Mi with no doubling limit, so reading a thumbnail's first few
  KB starts a 128 MiB request; and `--attr-timeout` is 1s, so Explorer re-stats an already-busy VFS
  constantly. Reported from the field as "when something is uploading from the mount, Explorer won't
  load other folders or thumbnails". **`--transfers` is NOT the lever** — the VFS writeback queue
  already runs that many uploads at once, so raising it makes the contention worse.
- **Enforced in:** [mount_options.dart](../../app/lib/src/rclone/models/mount_options.dart) — the
  single value object, its defaults, and the one mapping to `vfsOpt`/`mountOpt`. `MountController`
  has no option knowledge of its own.

**RULE — An unknown `vfsOpt` / `mountOpt` key is SILENTLY DROPPED, so verify mount options by reading them back.**

- **Why:** rclone reshapes those objects by marshalling JSON into a Go struct, and `encoding/json`
  ignores fields it does not recognise. **Demonstrated, not assumed** (2026-09-04, rclone v1.75.0):
  mounting with a misspelled `ChunkSizee` returned `{"mountPoint": "Z:"}` — a clean success, no
  warning, the option quietly ignored. A typo therefore ships as a no-op that looks exactly like it
  worked, which is Rule 9 in miniature.
- **How to verify:** `vfs/stats` returns the live VFS's `opt` in rclone's own units (ns for
  durations, bytes for sizes) — read it back and compare. Mount options are not in there, so check
  those the other way round: a bad VALUE is rejected (`Reshape failed to Unmarshal: … Go struct
  field Options.NetworkMode of type bool`), which an ignored key could never do.
- **Enforced in:** `app/test/mount_options_test.dart` pins every key and value shape; the live
  read-back is recorded in [`dev/archive-plans/mount-tuning-plan.md`](../../dev/archive-plans/mount-tuning-plan.md)
  Phase 8.

**RULE — Drain BOTH `stdout` and `stderr` of every spawned child, on every build.**

- **Why:** a pipe nobody reads blocks its **writer** once the buffer fills, and Dart creates a
  child's pipes with a **1 KiB** buffer on Windows. rclone logs through Go's `log` package, which
  holds one global mutex across the write, so a single blocked line stalls every goroutine that logs
  next — **including the ones serving an OS mount**. The field symptom is severe and was reported by
  a user: after a burst of transfers, Explorer wedges on the mounted drive and only recovers when
  Airclone is killed (which closes the read end, unblocks the write, and takes `rcd` down with it).
  A `if (kDebugMode)`-gated listener is NOT a drain — it leaves release builds, the only builds that
  mount, holding the pipe shut.
- **Enforced in:** `_drainChildOutput` in
  [http_rclone_client.dart](../../packages/airclone_rc/lib/src/http_rclone_client.dart);
  `proc.stdout.drain()` in [archive_service.dart](../../app/lib/src/state/archive_service.dart) and
  [config_transfer_controller.dart](../../app/lib/src/state/config_transfer_controller.dart).
- **Retention is a separate decision from draining.** Release builds keep only rclone's own
  ERROR/CRITICAL lines (`isEngineFailureLine`), de-duplicated and capped at 100 a session, because at
  `-vv`/`--dump` rclone echoes request headers carrying the rc credentials. The diagnostics ring
  redacts at ingest as the second line of defence — see [Security](15-security.md).
- **Check:** `grep -rn "Process.start" app/lib` — every spawn must consume both streams
  unconditionally (a `forEach`/`listen` that keeps the data, or a `drain()` that discards it).

**RULE — Use `Process.start` (not `Process.run`) wherever a timeout must be able to kill the child, and cap unbounded child output.**

- **Why:** `Process.run` gives you nothing to kill, so a timeout orphans a child still holding the
  config and its connections. Separately, a pathological archive listing (millions of entries) would
  buffer hundreds of MB and freeze text layout.
- **Enforced in:** [archive_service.dart](../../app/lib/src/state/archive_service.dart) —
  `_listCap = 5000` lines retained, with a truncation note.

---

## 7. Polling and dispatch budgets

| Mechanism | Budget | Where |
| :--- | :--- | :--- |
| Job progress | ONE periodic poller at 1 Hz for *all* running jobs — never one timer per job | [jobs_controller.dart](../../app/lib/src/state/jobs_controller.dart) |
| Engine stats | One 1 Hz `core/stats` poll; keeps the last good snapshot on any error | [stats_controller.dart](../../app/lib/src/state/stats_controller.dart) |
| Mount list | One 2 s `mount/listmounts` poll — the engine is the source of truth, nothing is persisted | [mount_controller.dart](../../app/lib/src/state/mount_controller.dart) |
| Serve list | One 2 s `serve/list` poll, same shape and for the same reason | [serve_controller.dart](../../app/lib/src/state/serve_controller.dart) |
| Bandwidth schedule | One 60 s tick over the saved timetable; it issues `core/bwlimit` **only when the active window's rate changes**, so a quiet day costs no RC traffic at all | [bw_schedule_controller.dart](../../app/lib/src/state/bw_schedule_controller.dart) |
| Scheduler tick | One 30 s tick that dispatches due tasks; returns immediately — before reading anything — while `schedulerPausedProvider` is tripped | [scheduler_controller.dart](../../app/lib/src/state/scheduler_controller.dart) |
| Supervised run outcome | One `job/status` loop per dispatched task at `kOutcomePollInterval` (1 s, deliberately the same cadence `JobsController` already polls at, so supervision adds no engine traffic of its own), with a no-progress watchdog that stops the run after `kStallWindow` (60 min) without progress, and hard-bounded by `kMaxSuperviseDuration` (72 h), the same as the Scheduled-Task `ExecutionTimeLimit=PT72H` and the headless default | [scheduler_controller.dart](../../app/lib/src/state/scheduler_controller.dart) |
| OS background wake | `kDefaultPollMinutes` 15, user-settable from `kPollMinuteChoices` (5–60) and `clampPollMinutes`-clamped on the way in and out, persisted as `scheduler_poll_minutes`. This is the lateness bound for **interval** schedules only — an exact daily/weekly time gets its own OS trigger and is not affected | [registration_policy.dart](../../app/lib/src/state/registration_policy.dart) · [poll_cadence.dart](../../app/lib/src/state/poll_cadence.dart) |
| Disks (Windows) | One `GetLogicalDrives` call every 2 s, also while the window is hidden, or a stick exchanged for another meanwhile would go unnoticed: no disk, engine or network. Only a changed answer, the window focus, a refresh or the start page has the letters asked, asynchronously and each at most once at a time, because a dead network drive can hang. While the window can be seen, removable disks that are there and disks that are missed but keep their letter are asked every 6 s (`kDiskRecheck`), as a card can be changed without the letter going. Fixed disks are not, so they can sleep | [windows_disks.dart](../../app/lib/src/state/windows_disks.dart) |
| Free space (`operations/about`) | Only for places on screen in a window that is not hidden: a disk after 1 min, a remote after 5 min; sooner after changes there, but a remote at most every 30 s and a disk every 2 s; a failed question after ½ min (a disk 10 s), twice as long each time up to 10 min (5 min), but never by itself after a refused sign-in; a Flatpak root without all host files is never asked (no bar); two remotes at a time | [remote_about.dart](../../app/lib/src/state/remote_about.dart) |
| Transfer dispatch | `transferConcurrencyProvider` slots; `0` = unlimited (default), persisted | [jobs_controller.dart](../../app/lib/src/state/jobs_controller.dart) |
| `rcd` readiness | 15 s deadline in `_awaitReady` | [http_rclone_client.dart](../../packages/airclone_rc/lib/src/http_rclone_client.dart) |
| RC call timeout | 30 s per `rpc()` (`core/command` streaming excepted — it has none) | [http_rclone_client.dart](../../packages/airclone_rc/lib/src/http_rclone_client.dart) |
| Transport retry | Exactly one, read-only methods only, never on a timeout — see §7.1 | [http_rclone_client.dart](../../packages/airclone_rc/lib/src/http_rclone_client.dart) |

**RULE — Wrap every RC call inside a periodic poller in try/catch, and cancel the timer in `ref.onDispose`.**

- **Why:** an uncaught error inside a `Timer.periodic` callback tears progress reporting down for the
  rest of the session; a leaked timer keeps polling a disposed provider.
- **Check:** `grep -rn "Timer.periodic" app/lib` — job progress, engine stats, mount, serve,
  bandwidth schedule and the scheduler tick are **all six** that touch the engine or the tasks, the disk
  watch is the seventh, and the only other hits are UI animation timers (drag auto-scroll, the
  multi-QR cycler). An eighth poller is
  a budget decision, not an implementation detail: give it a row above.

**RULE — Console (`JobType.command`) and archive (`JobType.archive`) jobs must NOT consume a transfer slot.**

- **Why:** they run as their own subprocess/stream jobs — a read-only `ls` or a user-initiated
  compress must not stall queued copies.
- **Enforced in:** `_runningCount` in
  [jobs_controller.dart](../../app/lib/src/state/jobs_controller.dart); `_pump` claims the slot
  before the async dispatch so the count stays accurate.

### 7.1 A dropped connection may be retried once — and only for a read

**RULE — Retry a transport failure at most ONCE, and only when the method is on the read-only allowlist. Never retry a timeout.**

- **Why:** the failure this exists for arrived from the field as one line —
  `ClientException: Connection closed before full header was received` — a keep-alive socket that
  died before the response started. It self-healed on the next 1 Hz stats poll, which is exactly what
  makes it worth handling: the same race on a call the *user* made surfaces as a failed listing or a
  failed copy, with no poller to quietly try again a second later.
- **The refuted alternative — retry everything.** A connection-level failure means the request most
  likely never ran, but "most likely" does not justify repeating a call that moves data. A doubled
  `operations/copyfile` is a far worse outcome than an error the caller can see and retry
  deliberately. So `_readOnlyRcMethods` is an **allowlist**, and everything that copies, deletes,
  mounts, writes config or starts a job is deliberately absent from it. **Anyone adding a method to
  that set must read this rule first** — the test is "can this run twice and change nothing?", not
  "is it usually safe?".
- **A `TimeoutException` is not retried either**, and for the opposite reason: a timeout means the
  engine *took* the request and did not answer within 30 s. Sending a second copy piles work onto an
  engine already struggling.
- **Enforced in:** `sendWithConnectionRetry` and `isRetryableRcMethod` in
  [http_rclone_client.dart](../../packages/airclone_rc/lib/src/http_rclone_client.dart) — a free function over
  the method string, so the policy is unit-testable without an engine.
- **Leave evidence, rate-limited per severity.** `_noteTransportFailure` writes at most one
  diagnostics entry a minute for a *recovered* blip (`DiagLevel.info`) and one a minute for a real
  failure (`DiagLevel.warning`), with **separate** budgets so a recovered blip cannot spend the
  minute and silence an outage seconds later. A wedged `rcd` answers nothing, so every poller fails
  in turn and logging each would bury the report in identical lines. Recording the recovered case is
  deliberate, not noise: this retry exists *because* one such blip was recorded in the field and
  could be reasoned about. Silent during `quit()`, where a refused connection is the expected outcome.

**RULE — Keep the capability probes (`operations/about`, `operations/fsinfo`) out of the error channel.**

- **Why:** those two are called on Airclone's *own* initiative to find out what a backend can do, and
  both callers already degrade honestly. A real problem report opened with
  `ERROR : rc: "operations/about": error: Encrypted drive 'X:' doesn't support about` — which is
  simply what crypt-over-S3 says when asked for a quota it has no concept of, working as designed,
  and the first thing the reader had to dismiss. A report exists to make a real problem findable.
- **Enforced in:** `_capabilityProbeMethods` in
  [http_rclone_client.dart](../../packages/airclone_rc/lib/src/http_rclone_client.dart), filtered out inside
  `isEngineFailureLine`.
- **Check:** the match is on the **method name**, not on the message ("doesn't support"), on purpose:
  it survives rclone rewording the sentence, and it cannot swallow that same wording when it
  describes something the *user* asked for and did not get. Both halves are pinned by
  [engine_log_test.dart](../../packages/airclone_rc/test/engine_log_test.dart).

---

## 8. Known gaps

Recorded so they are not mistaken for intent:

| Gap | Detail |
| :--- | :--- |
| Inspector preview bypasses `buildThumbRequest` | Gets the hydration guard, but not the 128 MiB image cap — see §1.2. |

---

## Related

- [00-system-index.md](00-system-index.md) — master router.
- [08-core-architecture.md](08-core-architecture.md) — the `RcloneClient` seam, engine-per-platform,
  and why engine restart is a first-class operation.
- [07-state-context.md](07-state-context.md) — the providers and controllers these rules constrain.
- [10-external-integrations.md](10-external-integrations.md) — the RC surface, FFI and OS
  integrations these budgets are spent on.
- [11-validation-standards.md](11-validation-standards.md) — how the failures above are surfaced to
  the user.
- [12-utility-standards.md](12-utility-standards.md) — the shared formatters used in the size/consent
  messages.
- [15-security.md](15-security.md) — fail-closed artifact verification and engine hardening.
- [18-knowledge-capture.md](18-knowledge-capture.md) — where a new incident-driven invariant gets
  recorded before it lands here.
- [dev/README.md](../../dev/README.md) — release, store and platform operations.
