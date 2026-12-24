---
type: "core"
name: "Explorer Design & Direction"
status: "stable"
dependencies: ["05-app-structure", "06-design-system", "08-core-architecture"]
description: "How Airclone's in-app file explorer becomes intuitive, modern, and native-feeling on every platform — principles, layout, view modes, thumbnails/quick-look over rclone, and a phased plan."
---

# 🧭 Explorer Design & Direction

Airclone's hero is the [in-app file explorer](../features/feat-file-browser.md). This doc raises its
bar from *functional* to *premium* — an explorer that feels as intuitive and native as a best-in-class
desktop file manager, while everything it shows lives on rclone remotes.

**When to read this:** you are about to change the browsing surface — a view mode, the top bar or
path bar, selection, thumbnails, Quick Look, the inspector, mobile navigation — or you picked up a
phase from the explorer redesign plan and need the principles, layout contract and deliberate
non-goals your change has to land inside.

> Airclone has one structural advantage to lean into: **Flutter renders real platform widgets and
> adaptive chrome.** We don't have to *simulate* native with CSS — we can *be* native (Cupertino on
> iOS, Material on Android, real window chrome + menus on desktop) per OS.

## 🎯 Design Principles

- **P1 — Native by host, not by skin.** Host OS font stack + antialiasing, real platform window chrome,
  real platform context menus, platform-correct keybinds (⌘ on macOS, Ctrl elsewhere).
- **P2 — Instant first paint, progressive richness.** Nothing blocks. A directory shows its first page
  immediately and streams the rest; a file shows its kind-icon instantly, then fades in a thumbnail.
  Never a full-screen spinner for a listing, never a blank box for a thumbnail.
- **P3 — One coherent surface from semantic tokens.** Every color is a named, context-scoped token
  (`surface*`, `sidebar*`, `menu*`, `text*`, `primary*`), never raw hex. Dark-first.
- **P4 — One motion signature.** A single ease-out curve (`cubic-bezier(0.25, 1, 0.5, 1)`, 150–300ms)
  on every transition: panel slides, popovers, path-bar morph, tab changes, thumbnail crossfades.
- **P5 — Deliberate selection & direct manipulation.** Toggle, range-with-anchor, marquee, typeahead;
  a clear visual grammar (accent-tinted selection, merged contiguous rows, inset accent ring on drops).
- **P6 — Preview before commit.** Before any copy/move/delete, show count, total size, conflicts, and
  ETA → Confirm/Cancel — routed through the transfers panel (pairs perfectly with rclone job semantics).
- **P7 — Density is a first-class control.** Density lives in reach, not in Settings: the top bar's
  View menu carries the four icon-size presets and the **Thumbnails** toggle. A grid-gap control,
  Folders-First, Show-Size and a double-click-behaviour setting are wanted and unbuilt.
- **P8 — Discoverability without clutter.** Keybind glyphs in menus/tooltips, a shortcuts sheet, and a
  **priority-overflow top bar** that gracefully collapses controls on narrow / dual-pane layouts.
- **P9 — Virtualize everything, always.** Every view windows its items from day one — the difference
  between trustworthy and broken on a 50k-object bucket.

## 🪟 Layout Redesign

Three-zone chrome (floating blurred top bar → sidebar → content → **inspector**) overlaid on our
dual-pane model.

| Region | Contents |
| :--- | :--- |
| **Top bar** (~48px, floating, blurred) | *Left:* sidebar toggle, back/forward, **morphing PathBar**. *Right:* expandable search, view-mode picker, view-settings (sliders), sort, inspector toggle. Priority-overflow collapses low-priority controls when width is tight. |
| **Sidebar** (~220px, collapsible) | Remotes (each with its backend icon), pinned/favorite paths, recents, a transfers entry. Active item gets accent fill. Remotes are the "devices" analogue. |
| **Tab strip** (per pane) | One chip per open tab, `✕` to close, `+` to open another — [`PaneTabStrip`](../../app/lib/src/ui/tab_strip.dart), rendered by both the desktop pane header and the phone browser, with `Ctrl+T` / `Ctrl+W`. A tab is a browser, or the rclone command console (`PaneKind.console`). |
| **Main view** | The active view (list / grid / media / columns) for the focused pane — virtualized. Two sit side-by-side in dual-pane. |
| **Inspector** (~284px, toggleable) | Tabbed details for the selection: Overview (large thumb, name/kind, quick-action pills, media card) and More (hashes/MIME, full path, rclone remote/backend metadata). Multi-select + empty states. `Ctrl+I`. |
| **Status bar** (~24px) | Item count, selection count + aggregate size, current sort, transfer mini-indicator, free/used where the backend exposes it. |

