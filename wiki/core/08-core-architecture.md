---
type: "core"
name: "Core Architecture"
status: "stable"
dependencies: ["01-vision-north-star", "07-state-context", "10-external-integrations"]
description: "The load-bearing architecture: cross-platform framework choice and the single rclone-engine abstraction that powers desktop and mobile from one codebase."
---

# 🧱 Core Architecture

This is the most important document in the repository. Airclone wraps a powerful engine (rclone)
across five operating systems. Two decisions make that tractable:

1. **One UI codebase** for desktop and mobile.
2. **One engine abstraction** — the `RcloneClient` interface — behind which the engine is driven
   differently per platform, while the entire app above it stays platform-agnostic.

> Read this before writing anything that talks to rclone or branches on platform.

**When to read this:** before you add or change a call into rclone, branch on platform (`dart:ffi`
vs spawned `rcd`, Android/iOS vs desktop), touch engine start/quit/restart, or wire a new OS
integration surface (mount, `DocumentsProvider`, File Provider). Also read it when a review asks
*why* a seam is shaped this way rather than what the code does.

---

## 1. Framework Decision

### Primary: **Flutter (Dart)**

Flutter is the only option that satisfies **every** hard requirement — Windows, macOS, Linux desktop
**and** Android + iOS mobile — from one codebase, with proven prior art for *this exact app class*
(a cross-platform app that embeds the rclone library in-process on mobile and ships a polished
Files-app integration).

| Requirement | How Flutter satisfies it |
| :--- | :--- |
| One codebase: Win + macOS + **Linux** desktop | All three are stable, GA targets (Linux is first-class — a gap for some competitors). |
| Android **and** iOS mobile | Flutter's home turf; best-in-class. |
| Embed `librclone` in-process on mobile | `dart:ffi` → C `librclone`, or a gomobile `.aar`/`.xcframework` via a thin platform channel. |
| Drive `rclone rcd` over HTTP on desktop | Trivial: `Process` spawns the bundled binary, `http` POSTs JSON. |
| Drag-and-drop, in **and out** | `super_drag_and_drop` (Rust-backed, real OS payloads) + `desktop_drop`. |
| System tray + quick actions | `tray_manager`. |
| Desktop FUSE mount | Spawn the bundled `rclone mount` against WinFsp/macFUSE/FUSE3 — no framework limit. |
| Android `DocumentsProvider` / iOS File Provider | Native Kotlin/Swift host code calling the same in-process engine. |

**The decisive point:** the storage-bridge layers that make a remote *appear in the system Files
app* **must be native per platform regardless of framework** — a Kotlin `DocumentsProvider` on
Android, a Swift `NSFileProviderReplicatedExtension` on iOS. No framework abstracts these away.
Flutter therefore loses nothing there that any competitor would keep, while winning on Linux desktop,
mobile maturity, drag-out support, and bundle size.

**Language posture:** Dart for ~95% of the app (UI, state, the `RcloneClient` abstraction);
Kotlin + Swift only for the unavoidable native storage bridges and background services; Go (vendored,
pinned) only as the build-time source of the `librclone` artifacts.

### Runner-up: **Tauri 2 (Rust core + web frontend)**

Tauri 2 is the documented fallback and the better choice **if Airclone's center of gravity shifts to
desktop-first with mobile deferred** — it has the smallest binaries (OS WebView, no bundled Chromium)
and a web frontend many developers already know. Its weakness is precisely mobile: less proven, and
the hardest mobile features (`DocumentsProvider` + foreground sync) get **no framework help** — you'd
hand-write the same Kotlin/Swift as under Flutter, on a less-proven mobile shell.

**We would switch to Tauri 2 if:** the iOS in-process-engine path proves blocking in the Phase 0
spike (low probability — prior art exists), desktop "native file-manager polish" becomes the dominant
driver with mobile shelved, or the team's velocity strongly favors TypeScript/Rust over Dart.

**Rejected:** .NET MAUI (no official Linux desktop — disqualifying), React Native (no Linux desktop;
weak desktop drag-and-drop), Electron + Capacitor (two native shells = two integration codebases +
Chromium bloat), Kotlin/Compose Multiplatform (cleanest mobile-engine alignment but weakest desktop
tray/drag-drop tooling and experimental iOS FFI today — honorable mention).

---

## 2. Layered Architecture

Four strictly-ordered layers. The **`RcloneClient`** interface (§3) is the load-bearing seam:
everything above it is platform-agnostic Dart; everything below it is per-platform transport + native
bridges.