**Dual-pane coexistence:** the top bar, sidebar, inspector, and status bar are *shared chrome* that
reflect the **active pane**. Path history, view mode, sort, scroll and selection belong to the active
**tab**, not to the pane — a pane is a stack of independent sessions, and `BrowserState.tabs` /
`activeTab` overlay the active one onto the pane snapshot
([`browser_controller.dart`](../../app/lib/src/state/browser_controller.dart)). A thin active-pane
accent indicator makes focus unambiguous; the inactive pane is a first-class drop target.
**Single-pane is the default** on desktop (`singlePaneProvider` in
[`pane_layout.dart`](../../app/lib/src/state/pane_layout.dart)); dual-pane is the toggle beside it, and
mobile stacks a single pane.

```
┌──────────────────────────────────────────────────────────────────────────────────────┐
│ ⟨◰⟩ ◀ ▶   ( ☁ s3-prod › invoices › 2026 ▾ )          🔍  ⊞▾  ⚙  ↕Sort  ⓘ            │  top bar (blurred)
├───────────────┬──────────────────────────────────┬──────────────────┬─────────────────┤
│  REMOTES      │  ┃ PANE A (active)                │  PANE B          │  INSPECTOR      │
│  ☁ s3-prod ◀  │  ┃ Name           Size   Modified │  Name      Size  │  ┌───────────┐  │
│  ⬡ b2-backup  │  ┃ 📁 jan            —   Jun 02   │  📁 archive   —  │  │  [ thumb ] │  │
│  🗄 gdrive     │  ┃ 📄 inv-001.pdf 88kB Jun 14 ◀ │  🖼 cover…  1.2MB │  └───────────┘  │
│  🌐 webdav     │  ┃ 🖼 receipt.jpg 1.2MB Jun 15  │  🎞 demo…   44MB │  invoice-001.pdf│
│  PINNED       │  ┃ 🎞 walkthrough  44MB Jun 18  │                  │  PDF · 88 KB    │
│  ★ 2026       │  ┃                              │                  │  ♥  ⤴  ✦        │
│  ⇅ Transfers  │  ┃                              │                  │  [Overview·More]│
├───────────────┴──────────────────────────────────┴──────────────────┴─────────────────┤
│ 6 items · 1 selected · 88 KB · sort: Modified ▾            ⇅ 2 transfers · 41%           │  status bar
└──────────────────────────────────────────────────────────────────────────────────────┘
```

Quick Look (Space) covers the window over a dimmed barrier — chevrons and ←/→ to move, Space/Esc to
close — and goes edge-to-edge fullscreen on touch, where a swipe moves and a tap hides the chrome.
It carries no inspector sidebar ([`quick_look.dart`](../../app/lib/src/ui/quick_look.dart)).

## 🔲 View Modes

Each view renders an rclone entry `{name, isDir, size, modTime, mimeType?, objectRef}` and requests
thumbnails lazily only for the visible window.

| View | Status | Notes | Priority |
| :--- | :--- | :--- | :--- |
| **List** | ✅ have | Virtualized table (Name/Size/Modified/Type). Refine: adjacent selected rows merge into one rounded block, alternating bg, drop-target affordance. | P0 (refinements only) |
| **Grid / icons** | ✅ have | Row-virtualized (column count from width). Card = thumbnail box (icon→thumb crossfade) + centered name pill + optional size. Density is four named icon-size presets in the View menu (`_viewSizePresets`, 72–168px; `setGridSize` clamps to 80–180), not a slider, and tiles take a fixed `Radii.md`. [`file_grid.dart`](../../app/lib/src/ui/file_grid.dart). | — |
| **Media / gallery** | ✅ have | Square-cropped tiles, ~1px gap, fill width; date grouping with sticky floating date header; a play-glyph overlay on video tiles (no duration is computed). Reuses grid thumbnails. [`media_gallery.dart`](../../app/lib/src/ui/media_gallery.dart). | — |
| **Tree** | ✅ have (v0.8, desktop only) | One flat `ListView` over a flattened forest — never a scrollable per level — with a disclosure arrow on folders, indentation by depth (the Name column keeps a minimum width), and the Details columns. Listings are lazy, one `operations/list` per first expand, cached across collapse, session-only. Every row carries the folder it was listed from, and every operation resolves its path from that, never from `state.path` (the v0.5.0 stale-listing invariant). Selection may span folders; transfers group per source folder. Not offered on the touch shell. [`tree_view.dart`](../../app/lib/src/ui/tree_view.dart), [`tree_state.dart`](../../app/lib/src/state/tree_state.dart); plan: [tree-view-plan.md](../../dev/archive-plans/tree-view-plan.md). | — |
| **Columns (Miller)** | build | Cascading columns: select a folder → append a column; ←/→ traverse, ↑/↓ within; per-pane column stack. The strongest "native" signal. **The only unbuilt row** — `enum ViewMode { list, grid, media, tree }` in [`browser_controller.dart`](../../app/lib/src/state/browser_controller.dart) has no fifth member. | P3 |

We deliberately skip disk-usage treemap / "knowledge" views — niche, high effort, not core to a cloud
browser.

## 🖼️ Thumbnails & Quick Look over rclone

The single highest-leverage feature for making *remote feel local*. We already hold an authenticated
[`objectRef`](08-core-architecture.md) and run `rclone rcd`.

> **Default: thumbnails ON, with a choice per place.** This computer is on. Cloud remotes are on too, because an explorer that shows grey rectangles by
> default does not feel local, which is the whole point of the feature. The metered / per-GET concern
> (S3 and friends) is real, and three things answer it: each place can show pictures only or nothing;
> one rule keeps large files, undecodable kinds and, on mobile data, all but small pictures from being
> downloaded unasked; and folders show a picture on this computer only. Generation stays strictly
> visible-window-only and the cache is keyed on content identity, so a re-scroll is free.
>
> [`thumbnail_prefs.dart`](../../app/lib/src/state/thumbnail_prefs.dart) is the owner —
> `thumbnailsOn(remote, prefs)`, with [`thumbnail_rule.dart`](../../app/lib/src/state/thumbnail_rule.dart). [07-state-context.md](07-state-context.md) carries the provider.

It is a **service, not an endpoint.** The design above began as a loopback `GET /thumb?ref=…&size=256`
server; what shipped is
[`ThumbnailService`](../../app/lib/src/state/thumbnail_service.dart), which generates in-process:

1. **Stricter gate first** — a concurrency gate for each place and a stricter one for video
   keyframes, the stricter one always acquired first, because a keyframe capture spins a whole libmpv `Player`
   that competes with the one the user is watching. Android is the exception and captures natively
   through `MediaMetadataRetriever` instead. There is no `ffmpeg` anywhere in the app.
2. **Cache on identity, sealed on disk** — the key is `sha1('fs|path|modTime|size|px')`
   (`thumbCacheKey`), so a change to mod-time or size invalidates the entry automatically. Blobs are
   AES-GCM sealed via `CacheCrypto`; with memory-only mode on, nothing touches disk at all.
3. **Failures are classified, not retried blindly** — bytes that download fine but will not decode are
   recorded in a session-scoped negative cache and only a forced rebuild clears them, while a capture
   that merely *failed* stays retryable — except a video capture that ran out its whole first-frame
   budget, which is remembered too, because it will time out again (`rememberThumbFailure`). A frame
   with no picture in it is treated as a failure and never cached. Disc rips and broadcast
   containers (`kNoThumbVideoExts`: vob, m2ts, mts, m2t, asf) are never thumbnailed at all.