```mermaid
flowchart TB
    subgraph UI["UI LAYER — Dart/Flutter widgets (shared)"]
        DUAL[Dual-pane browser] & WIZ[Add-remote wizard] & JOBS[Job monitor] & MNT[Mount / Serve] & SCHED[Scheduler] & SET[Settings / onboarding]
    end
    subgraph STATE["APP / STATE LAYER — Dart (shared)"]
        RQ[Server-state cache + ONE poller<br/>jobs · listings · stats] & CS[Client-state<br/>panes · selection · clipboard · prefs]
        DOMAIN[Domain models<br/>Remote · File · Job · Provider · MountSpec · SyncPair] & SAFE[Safety layer<br/>dry-run · confirm · resync gate]
    end
    subgraph CTRL["RCLONE CONTROL ABSTRACTION — Dart interface (shared)"]
        IFACE["RcloneClient<br/>rpc(method, params) → json<br/>+ lifecycle: start / quit / restart / status"]
    end
    subgraph ENGINE["ENGINE LAYER — per platform"]
        direction LR
        subgraph DESK["Desktop + Android"]
            HTTP[HttpRcloneClient] --> RCD["rclone rcd (spawned binary)<br/>loopback HTTP + Basic auth"] -.-> FUSE["rclone mount<br/>WinFsp / macFUSE / FUSE3"]
        end
        subgraph SANDBOX["iOS + Mac App Store"]
            FFI[FfiRcloneClient] --> LIB["librclone (in-process)<br/>dart:ffi, one worker isolate"]
            OBJ["LibrcloneObjectServer<br/>(loopback byte bridge)"] --> LIB
        end
    end
    UI --> STATE --> CTRL --> ENGINE
    IFACE -. implemented by .-> HTTP
    IFACE -. implemented by .-> FFI
```

- **UI layer (shared Dart):** pure presentation + gestures. Knows nothing about transports.
- **App/state layer (shared Dart):** *server-state* (listings, job status, stats — cached & polled)
  and *client-state* (active panes, selection, clipboard, view prefs); typed domain models; the
  provider-form engine; the safety layer (dry-run, destructive-action confirmation, bisync gating).
- **Control abstraction (shared Dart):** the `RcloneClient` interface — one `rpc()` method + an
  engine-lifecycle contract. The entire surface the upper layers depend on.
- **Engine layer (per platform):** two concrete `RcloneClient` implementations plus the native
  storage bridges, which call the same engine core (shared config + cache).

---

## 3. The Key Decision — rclone Engine Integration Per Platform

rclone exposes exactly **one control surface**: the Remote Control (RC) API — JSON-in/JSON-out
methods named `category/method` (`sync/copy`, `operations/list`, `config/providers`, `job/status`,
`mount/mount`). Crucially, **the identical method/params surface is available whether driven over
HTTP or in-process.** This is the foundation of Airclone's portability.

**This table is the one owner of "which engine runs where."** It has exactly three shipped cases, and
[`_resolveEngineMode`](../../app/lib/src/state/engine_controller.dart) plus the pure, unit-tested
[`resolveEngineMode()`](../../app/lib/src/state/engine_mode.dart) are the code that decides. Any other
document that states the rule is stale by construction — link here instead.

| Platform | Strategy | Mechanism | Rationale |
| :--- | :--- | :--- | :--- |
| **Win / macOS / Linux desktop** | Spawn `rclone rcd`, drive over HTTP | Bundled binary; `rcd` bound to `127.0.0.1:<free port>` with per-session Basic credentials; POST JSON | Crash isolation (daemon crash ≠ app crash); **swap the binary to upgrade rclone independently**; real FUSE mounts need the binary anyway; the most mature path. |
| **Android** | **The same spawned `rcd`, over the same loopback HTTP** — `HttpRcloneClient`, exactly as desktop | The rclone **executable** shipped as a per-ABI native library (`librclone.so` in `jniLib`), because `nativeLibraryDir` is the one place Android still permits `exec()` under W^X at targetSdk 29+ | It works, and it keeps Android on the identical, most-exercised transport. `_resolveEngineMode` **short-circuits to `EngineMode.binary` before the setting is even read** — engine choice is desktop-only. |
| **iOS** | Embed `librclone` — the **only** option | `dart:ffi` → the C ABI, in-process, on one long-lived worker isolate | iOS forbids `fork()`/`exec()` of bundled binaries. Linking the library is the only legal way to run rclone on iOS. |
| **Mac App Store** | Embed `librclone` — forced | Same FFI path; `subprocessAllowedHere` is `false` in a `--dart-define=AIRCLONE_MAS=true` build, so the spawn branch is const-folded out | A sandboxed app may only execute code bundled and signed with it, and an `inherit`-sandboxed child cannot receive the security-scoped folder grants the parent holds — rclone would be unable to read the folders the user just picked. |
| **Desktop (option)** | librclone in-process | `dart:ffi` → `librclone.{so,dll,dylib}`, selectable in Settings | Available, **not the default** — the spawnable binary stays the desktop default for the crash-isolation and independent-upgrade reasons above. |