4. **Progressive UI** — kind-icon instant, thumbnail fades in on decode; loading a whole
   folder asks first and keeps a few requests going, behind what is on screen.

The exact slot counts, timeouts, batch sizes and retry backoffs are budgets, not design — they live in
[14-performance-standards.md §2](14-performance-standards.md), which also carries the incident behind
each one. Do not restate a number here.

**Quick Look (Space)** reuses our existing preview renderers (image/text/md/pdf/video/audio), streams
bytes via byte-range (`rclone serve http` / RC) so media is seekable without a full download, with
←/→ navigation across the listing.

> **Feasibility:** lazy windowed generation + immutable cache + ranged reads is fast and cheap even on
> slow backends. Video keyframes / PDF rendering are heavier — gate behind tool availability, low
> concurrency, and always fall back to icon + extension badge. Backends with per-GET cost (S3) ⇒
> strict visible-window-only generation + aggressive caching.

## 🖥️ Native Feel per Platform

- **macOS:** hidden title + native traffic-lights (reserve their inset), optional sidebar/window
  vibrancy, ~10px rounded floating window.
- **Windows 11:** immersive dark titlebar via DWM; force caption color; Mica-like translucency where
  available; native confirm dialogs.
- **Linux:** standard decorations, respect GTK theme.
- **Fonts:** host system stack, antialiased — matching the OS font is itself a core native win.
- **Context menus & keybinds:** one declarative `items[]` model (icon, label, keybind glyph, `danger`,
  `condition`, separators, submenus) → native menus on desktop, sheets on mobile; a platform-aware
  registry auto-swaps ⌘↔Ctrl and surfaces glyphs.
- **Mobile:** touch explorer — single-pane navigation stack, List + Grid + **Media gallery** hero,
  glass header, swipe-back, long-press sheets, pinch-zoom Quick Look, relative dates; same tokens,
  icons, thumbnail service, and selection model.

## ✨ Polish that Closes the Gap

Thumbnails (icon-first crossfade + persistent cache + DPI/size-aware variants + size-scaled radius);
selection grammar (accent fill + merged contiguous rows); drop targets (inset accent ring + tint);
**morphing PathBar** (collapsed → breadcrumbs → editable type-to-navigate, leading remote icon);
floating blurred top bar with content fading under it; Phosphor-style icons (fill-when-active) + a
kind→extension→generic resolver + first-class backend icons for our 70+ remotes; micro-interactions
(`active:scale-95`, spring-in popovers, animated toggles, name-only inline rename); per-view empty/
loading copy; a full platform-aware keyboard map with glyphs surfaced everywhere.

## 🚫 What We Deliberately Don't Copy

A virtual/content-addressed filesystem, a library/onboarding-before-browse, P2P/sync fabric, a tags
database, treemap/AI-sidecar views, and a server-side SQL/event-bus cache. Airclone's source of truth
is **rclone remotes browsed directly** — we copy the *explorer polish and interaction model*, not a
distributed-data platform. Favorites/pins are lightweight local prefs; "feels instant" comes from
sort-on-receipt + short-TTL listing cache + **optimistic in-memory edits on action success**.

## 📌 Side Bar: Pins and Order

One piece of logic for all four styles; a style brings names, colors and rows. What happens is in
[`side_order.dart`](../../app/lib/src/ui/layout_kit/side_order.dart) (`KitSide`, pinning, menu rows, keys), the
dragging in [`side_list.dart`](../../app/lib/src/ui/layout_kit/side_list.dart) (`KitSideList` around the list,
`KitSideRow` around each row), what is kept in
[`side_bar_order.dart`](../../app/lib/src/state/side_bar_order.dart). Each style has one small file:
`explorer_side.dart`, `mac_side.dart`, `linux_side.dart`, `shell/sidebar_side.dart`.