The original design put `librclone` on Android too, via a gomobile `.aar`. That was superseded: the
bundled-executable route landed first, works, and avoids a second engine build to maintain. The
librclone constraints in §3.1 therefore bind **iOS and the Mac App Store**, not Android.

### Binary startup probes

The desktop controller remembers successful version probes for a binary's
resolved path, size and timestamps. When managed and bundled copies both
exist, their probes run concurrently. The reported version from the running
engine still determines whether it meets the minimum.

Airclone can reuse a witnessed config location when it can revalidate the
resolution inputs and the first matching file. It reads the current header
to check encryption. An unfamiliar search path, flags, or an unreadable
header takes the normal probe path. The startup hints contain paths and
version strings and are optional. When the engine does not start after a hint
was used, all hints are dropped and rclone is asked again, once, so a program
that no longer runs gives way to the other one. RC readiness uses shorter
initial polling with backoff for slow starts.

### Read-only device browsing during startup

The native shell can list device locations before the engine is ready.
The startup reader supplies directory metadata through the same pane model.
It does not read file bytes or perform file operations. Its rows are those
rclone lists with `copy_links`: links are followed, dead ones left out. A command
works before the engine only if its id is in `AppCommand._windowOnly`, or it is
about a folder of the device; any other id waits. When RC is ready,
the browser refreshes in place so the pane keeps its tab, selection, focus
and scroll state. Saved cloud tabs use anonymous placeholders until the
remote list can be read, and the startup surface does not persist listings.

### The single internal interface

Both transports satisfy this one Dart interface. **The UI/state layers depend only on this; they
never know which transport is live.**

```dart
/// The ONE seam. `method` == an rclone RC method string ("sync/copy", etc.).
/// params/return are the identical JSON shapes for HTTP and librclone.
abstract interface class RcloneClient {
  Future<Map<String, dynamic>> rpc(String method, [Map<String, dynamic> params]);

  Future<void> start();            // desktop: spawn rcd & await core/version; in-process: RcloneInitialize()
  Future<void> quit();             // desktop: core/quit then kill; in-process: RcloneFinalize()
  Future<void> restart();          // FIRST-CLASS op (see §3.2) — rclone has no core/restart
  Future<EngineStatus> status();   // non-throwing lifecycle snapshot

  /// An authenticated reference to an object's raw bytes (previews, thumbnails,
  /// media, hand-off). SYNCHRONOUS — it mints a reference, it does not fetch.
  ObjectRef objectRef(String fs, String remote);
}

class ObjectRef {                  // a URL + the headers that authenticate it
  const ObjectRef(this.url, this.headers);
  final String url;
  final Map<String, String> headers;
}

enum EngineState { stopped, starting, running, error }

class EngineStatus {               // state + version + human-readable detail
  const EngineStatus(this.state, {this.version, this.message});
  …
}
```

The byte path is that URL + header pair, never a stream: rcd's `--rc-serve` file server answers it on
the HTTP engine, and `LibrcloneObjectServer` — a tiny loopback server with a per-session Bearer token —
answers it in-process with the identical shape, so **every preview widget works unchanged** whichever
engine is live.

- **`HttpRcloneClient`** — spawns `rclone rcd <user extraArgs…> --rc-addr 127.0.0.1:<free port>
  --rc-user airclone --rc-pass <24 random bytes, base64url> --rc-serve
  --rc-job-expire-duration 24h [--config <path>]`, injects Basic auth, POSTs `rpc()` to
  `http://<addr>/<method>`. The user's own engine flags go **first** because pflag lets the last
  occurrence of a repeated flag win, so the loopback bind and per-session credentials always override
  anything pasted into the engine-flags setting. Hardening options that are *not* built (unix socket,
  named pipe, TLS on the RC surface) are tracked as residual risk in
  [15-security.md](15-security.md).
- **`FfiRcloneClient`** — calls `RcloneInitialize()` once, marshals `rpc()` to
  `RcloneRPC(method, inputJSON) → (outputJSON, status)` on a background isolate (calls block), frees
  output with `RcloneFreeString`.

Because the JSON surface is byte-for-byte identical, **~95% of Airclone is transport-agnostic** and
written once.

### 3.0 Where that interface LIVES: the `airclone_rc` package boundary

Since v0.20.0 the seam and both engines are a package, `packages/airclone_rc/`, which the app
depends on by path. It is [published to pub.dev](https://github.com/GigaionLLC/Airclone/issues/6)
when the typed API lands. See [the plan](../../dev/plans/airclone-rc-package-plan.md).

**In the package** (`packages/airclone_rc/lib/src/`): `RcloneClient` and `ObjectUploader`,
`HttpRcloneClient`, `FfiRcloneClient`, the librclone FFI bindings, `LibrcloneObjectServer`,
`WindowsChildJob`, and the models that parse RC responses (`RcloneFile`, `RcloneProvider`,
`MountInfo`, `ServeServer`, `TransferItem`, `TransferredItem`).

**Still in the app**, because each is Airclone product logic and not rclone plumbing:
`rclone_engine.dart` (finding, downloading and Store rules for the binary), `web_rclone_client.dart`
(Airclone's own Web UI server), and the `Job`, `Remote` and `MountOptions` models.

Four rules keep the boundary real:

- **P1. The package imports neither the app nor Flutter.** Its `pubspec.yaml` has no `flutter:`
  SDK entry, so an accidental `package:flutter` import fails at `dart pub get`; a `ci.yml` step
  fails on any `package:airclone/` import.
- **P2. `RcloneClient` never grows.** A new ability becomes a separate capability interface —
  `ObjectUploader` is the precedent — because 24 test fakes and every outside implementation
  would otherwise have to grow a member they do not care about. The typed API now being built
  sits OVER `rpc`, never inside the interface.
- **P3. A host's log sink only ever receives filtered lines.** At `-vv`/`--dump` rclone echoes
  request headers carrying the rc credentials, so the client keeps only its own failure lines,
  de-duplicated and capped, and hands those to the `RcloneLogSink` the host passed. Airclone
  passes `logEngineEvent`, so redaction still happens at ingest in `state/diagnostics.dart`. The
  default sink discards; `echoEngineLines` prints everything and is development-only.
- **P4. A host names its own children.** `instanceTag` is required with no default: it prefixes
  the PID markers and lock in the system temp dir that the orphan-`rcd` reaper matches on, and
  two apps sharing a tag means one SIGKILLs the other's live engine. Airclone passes
  `'airclone'`, which is what its markers have always been called.

### 3.1 librclone constraints to design around

These bind the **in-process** engine — iOS and the Mac App Store — not Android, which spawns.

- **`operations/uploadfile` and `core/command` are NOT available in librclone** (they need raw HTTP
  request/response objects). Do uploads via `operations/copyfile` / `sync/copy` from a local path, and
  reach console verbs through the fail-closed argv→RC translator rather than `core/command`.
  `operations/uploadfile` is in fact never called from *either* client.
- **No crash isolation in-process:** a fatal in rclone takes the app down. Validate inputs, structure
  RPC errors, pin a known-good rclone tag.
- **Cannot hot-swap** the embedded library. iPhone and iPad keep one framework for each of the
  two newest rclone versions (1.76.1 and 1.75.2), and the Mac App Store build one dylib for each
  of those same two versions in `Contents/Frameworks`; only the chosen one is opened at start
  (two Go runtimes never share a process). A different choice takes effect after restarting the
  app, and the current version remains the fallback when the chosen one is missing or does not
  start. The list of the two newest rclone versions is compiled into the signed app; Apple
  re-signs the frameworks on upload, so the system signature is the integrity check, not a
  stored byte hash.
- **Measured in the 2026-12-30 proof (run 52840983838, when both apps carried four engines; today both carry the two newest rclone versions):** opening the chosen engine took 5.06-6.18 s
  on the sandboxed Mac App Store build and added 42-46 MB RSS at start (43.2 MB mean; the
  current-version-only copy took 5.58 s and added 49 MB); on the iPhone simulator it took
  0.23-0.34 s. Simulator memory is not comparable with a phone (it read 500-587 MB and moved both
  ways), so real-device memory is still unmeasured. The Mac App Store app is 159.0 MB larger zipped
  (259.6 vs 100.6 MB), the unsigned iPhone/iPad IPA 66.3 MB larger (115.0 vs 48.6 MB). Per-version
  tables and what was not measured: [`dev/apple-engines/README.md`](../../dev/apple-engines/README.md).

### 3.2 RC limitations that force a first-class engine **restart**

Treat **engine restart** as a core, well-tested operation. These all require a restart or out-of-band
handling:

1. **Cache/temp path changes** — `config/setpath` only sets `path`; `CacheDir` desyncs. ⇒ restart.
2. **No safe "is config encrypted?" check** — `config/get` *hangs* on a locked config. ⇒ detect
   encryption **out-of-band before any RC call**.
3. **Locked-config deadlock** — a locked encrypted config blocks rclone on stdin and freezes the RC
   server. **`--ask-password=false` is NOT a workaround** (it crashes rclone). ⇒ gate startup behind
   a password check; feed `RCLONE_CONFIG_PASS` via env; never use `--ask-password=false`.
4. **No `core/restart`** (only `core/quit`) ⇒ Airclone implements restart (quit + respawn on desktop;
   Finalize + Initialize on mobile).
5. **Global flags & VFS filters are captured at startup** ⇒ persistent per-mount filters need startup
   flags / a dedicated engine instance, not a per-call `_filter`.
6. **No RC self-update** ⇒ Airclone does its own download + SHA256-verify + swap (desktop) / ships a
   new build (mobile).

See [10-external-integrations.md](10-external-integrations.md) for the full RC surface map, and the
[Logic Index](../logic/logic-index.md) for the transport-implementation docs.

---

## 4. Two ways to touch files: in-app explorer (primary) vs OS mount (convenience)

Airclone gives a remote two faces. **Know which is the performant path:**

| | **In-app file explorer** (primary) | **OS mount / system Files** (convenience) |
| :--- | :--- | :--- |
| How it transfers | Direct RC calls: `operations/copyfile`/`movefile` (**server-side** within a remote — bytes never leave the cloud), streamed `sync/copy` across remotes, `operations/uploadfile`/local-path for OS↔remote | Kernel/FUSE or SAF I/O through the **VFS cache** (write-back, chunking, cache eviction) |
| Upload / move performance | Fast — no VFS round-trip; same-remote moves are instant server-side ops | Slower — uploads and moves stage through the VFS cache before commit |
| Where it works | Inside Airclone's UI (drag-and-drop, multi-select, jobs) | Inside *any other app* (Office, editors, the OS file picker) |
| Role | **The hero surface** — everyday browse/transfer/sync | A bridge so a remote is reachable outside Airclone |

**Design rule:** route everyday file work through the in-app explorer; offer mount/system-Files for
interop with other apps, and surface its VFS trade-off honestly. The in-app transfer engine
(stat-then-dispatch, server-side where possible, single shared job poller) is specified in
[05-app-structure.md](05-app-structure.md) and the file-browser feature doc.

### Making a remote "appear in the OS file explorer" — native per platform

**There is no cross-platform shortcut.** The Flutter UI manages it; the bridge is platform code
calling the same engine core.

| Platform | Mechanism | Engine | Native code |
| :--- | :--- | :--- | :--- |
| **Windows** | FUSE mount as drive letter via **WinFsp** (`--network-mode` for Explorer stability) | spawned `rclone mount` | Detect/install WinFsp |
| **macOS** | FUSE mount at `/Volumes/<name>` via **macFUSE** or **FUSE-T** (no-kext) | spawned `rclone mount` | Detect/install driver |
| **Linux** | FUSE3 mount via `fusermount3` | spawned `rclone mount` | Mind AppArmor (recent Ubuntu) |
| **Android** ⏳ | **`DocumentsProvider` (SAF)** → remote appears in system Files & to any SAF-aware app | the spawned `rcd` + VFS cache | **Yes — Kotlin. Not written yet.** |
| **iOS / iPadOS** ⏳ | **`NSFileProviderReplicatedExtension`** → appears in Files | in-process librclone in the extension | **Yes — Swift. Not written yet.** |

The two ⏳ rows are **design, not code**: there is no `DocumentsProvider` under `app/android/` and no
extension target under `app/ios/`. The notes below are the constraints the work must land inside, kept
because they are the expensive part; they are not a description of shipped behaviour.

**Android is not a real FUSE mount** — that needs root (`/dev/fuse` is SELinux-blocked for ~99% of
users). The correct bridge is a custom `DocumentsProvider`: implement `queryRoots` (one row per
remote — **must be instant**, return cached remotes synchronously), `queryChildDocuments`
(`operations/list`), `queryDocument` (stat), `openDocument` (`ParcelFileDescriptor`). Random access
needs the VFS cache on local disk; writes are *download-modify-reupload on close*, run off the binder
thread.

**iOS** uses a separate File Provider extension target sharing config/cache with the host app via an
**App Group**. Hard constraints: ~**20 MB** extension memory cap (never load whole media — stream to
disk in bounded chunks) and **no true streaming through Files** (whole-file up/down, like iCloud
Drive). For real range playback, expose a separate in-app `rclone rcd` HTTP server with range headers.

Desktop mount must **auto-detect and offer to install** the FUSE provider (via `mount/types`) and
expose the VFS options panel. The options themselves, their defaults and the field incident behind
them are owned by [14-performance-standards.md §6](14-performance-standards.md) and
[`mount_options.dart`](../../app/lib/src/rclone/models/mount_options.dart) — do not restate a value
here.

---

## 5. State, Config & Secrets (summary)

Full detail in [07-state-context.md](07-state-context.md) and [15-security.md](15-security.md).

- **Two state categories:** *server-state* (listings/jobs/stats — cached, deduped, polled by **one
  shared ~1 Hz poller** keyed by `_group`) and *client-state* (panes, selection, clipboard, prefs).
- **`rclone.conf` is the engine's file** — every *per-remote* mutation goes through `config/*`, never a
  hand-edited section. Whole-file operations are the deliberate exceptions, and each one quiesces or
  restarts the engine around the write: the out-of-band encryption probe (§3.2), the automatic backup
  ring and its restore ([`config_backups.dart`](../../app/lib/src/state/config_backups.dart)), a
  replace import (`replaceConfigFile` in
  [`config_transfer_controller.dart`](../../app/lib/src/state/config_transfer_controller.dart), which
  snapshots before it overwrites), and native config encryption set/change/remove, for which no RC
  method exists ([10-external-integrations.md](10-external-integrations.md) §5). Credentials live
  there, never in app stores.
- **App settings & layout** in a small typed local store (window bounds, pane weights, theme, mount
  registry, scheduler jobs).
- **Secrets:** detect config encryption out-of-band; gate startup behind a password prompt; export
  `RCLONE_CONFIG_PASS` to the engine (never persist it); OS-keychain opt-in; a transient random RC
  password per desktop session (the user name is the constant `airclone`), bound to loopback TCP.
  In-process mobile librclone has **no network attack surface**.
- **Dynamic remote forms** are generated from cached `config/providers` (Type→widget mapping,
  `Examples`/`Exclusive`, `Provider` conditionals, Advanced expander, `IsPassword`/`Sensitive`), and
  the **interactive/OAuth state machine** drives `config/create`/`update` with
  `opt.nonInteractive` + `continue`/`state`/`result`.

---

## 6. Build Roadmap (pointer)

The phased plan (Phase 0 spike → Phase 1 desktop MVP → Phase 2 mobile → Phase 3 advanced) and the
full risk register live in the active plan:
**[dev/plans/cross-platform-architecture-plan.md](../../dev/plans/cross-platform-architecture-plan.md)**.

The four highest-risk unknowns — all engine/platform-seam, not UI — are spiked **first**: iOS
`librclone` xcframework, the dual-transport `RcloneClient`, the Android `DocumentsProvider` bridge,
and first-class engine restart + out-of-band encryption detection.

---

## 🔗 Related

- [07-state-context.md](07-state-context.md) — the providers and controllers that sit directly on top
  of the `RcloneClient` seam and own listings, jobs and engine lifecycle.
- [10-external-integrations.md](10-external-integrations.md) — the concrete RC method catalogue,
  platform channels and native bridges this doc only names.
- [14-performance-standards.md](14-performance-standards.md) — the concurrency budgets, single-poller
  rule and lifecycle invariants that keep this architecture from regressing.
- [15-security.md](15-security.md) — RC auth, config encryption and the secrets rules §5 summarises.
- [01-vision-north-star.md](01-vision-north-star.md) — the product goals the two architecture
  decisions serve.
- [dev/README.md](../../dev/README.md) — how the engines in §3 are actually built, bundled, signed and
  shipped per platform.
- [cross-platform-architecture-plan.md](../../dev/plans/cross-platform-architecture-plan.md) — the
  phased build plan and risk register §6 points at.
- [00-system-index.md](00-system-index.md) — master router.