- **A wrong aim must never move files.** A quarter of a row at each edge (6 to 12 px) is the gap beside it: a line, and
  "Pin to ...". The middle is the folder itself: "Copy to ..." or "Move to ...". Files that were at a gap stay meant for
  it for 250 ms, whatever row comes next (another pin, a cloud, a disk), so a hand that slips while letting go pins and
  does not copy. While the list scrolls by itself under files that are held still, it is asked again what is under them
  (`OwnDrag.lookAgain`); where the system drags, a row they are not over any more takes nothing. A pin, a cloud or a heading on its way is a
  `KitSideDrag`, which carries no files, so nothing that takes files can take it.
- **A place is dragged as what it is.** A cloud that is a pin as well moves among the clouds there, and as a pin only over
  the pins.
- **A group can be longer than the window.** Where the line would be out of sight, the label says it: "Below “Quick
  access”".
- **Esc calls off** every drag the app makes by itself (`OwnDrag` in `native_drag.dart`), and does nothing else then.
- **A damaged stored list** loses only the entries that cannot be read, and takes new ones (`stored_change.dart`).
- **One order for all styles.** It is about the user's folders and not about how they are drawn. A style has its own order
  until something is moved; then what was on screen is kept. So nobody's side bar changes by an update.
- **A new pin goes last**, unless it was dropped at a spot. "Reset the order" is about groups and clouds: the pins have no
  order to go back to.
- **Groups without a heading** (Linux Style) are moved by the menu of a place. Home, Recent and All locations stay on top
  there, and between the groups of remotes and disks there is no line when they are neighbours, as before.
- **The start page keeps the order of its groups**: it is a page, not the side bar. The list of a phone that stands for the
  side bar, and the rail of a television, follow it. A menu calls a group what the title on that page says. Places have one
  order everywhere.
- **Airclone's own design shows the pins too**, among its locations, with a pin as icon. Before, they were only on the
  start page and in the command search.
- **Mac App Store:** a dropped folder brings no lasting permission (`bookmarksRequired`), so it is refused, and the label
  says what to do instead, with the words of that style (`KitSide.addFolder`). A folder shown in Airclone can be
  pinned there, as its access is kept already.
- **Not in the settings export**, because Airclone has none for preferences: only the rclone config is exported.

## 🗺️ Phased Plan

Full detail in [dev/plans/explorer-redesign-plan.md](../../dev/plans/explorer-redesign-plan.md).

- **Phase 0 — Foundation:** semantic token theme (ThemeExtensions), system fonts, one motion signature,
  virtualization audit + **incremental/streamed listing** + per-`(remote,path,sort)` listing cache,
  list-view refinements.
- **Phase 1 — Grid + Thumbnails (highest impact):** grid view + the local thumbnail service +
  icon→thumb crossfade + live density controls.
- **Phase 2 — Inspector + Media view + Quick Look.**
- **Phase 3 — Navigation & power-user:** morphing PathBar, Finder-grade selection, keyboard map,
  top-bar priority-overflow, per-pane state model.
- **Phase 4 — Columns + native chrome + transactional transfers.**
- **Phase 5 — Mobile touch explorer.**

**Riskiest unknowns:** rclone listing latency at scale (Phase 0), thumbnail cost over remotes
(Phase 1), per-backend byte-range/seek support (Phase 2), native chrome via platform channels
(Phase 4).

---

## 🔗 Related

- [../features/features-index.md](../features/features-index.md) — every per-screen feature spec this direction has to land inside.
- [../features/feat-file-browser.md](../features/feat-file-browser.md) — the file browser as it exists today: panes, listing, actions.
- [07-state-context.md](07-state-context.md) — the providers that own pane state, listings, thumbnails and view prefs.
- [14-performance-standards.md](14-performance-standards.md) — the concurrency budgets and content-read guards any listing or thumbnail change must respect.
- [06-design-system.md](06-design-system.md) — the semantic tokens P3 requires; never raw hex.
- [05-app-structure.md](05-app-structure.md) — the shell, navigation and layouts the explorer sits inside.
- [08-core-architecture.md](08-core-architecture.md) — the `RcloneClient` seam behind every listing, thumbnail and ranged read.
- [00-system-index.md](00-system-index.md) — master router.
