---
type: "core"
name: "App Structure & Layouts"
status: "stable"
dependencies: ["06-design-system"]
description: "The application shell, navigation models, and screen layouts for desktop and mobile, with wireframes."
---

# 🏗️ App Structure & Layouts

Airclone is **one product in two layouts and three input models**. The same domain models,
`RcloneClient`, and component primitives back all of them; only the shell and the navigation model
differ. Mobile is **not** a shrunken desktop — it is touch-first, single-pane by default, and its
second pane is an opt-in the user toggles rather than a standing commander; and a television is the
mobile shell wrapped for a five-key remote, not a fourth design.

**When to read this:** you are adding or moving a surface in the app shell — a toolbar verb, a
sidebar entry, a pane or tab, the job panel, a bottom-nav tab or the FAB — and need to know where it
belongs on desktop versus mobile versus a television, and which form factor the change must not
break.

---

## 🖥️ Desktop — File Explorer + Dual-Pane Commander

A **rebuilt file explorer purpose-built for rclone** — this in-app browser is the **primary, hero
surface** of Airclone, not a fallback for the OS mount. It **opens single-pane**: one wide explorer,
because that is the shape a file manager is expected to have (`singlePaneProvider` defaults to
`true`). The `Split` button beside `+` for a new tab turns it into the **dual-pane commander** — *two browsable locations plus
an action between them* — which is the mode the pane-to-pane mechanics below describe; all of them
work single-pane too, they just aim at the pane you are in. Either way it opens **many remotes at
once** (each pane has tabs; any tab targets any remote + path), lets you **add and configure remotes
inline**, and supports **full in-app drag-and-drop** — including dropping OS files directly **onto a
folder row**, exactly like dragging into a folder in a native explorer.

> **Why the in-app explorer is the performant path (and mount is the convenience).** In-app actions
> call the rclone RC surface **directly** — server-side `copyfile`/`movefile` within a remote (no
> bytes leave the cloud), streamed `sync/copy` across remotes — so uploads/moves **bypass the VFS
> cache** entirely. The OS mount is offered as a convenience for using a remote inside other apps, but
> its VFS write-back/cache layer makes uploads and moves slower; Airclone steers everyday file work to
> the in-app explorer and treats mount as secondary. See
> [08-core-architecture.md §4](08-core-architecture.md).

**Anatomy**

- **Global toolbar (top, 44px):** sidebar show/hide · the Airclone wordmark + version (quieted on the
  OS skins) · a **bandwidth-limit popup menu** — fixed presets (Unlimited / 1M / 5M / 10M / 50M /
  100M) plus "Schedule…", not a slider
  ([bandwidth_control.dart](../../app/lib/src/ui/bandwidth_control.dart)) · the inspector toggle (Ctrl+I) · the transfers-dock toggle · then, **only in Advanced
  mode**, Saved tasks, Serve / Share on LAN and Mount as a drive — the last two also hidden outright
  where policy forbids them (the sandboxed Mac App Store build) · keyboard shortcuts (F1) · Settings,
  which is where the look and the theme live. The **file verbs are not here**, on purpose: they sit next to
  the rows they act on. `Split` is in the address row of a pane, after `+`. Add-remote is on the sidebar's CLOUD header; Copy / Move to the other side,
  "Copy / Move / Sync…" and Compare are on the pane's command bar and its row context menus.
  [top_bar.dart](../../app/lib/src/ui/shell/top_bar.dart).
- **Left sidebar (240px default, collapsible *and* drag-resizable):** four labelled, collapsible
  groups in this order until the user drags them to another — **LOCATIONS** (folders the user added and
  pinned folders, with its own `+` picker; dropped folders are pinned where the line is; no `+` on iOS, which has no filesystem to pick from), **FROM EXPLORER** (the file manager places of this computer, named `From Finder` on a Mac and `From the file manager` on Linux; shown only when there are places and `LayoutOptions.explorerPlaces` is on), **DISKS**
  (auto-detected, and the header is rendered only when the list is non-empty — a heading over nothing
  is worse than no heading), then **CLOUD** (the rclone remotes, with a `+` popup offering *Add a
  remote…* / *Encrypt a remote…*). Local locations sit **above** the cloud remotes, under their own
  header, not below a divider. A new user finds LOCATIONS and CLOUD open and FROM EXPLORER and DISKS closed; the first choice is kept in `collapsedSectionsProvider` (`collapsed_sidebar_sections`, [local_locations.dart](../../app/lib/src/state/local_locations.dart)). A row is an icon + the name + (on skins that ask for it) the remote
  type, and a `⋮` menu (also on a right click) offering **Test connection · Edit remote… · Duplicate remote… ·
  Remove · Move up · Move down · Move the group** — mount, serve and browse are reached elsewhere. A name too long for its row is **not** ellipsised:
  line one stays at full size and the overflow continues on a second line in smaller text
  (`OverflowName`), because remotes whose names differ only in the last two characters otherwise
  render as identical rows. A name that fits is untouched — nearly every row. Removing every remote
  at once is deliberately **not** here: it lives in Settings, behind a named list and an
  acknowledgement ([15-security.md §3.3](15-security.md)).
- **Browser (center stage):** one pane, or two independent ones side by side over a draggable,
  persisted divider. Each has **tabs**, and a tab has a *kind* — a **browser** tab (a remote + path)
  or a **console** tab running the rclone command console, opened from the `+`-adjacent terminal
  button on the tab strip. A browser tab can have a console **below its files** as well, from the
  `Console` button or `Ctrl+J`: [with_console.dart](../../app/lib/src/ui/with_console.dart), in every
  look (`PaneKind` in
  [browser_controller.dart](../../app/lib/src/state/browser_controller.dart),
  [tab_strip.dart](../../app/lib/src/ui/tab_strip.dart)). A browser tab carries its own provider
  switcher + editable path bar + breadcrumb, sortable columns (Name / Size / Modified / Status), and
  a per-pane filter box. Panes/tabs retarget to any remote — Drive left, S3 right, cloud-to-cloud in
  one drag; either pane opens more tabs rather than forcing a second window. **A pane with no
  location open is not blank:** once at least one remote exists it renders `HomeView`, the pane's
  quick-access home — Favorites · Recent · This device · Cloud as tiles, over a filter field
  ([home_view.dart](../../app/lib/src/ui/home_view.dart)) — which is what a user sees on every
  launch. A pane never says "Empty folder" over a listing rclone shortened: when a `crypt` remote's
  key does not match its data, rclone drops the entries it cannot decrypt and still answers 200, so
  the pane counts those notices across its own request and reports **"N items hidden"** instead
  ([07-state-context.md](07-state-context.md), `hiddenUndecryptable`). On the OS skins that ask for
  it, single-pane mode **hoists** the active pane's toolbar to a full-width band above the sidebar,
  which changes the shell's top-level layout — so a change to the toolbar has to be checked in both
  modes.
- **Inspector (right, 300px, toggleable):** a details column beside the panes, off by default and
  toggled from the top bar or Ctrl+I (`inspectorVisibleProvider`,
  [inspector_panel.dart](../../app/lib/src/ui/inspector_panel.dart)). What it *shows* is owned by
  [20-explorer-design.md](20-explorer-design.md); what matters here is that it is a shell region, and
  the shell is `top bar · [ sidebar | explorer | inspector ] · jobs dock · status bar`.
- **Transfer / Job panel (bottom, dockable):** persistent, and the always-on observability surface.
  Two tabs, not three: **Transfers** (the live per-file strip over the job list — type, source → dest,
  per-file progress, speed, ETA, status, with Stop / Stop-all / Clear-finished) and **Recent
  activity**, which reads `core/transferred` from the engine rather than keeping a history of its own.
  There is no search. *Scheduled* work is not a dock tab — saved transfers live in the Tasks dialog,
  backed by `tasksProvider` and run by `schedulerProvider`. See
  [jobs_dock.dart](../../app/lib/src/ui/jobs_dock.dart).
  **Resizable, and everything in it has to grow with it:** drag its top edge, double-click that
  edge, or use the chevron in its tab strip. The live per-file strip (`StatsPanel`) takes up to half
  the dock's height rather than a fixed box — a dock the user made taller that still shows three
  in-flight files is the bug report "the transfers list is compacted … I couldn't resize it". A job
  moving more files than its row shows offers a tappable expander, never a dead "+N more".
- **Status bar (bottom, 24px):** on the left the engine-health dot and its label (`engine ok · rclone
  <version>`, or the phase when it is not ready); on the right a summary of the **active pane** —
  item count · selection count and size · free-of-total space — and, on the skins that ask for it,
  the Details / Large-thumbnails view switcher for that pane. It carries **no** Mount or CLI button
  and **no** aggregate speed/jobs/ETA readout: mount moved to the top bar (Advanced + policy), the
  console has its button in the top bar, and live transfer figures belong to the dock above it.

```
┌────────────────────────────────────────────────────────────────────────────────────────────────┐
│ ☰  ◉ Airclone v0.8.0                                                   [bw ▾] [i] [⇅] [F1] [⚙] │
├────────────────┬───────────────────────────────┬──────────────────────────┬────────────────────┤
│ LOCATIONS    + │ ⊞gdrive ⊞dropbox >_console +  │ ⊞s3:backups ⊞gdrive   +  │ DETAILS          ✕ │
│  📁 Projects   │ [gdrive ▾]  ⌂ › Work › Q1     │ [s3:backups ▾] ⌂ › 2026  │ ┌────────────────┐ │
│  📁 Photos     │ 🔎 filter…             ⇅ Name │ 🔎 filter…    ⇅ Modified │ │  hero.png      │ │
├────────────────┼───────────────────────────────┼──────────────────────────┼────────────────────┤
│ DISKS          │ 📁 designs/            —   2d │ 📁 jan/        —   5 Jan │ │   (preview)    │ │
│  💽 Local C:   │ 📁 contracts/          —   1w │ 📁 feb/        —   3 Feb │ └────────────────┘ │
│  💽 SD card    │ 📄 plan.pdf        2.1MB   3h │ 📄 plan.pdf  2.1MB today │ 8.4 MB · PNG       │
│ CLOUD        + │ 📄 budget.xlsx     140KB   1d │ 📄 notes.md    4KB today │ 1920 × 1080        │
│  ☁ Google Drive│ 🖼 hero.png        8.4MB   2h │                          │ modified 2h ago    │
│  ☁ S3 backups  │                               │    (drag A → B = copy)   │ gdrive:/Work/Q1    │
│  ☁ OneDrive   ⋮│                               │                          │                    │
├────────────────┴───────────────────────────────┴──────────────────────────┴────────────────────┤
│ [Transfers] Recent activity                                                  ⌃ [Stop All] [⌫]  │
│ ▸ Copy  gdrive:/Q1/hero.png → s3:backups/2026   ▓▓▓▓▓▓░░  73%  8.4MB/s  ETA 0:03               │
│ ▸ Sync  Local C:/Photos → onedrive:/Photos      ▓▓░░░░░░  18%  2.1MB/s  ETA 4:21               │
├────────────────────────────────────────────────────────────────────────────────────────────────┤
│ ● engine ok · rclone 1.75.1              5 items · 1 selected · 8.4 MB · 120 GB free of 931 GB │
└────────────────────────────────────────────────────────────────────────────────────────────────┘
```

**Drag-and-drop**

| Gesture | Result |
| :--- | :--- |
| OS file → empty pane area | Upload to the current pane path (border glows; ghost row in Jobs) |
| **OS file → a folder row** | Upload **into that folder** (row highlights on hover — like dropping into a folder in a native explorer) |
| **Local** pane row → OS | Copy the file out to the OS location (all that are selected) |
| Pane row → a folder row (same or other pane) | **Copy into that folder** (server-side within a remote; streamed across remotes) |
| Pane A → Pane B (empty area) | **Copy** to the other pane's path |
| Multi-select + drag | Batch copy (onto a folder or pane) |
| Folders → between two pins of the side bar | Pinned there, nothing is copied; see [20-explorer-design.md](20-explorer-design.md) |

**Every drag is a copy in the Airclone layout.** (The layouts built on `ui/layout_kit/` also move: see
`dropMoves` in [drag.dart](../../app/lib/src/ui/layout_kit/drag.dart), and
[same_disk.dart](../../app/lib/src/state/same_disk.dart) for two local places on one disk.) The drag session declares `DropOperation.copy` and nothing in the drop path
reads a modifier key: there is no Shift-to-move and no Alt/right-drag menu, so a dropped row can
never be the one that removed the original. Move is a named verb instead — "Move to the other side" on
the pane command bar, cut-then-paste, or "Copy / Move / Sync…" for the full options dialog. Drops are
**target-aware**: hovering a folder row drops *into* that folder, hovering empty pane space drops at
the pane path. Every drag produces a real `_async` job in the Job panel — never a silent operation —
and within a single remote uses **server-side** copy so no bytes round-trip through your machine.

Dragging *out* to the OS is narrower than it looks and the table row above is literal: a drag carries
real files only when the source row is on a **local** remote (then all that are selected, from every
folder) — a cloud row is not downloaded by dragging it to the desktop; only its name goes along as text.
[drag_out.dart](../../app/lib/src/ui/drag_out.dart) says how each system wants several files.

**Nothing here overwrites silently.** Every drop, paste and "Copy/Move to…" goes through the one
conflict-aware routine (`transferNamesIntoFolder` in
[paste_action.dart](../../app/lib/src/ui/paste_action.dart)): it reads the destination's names
first, and when any collide it asks Skip / Replace / Keep both before dispatching. "Keep both"
renames the way a desktop file manager does (`report.pdf` → `report (2).pdf`). Two properties are
load-bearing and must survive any refactor: a re-entrancy latch, so a double drop cannot stack two
dialogs or dispatch the same move twice; and a **fail-closed** probe — a destination that cannot be
listed copies *nothing* and says so, because an unreadable folder used to read as "no collisions"
and dispatch a plain overwrite.

**Sync dialog** (from "Copy / Move / Sync…" on the pane command bar or a row's context menu). The
sketch below is the *intended* shape and is ahead of the code: the shipped
[`transfer_options_dialog.dart`](../../app/lib/src/ui/transfer_options_dialog.dart) has three tabs —
**Settings** (Mode, Options, Compare by, Performance, plus the two-way-only conflict rows), **Filters**,
**rclone cmd** (the exact command the run will produce) — and a Cancel / Dry run / Run footer. There is no job-name field, no
second destination, and no "Save as Job" here; saved transfers are named and stored from the Tasks
panel instead. Treat the wireframe as direction, not as the current UI:

```
┌──────────────────────── New Sync Job ─────────────────────────┐
│  Job name:  [ Nightly-Photos-Backup___________ ]              │
├───────────────────────────────────────────────────────────────┤
│  SOURCE                          DESTINATION      [+ Add dest] │
│  [Local C: ▾] /Users/me/Photos   [onedrive ▾] /Photos         │
│  DIRECTION                                                    │
│   ( ) Mirror →   make dest match source  ⚠ deletes extras    │
│   (•) Backup new only   copy new/changed, never delete        │
│   ( ) Two-way ⇄   sync both directions (needs pairing)        │
├───────────────────────────────────────────────────────────────┤
│  ▸ Filters         Media · Docs · Code   max 0 · age any      │
│  ▸ Advanced tuning  4 transfers · 8 checkers · 3 retries      │
│  ▸ Bandwidth        unlimited                                 │
├───────────────────────────────────────────────────────────────┤
│  [ 🔍 Dry-run preview ]            [ Save as Job ]  [ Run ▶ ]  │
└───────────────────────────────────────────────────────────────┘
```

Direction is plain-language: **Mirror →** (destructive, labeled), **Backup new only**, **Two-way ⇄**
(first run shows a one-time "Initialize pairing" + conflict-strategy dropdown). Destructive mirrors
require an explicit confirm, which also offers "Dry run first".

**What "dry run" actually does depends on which flow you are in, and only one of them answers the
question a Sync raises.** A plain dry run dispatches the *real* job with `DryRun` set, so it lands in
the Transfers dock as a row reading "Done" and a byte count — the number that matters, how many
files would be **deleted** at the destination, appears nowhere. The marked-source flow below
instead computes the answer up front with `operations/check` and shows it as counts with expandable
file lists — **deletions first**, then overwrites, then copies, plus "already identical" and
"couldn't be compared" — before anything runs
([sync_preview.dart](../../app/lib/src/state/sync_preview.dart),
[sync_preview_dialog.dart](../../app/lib/src/ui/sync_preview_dialog.dart)). Going ahead from that
preview runs the real thing — the preview *was* the dry run. The pane-to-pane Sync verb has not been
moved onto it yet. Separately, **Compare with the other side** is its own tool over the same RC method
([folder_tools.dart](../../app/lib/src/ui/folder_tools.dart)); it reports differences and transfers
nothing.

**Mark-then-sync ("Set as sync source" → "Sync … to here").** A sync's two endpoints no longer have
to be on screen together: right-click a folder to mark it, navigate anywhere — another folder,
another remote — and the destination's context menu offers to sync the marked folder into it, named
so the row itself says what is about to overwrite this folder. Folders only.
The gesture's hazard is the gap between its halves, so it preflights before offering any options:
an **overlapping** source/destination pair is refused outright (either direction, compared
case-insensitively), and an **unreadable or empty source** is refused too — a one-way sync from an
empty folder deletes everything at the destination, and "0 files" is indistinguishable from
"everything here is surplus" once rclone is running.
[sync_source.dart](../../app/lib/src/state/sync_source.dart) ·
[sync_here_action.dart](../../app/lib/src/ui/sync_here_action.dart).

**Saved tasks** (the Tasks dialog, top bar) lists saved transfers as rows: name,
source→dest, the schedule in prose, last/next run, and run/pause/edit. **There is no cron.** A
schedule is one of three kinds — **Interval**, **Daily**, **Weekly** (`ScheduleKind` in
[task_schedule.dart](../../app/lib/src/state/task_schedule.dart)) — and the editor is a picker over
exactly those, with minutes for an interval and a time-of-day (plus weekdays) for the other two.
Nothing watches a folder: there is no filesystem-change trigger. When a task actually runs, what
catches up a missed slot and what can run it with the app closed are owned by
[feat-scheduling.md](../features/feat-scheduling.md).

**Mount Manager** (a *secondary convenience*, not the primary file-work surface) lists active mounts
(source, mount point, status) with a mount dialog whose options come from the shared
`MountOptionsEditor` — the same widget Settings uses to edit the persisted defaults, so the two can
never drift. Its fields are cache mode, cache size, keep-cached-for, directory cache, read chunk,
chunk-grows-to, attribute cache, fast change detection and (Windows only) mount-as-a-network-drive.
The defaults and the reasoning behind each are owned by
[14-performance-standards.md §6](14-performance-standards.md) and
[`mount_options.dart`](../../app/lib/src/rclone/models/mount_options.dart); do not repeat a value
here. A mount point can also be **pinned per fs**: rclone's `*` picks the next free letter, which is right
for a one-off and wrong for a drive you have shortcuts and muscle memory pointed at, so ticking the
box records the letter the mount actually got and re-uses it next time
([mount_letters.dart](../../app/lib/src/state/mount_letters.dart)). The dialog also carries a
**FUSE driver guard** that detects WinFsp/macFUSE/FUSE3 and offers one-click install instead of a
cryptic error. Mount exists so a remote is reachable *inside other
apps*; for uploading and moving files, the in-app explorer is faster (it avoids the VFS cache), and
the UI gently nudges users there for heavy file work.

**Onboarding is one card, not a wizard.** Once the remotes list has *loaded* and is empty — never
while it is still loading, or the card flashes over a list that is about to arrive — the pane shows a
single centred **"Connect your first remote"** panel: an icon, a line naming what a remote is, and an
**"Add a remote"** button straight into the add-remote dialog. There is no Welcome step, no "You're
set" step, no seeded dual pane and no coach-mark. As soon as one remote exists that card is replaced
by the pane's `HomeView` quick-access screen. Both states are pinned by
[onboarding_test.dart](../../app/test/onboarding_test.dart); `_empty` in
[browser_pane.dart](../../app/lib/src/ui/browser_pane.dart) is the branch.

---

## 🧩 Layouts and what each one registers

Every `AppLayout` has one `LayoutSpec` in
[layout_spec.dart](../../app/lib/src/ui/layouts/layout_spec.dart), written beside its shell (`explorer_spec.dart`,
`mac_spec.dart`, `linux_spec.dart`): its shell, the device forms that shell
has, whether it uses window tabs, its key table, its parts (path bar, preview pane, column view ...), its
rows in Settings, its theme and title bar. **Ask the spec, never "is this Explorer?"**; a command finds it
as `CommandScope.spec`.

- A form the shell does not have shows the Airclone layout, with Airclone's keys and tabs.
- [`arrangeWindow`](../../app/lib/src/ui/layouts/layout_session.dart) switches layouts just after the frame,
  and arranges the first one before the first frame is drawn.
  Between two layouts with window tabs, the tabs are not touched. Until it has run, `arrangedLayoutProvider`
  still names the layout before.
- **Window tabs and "Continue where I left off".** A layout with `windowTabs` (Explorer, macOS, Linux) starts
  `TabKeeper` when it enters ([layout_session.dart](../../app/lib/src/ui/layouts/layout_session.dart),
  [restore_tabs.dart](../../app/lib/src/state/restore_tabs.dart)). The setting is `restoreTabsProvider`
  (`restore_tabs`), named "Continue where I left off" (formerly "Restore tabs when Airclone starts"): on by
  default for phones and tablets, off on a desktop, and its switch is in Windows Style's Settings → Appearance.
  It restores the places and split sides from `window_tabs_v1` at once, a cloud as an unnamed "Cloud folder"
  until the engine and remotes are ready (on a Mac that needs it, all of it waits for the folder grants), and only
  then writes them back; switched off, it keeps no list. The Airclone layout starts on Home. A preview
  look and temporary Quick Connect remotes are not written.
- Keys: one table per layout, by command id, beside its shell (`mac_keys.dart` ...). Airclone's, and what
  others share, are in [layout_keys.dart](../../app/lib/src/ui/commands/layout_keys.dart). Menus, tooltips, F1 and the keyboard read the same table. `primary: true` is Command on Apple
  keyboards and Ctrl elsewhere.
- `AppLayout.mac` is left out of a build with `AIRCLONE_IOS_STORE` (`kMacLayoutInBuild`). The Mac App Store app
  (`AIRCLONE_MAS`) and the Web UI inside it (`AIRCLONE_MAS_WEB`) have it since 1.2.1, called "macOS Style" and
  never compared with a program of Apple (`kInMacAppStore`). **The way back**: `kMacStyleInMacAppStore = false` in
  [build_flavor.dart](../../app/lib/src/state/build_flavor.dart), then the guide pages and the review notes.
  [release_lanes_test.dart](../../app/test/release_lanes_test.dart) checks the flags of every lane, also `AIRCLONE_PLAY`.
- In the Mac App Store app the empty room on top of the side bar of `mac` has the icon and the name of Airclone
  (`MacSidebarBrand`). The icon is drawn ([app_icon.dart](../../app/lib/src/ui/icons/app_icon.dart)), so other builds
  carry no picture for it.
- Where folders have to be added first (the sandbox of the Mac App Store), `foldersNeedGrantProvider` is true: the
  side bar, the start page and Browse of `mac` and `Copy to…` have "Add a folder…" (in the side bar always in the group
  of the pins, wherever the user moved that, and a folder dropped on it is pinned), and Go to Folder says why a path
  does not open. There an empty listing is checked before it is believed
  ([closed_folder.dart](../../app/lib/src/state/closed_folder.dart)).
- `explorer`, `mac` and `linux` have a form for every device and every size of window, and are `confirmed` on all of
  them since 2026-12-23. To take one back on one kind of device, set that line of `AppLayout.status` to `experimental`:
  it is then offered there only with **Show experimental layouts**, which Settings shows while there is such a layout.
  Without Windows Style on a device nobody is asked there and the Airclone design is the default again.
- What is in the side bar and in which order is shared by all layouts: "Side Bar: Pins and Order" in
  [20-explorer-design.md](20-explorer-design.md).
- In `mac`, the side bar starts with `From Finder` (where the platform has it; absent in the Mac App Store build) and `Locations` closed, while Favorites and Cloud stay open; the first fold is kept in `mac_folded_sections` ([mac_sidebar_sections.dart](../../app/lib/src/ui/mac/mac_sidebar_sections.dart)), and the compact Browse page (phone form) shows every group open.
- In `mac` the side bar stands beside the files from 960 px and is a drawer below
  ([mac_drawer.dart](../../app/lib/src/ui/mac/mac_drawer.dart)), through the same `sidePanesProvider` as
  Explorer's. What leaves a narrow toolbar is on top of its (...) menu, the list of transfers included.
- Lists, columns and Quick Look have one order, [`fileOrder`](../../app/lib/src/state/file_order.dart).
  `SortKey.type` is only for a layout with `sortsByType`; going to another one falls back to the name.
- `test/mac_whole_test.dart` runs every row of every menu and every key in every view;
  `test/mac_pictures_test.dart` draws the window at three widths into `build/explorer_shots/`.

## 🪟 The Explorer layout (Windows Style)

A second arrangement over the same state, and what a new user gets. `HomeScreen` picks the shell from `chosenLayoutProvider`
([app_layout.dart](../../app/lib/src/state/app_layout.dart)). It has no minimum window: the phone shell
and its 700 px rule belong to the Airclone layout.

It takes one of four **forms** from the device, the window and the input
([explorer_form.dart](../../app/lib/src/ui/explorer/explorer_form.dart), pure and tested):

| Form | When | Shell |
|---|---|---|
| wide | a mouse, 960 px and wider | `ExplorerWideShell`, drawn below |
| medium | a mouse from 600 px; tablets by finger | `ExplorerMediumShell`: navigation over the files and docked from 960, details beside them |
| compact | narrower than 600 px; every phone | `ExplorerCompactShell` |
| tv | televisions | `ExplorerTvShell`: the shared form `KitTvShell` (`ui/layout_kit/kit_tv_*.dart`) in the look of `ExplorerTvStyle`. macOS Style shows the same form with `MacTvStyle` |

```
tab strip                                   ExplorerTabStrip        windowTabsProvider
back forward up refresh | address | search  ExplorerNavRow          the active pane
New | clipboard | Sort View | Transfer ...  ExplorerCommandBar      ui/commands/
navigation | start page, files, console,    ExplorerNavPane, ExplorerThisPc,
pane       | one pane or two with captions  ExplorerFileArea, ConsolePane    | InspectorPanel
           | JobsDock, opened from the bar
counts, transfers, bandwidth, engine        ExplorerStatusBar
```

- [`ExplorerShell`](../../app/lib/src/ui/explorer/explorer_shell.dart) picks the form and holds what all
  forms share: keys, the system's Back (`KitBack`), and the one `ExplorerContent`, whose global key
  keeps the file area alive when the form changes. A form only places that content. Its keys come from the command list (`runCommandKey`), **not** from the shortcuts in
  `HomeScreen`, which belong to the classic shell: Backspace is Back here and Up there.
- A region never compares the window's width or holds a row height: it reads `ExplorerFormScope` and
  `ExplorerSizing`. Commands show and hide side panes through
  [`sidePanesProvider`](../../app/lib/src/ui/commands/side_panes.dart), which knows whether a pane docks
  or floats now. `explorer_sizes*_test.dart` walk every size, theme and text size.
- **On Windows the row of tabs is the title bar.** `ExplorerTitleBar` holds `titleBarProvider` while it is
  on screen, and [`title_bar.cpp`](../../app/windows/runner/title_bar.cpp) takes the caption away for that
  long; every form or layout without the row has the ordinary one, and so does a runner that does not
  answer. [`WindowButtons`](../../app/lib/src/ui/window_buttons.dart) is above the Navigator, so a dialog
  never covers it, and gives everything below the height of the bar as `MediaQuery` padding: **a dialog or
  page that fills the window has to respect that padding.** Windows answers for the pointer over the maximize
  button (Snap Layouts) and over the empty part, in rectangles sent after each frame.
  While a page covers the tabs, the whole bar beside the buttons moves the window.
- [`ExplorerSession`](../../app/lib/src/ui/explorer/explorer_session.dart) is the switch between the two.
  Window tabs are on exactly while this layout is shown, so `windowTabsProvider.enabled` is how a shared
  command knows to use this layout's views, orders and history (`goTo`, `goHome`, `upOrHome`).
- **What the device is called is decided in one place**, [`state/device_words.dart`](../../app/lib/src/state/device_words.dart):
  `DeviceForm.thisOne` ("this PC", "this iPad") and `thisOneTitle`, for every layout. It is shown and never
  stored: saved tabs, pins and views keep `On My Device` for the folder that an iPhone shows as "On My iPhone"
  (`storedFolderName`). `readAddress` takes the name of every device for the start page (`namesStartPage`).
  macOS Style keeps "Computer" on a computer, Linux Style has "All locations". Tests run as `windows`
  (`test/flutter_test_config.dart`); set `debugDeviceSystem` for another one.
- **The navigation pane** ([explorer_nav_pane.dart](../../app/lib/src/ui/explorer/explorer_nav_pane.dart),
  [explorer_nav_pane_tree.dart](../../app/lib/src/ui/explorer/explorer_nav_pane_tree.dart)) starts with
  `From Explorer`/`From Finder`/`From the file manager` and `This PC` (the device's own name) closed, and
  Quick access and Cloud open (`ExplorerNavTree.openAtFirst`). Every group, disk, cloud and folder opened or
  closed is kept in `sideTreeMemoryProvider` (`side_tree_v1`) and put back at the next start; rows remembered
  open are listed one at a time in the background with a 20 s timeout, and a cloud that cannot be reached folds
  quietly. **Show the open folder in the side bar** (`LayoutOptions.showOpenFolder`, Settings → Appearance)
  follows the active pane's folder down the tree without remembering the rows it unfolds (`unfoldQuietly`,
  `cloudFoldersOpenForNowProvider`); closing a row by hand stops the following for that folder until the pane
  moves. **Show “…” in the side bar** (`LayoutOptions.explorerPlaces`) hides the file manager group. The old
  `explorerPlacesFolded` layout option is gone.
- **The details pane stands beside the files** wherever the window has the room (600 px in Windows Style, 700 px for
  fingers in macOS Style). Over them it hid the files at the edge. Where it has to float it covers the whole
  width or dims the files, and a press beside it closes it.
- An action goes into [`ui/commands/`](../../app/lib/src/ui/commands/) and a menu, never into a region.
  [explorer_shell_test.dart](../../app/test/explorer_shell_test.dart) walks every surface of the classic
  shell and fails when one has no place here.
- **What another layout can use is in [`ui/layout_kit/`](../../app/lib/src/ui/layout_kit/)**: menus, places and drops on
  them, the order of the side bar and pinning by dropping, addresses, item geometry, the selection box, drags, the rename field, transfers, facts and the "could not
  open this folder" card. The kit imports no layout (`layout_kit_test.dart` checks it): colors, icons and words like the name of the start page are
  passed in, as `explorer_menu.dart` does. `ExplorerFileArea` is not shared; it is one class in six files.
- **The name of a remote is never cut**, in any layout: "Names of remotes" in [DESIGN.md](../../DESIGN.md).

---

## 🐧 The Linux Style layout

[`ui/linux/`](../../app/lib/src/ui/linux/), one region per file, put together in `linux_shell.dart`. Which form a window
gets says `linux_fit.dart`: up to 682 wide, and always on a phone, it is `linux_narrow_shell.dart` (path on top, a strip
at the bottom, the side bar over the files, sheets for a finger). A tablet has the wide form with larger parts. A television has `KitTvShell`, as the other two. Every color and size is in `linux_style.dart`.

- **Who takes a key**: the files first (`linux_file_area_keys.dart`: arrows, Ctrl+Space, the menu key), then the window
  (`linux_shell.dart`): commands by `linux_keys.dart`, and last a letter, which begins a search. After every way to another
  folder or tab the keyboard is on the files.
- **A search is remembered once, by tab**, in the file area: what was selected and the scroll position before it. The first
  result is selected by itself; when the search ends that one is let go of, and one the user picked stays selected.
- **The selection is the pane's**, never a copy in the view. A row (`LinuxRow`) knows the folder it was listed in, and
  delete, rename, drag and Properties use that one: in results and open folders it is not the open folder.
- **The side bar has no headings**, so a group (bookmarks, remotes, disks) is moved by the menu of one of its places. A line is
  on both sides of the bookmarks only, and takes folders for them.
- **Transfers** (`linux_jobs_row.dart`) is always in sight: at the bottom of the side bar, or in the header or the strip while
  that is hidden. The list hangs from it and opens by itself without the keyboard; a narrow window has the shared strip.
- **A press is about what is drawn**: between a change of the pane and the next picture the file area takes presses and
  arrow keys for itself (`_seen` in `linux_file_area.dart`), and after F2 every key until the name box is there.
- **Fingers** (`linux_touch.dart`): a tap opens, holding or "Select items" in a menu begins a selection, and then taps add.
  What a finger is about is taken when it comes down. Nothing is selected by itself: not the next file, not a first result.
  [linux_touch_walk_test.dart](../../app/test/linux_touch_walk_test.dart) uses it at random on a slow and changing remote.
- [linux_whole_test.dart](../../app/test/linux_whole_test.dart) uses it from one part to the next;
  [linux_every_row_test.dart](../../app/test/linux_every_row_test.dart) presses every row of every menu;
  `flutter test --dart-define=shots=true test/linux_pictures_test.dart` writes pictures to `build/explorer_shots/`.

---

## 🎨 "Choose how Airclone looks"

One page with one choice, a **look**: a layout and a skin together. [`look_intro.dart`](../../app/lib/src/ui/look_intro.dart), with its cards in
[`look_intro_choice.dart`](../../app/lib/src/ui/look_intro_choice.dart) and drawn previews in
[`look_intro_preview.dart`](../../app/lib/src/ui/look_intro_preview.dart). `LookIntroGate` wraps the home screen in
`app.dart` and shows it once; Settings → Appearance → **Choose with pictures…** opens the same page.

- **One table**, `kLookRows` ([`look_intro.dart`](../../app/lib/src/state/look_intro.dart)): Windows, macOS, Linux, Airclone,
  always in that order, here and in Settings → Appearance → Layout. A row has its layout, skin, names, sentence, drawing, the
  systems it is suggested on, and its `LookNews`. Each style is a layout of its own in its own skin. Light and dark are not
  part of a look. In a build without macOS Style (`AppLayout.isInBuild`) its row is never offered.
- **The Airclone design is retired** (`LookRow.isRetired`, 2026-12-22), and Windows Style is the default (`defaultLook()`)
  wherever the Explorer layout is confirmed, which is everywhere. `offeredLooksProvider` has the old one only for whoever
  wears it, and a new user who closes the page gets the suggested look (`newUserLookProvider`) rather than a design that is
  not on offer. Its code stays: it is what people have who never chose a layout, and what `resolveLayout()` falls back to.
- **A look is offered where its layout is confirmed**, else only with experimental layouts shown, and then it is never the
  suggestion. When one becomes confirmed where people have already answered, add a `LookNews` with the next revision for
  those devices, or they never hear of it.
- **Nobody is asked before the look meant for their device is confirmed there** (`lookIsReady()`): that is Windows Style
  on every system. The question comes once, and agreeing with what stands in would be stored as their own choice. Opened from Settings the page works as ever, selects Airclone without calling it the suggestion,
  and does not count as having been asked.
- **What is selected**: the look someone picked before (`pickedLook()`: a stored layout, or the stored skin alone, as version
  1.1.0 left it, which means the row with that skin), else Windows Style, on every system (`suggestLook()`; owner's decision,
  2026-12-22). Somebody with the macOS colors in a build without that style gets the suggestion.
- **A foldable is asked once.** The choice made folded holds open too, and the other way round, until there is another one for
  that side (`savedLayoutFor()`).
- **Existing users never lose their look.** `startLookIntro()` decides new or existing in `main()`, before anything is stored:
  existing if there is any preference or a remote in rclone's config, and whenever in doubt. Someone who has
  chosen a layout, skin or theme is never new. When the selected look is not theirs there is "Keep what I have now". A
  combination that is no row, such as the Airclone layout with the Windows skin, stays in use and has an entry of its own in
  Settings (`lookName()`). Only what differs is written, and only by the button "Use this look". A stored layout that is not in
  use (hidden, or of a newer version) stays when the look being worn is confirmed, and is replaced by any other, or it would
  come back by itself later. Preferences that cannot be read mean nobody is asked.
- **Trying a look on stores nothing.** `lookPreviewProvider` goes before the stored look in `HomeScreen` and `app.dart`.
  Window tabs merge the tabs of both panes, so `LookPreview` keeps each pane's list and puts it back afterwards. Meanwhile
  `TabKeeper` neither writes the open tabs down nor opens those of last time. The page itself does not move when another look
  is tried: on a television it takes its letters from `TvOwnText`, not from the layout behind it.
- **It waits its turn**: for the window of a tray start, and for any dialog that is open. It does not wait for the engine; the
  password card and the download card are behind it, and it keeps the focus until it is closed. The offer to restore a backup
  waits for the page (`LookIntro.done`).

---

## 📱 Mobile — Touch-First Browser + System Storage

Touch-first, single-pane **by default** — and no FUSE mount. The shell is chosen by **width**, not by
platform: `< 700px` (or a television) gets `MobileHomeScreen`, so an Android tablet in landscape runs
the desktop shell — see [06-design-system.md](06-design-system.md) for the one real breakpoint.

**`Split` shows the second pane, on a phone too.** The sign is in the header of a folder, and with its word above the list of
locations. It is the split the desktop shell has: `singlePaneProvider` decides, the same button, the same x on each side, and
the same rule for the room (`sidesFit`). In the `⋯` actions sheet Adaptive / Side by side / Stacked can overrule how the
sides stand. Each pane keeps its own slim header so both stay independently navigable. System-back walks the active pane up
and then closes a side that shows the list of locations, before it leaves the app.
`paneSplitOrientationProvider` in [pane_layout.dart](../../app/lib/src/state/pane_layout.dart) ·
[mobile_home.dart](../../app/lib/src/ui/mobile_home.dart) (`_MobileBrowser`) ·
[pane_sides.dart](../../app/lib/src/ui/shell/pane_sides.dart). The design for every style and size is in
[20-explorer-design.md](20-explorer-design.md), "Two Sides".

The intended headline feature is **system integration**: remotes appearing in the phone's own Files
app via an Android `DocumentsProvider` / iOS File Provider, toggled per remote. **Neither bridge is
built** — there is no `DocumentsProvider` in `app/android/` and no File Provider target in
`app/ios/`, so the "Show in Files" toggle and its secondary line ("Available in Files app" / "Not
shown in system files") are design, not shipped UI.
[02-product-context.md](02-product-context.md) owns that status; the left half of the wireframe below
is a sketch of the intended shell, and shows the toggle — and the remote cards that carry it — for
that reason.

**Bottom nav — three destinations:** **Files** · **Transfers** · **Settings**. There is **no Remotes
tab**: the locations list *is* the Files tab's opening screen (`_MobileLocations`), and the tab swaps
to the browser once a location is open or a split is up. A television replaces this bar with
`TvNavRail` (below).

**The `+` FAB is not context-aware across tabs.** It renders only on the Files tab, only once a real
folder is open in the pane it would target (never over a console tab, and in single-pane always pane
0 — `activePane` can linger at 1 after "Open on the other side" and the FAB must not aim at a hidden
pane). It opens the **create sheet**: New folder · Upload from URL · Paste here
([mobile_action_sheets.dart](../../app/lib/src/ui/mobile_action_sheets.dart),
`showMobileCreateSheet`).

**The locations list** is headed with the name of the device (`thisOneTitle`: *This phone*, *This iPhone*;
auto-detected drives), *Locations* (the folders the user added and pinned) and *Cloud* (the rclone remotes, with
a `+` for add / encrypt / import). A row is a compact tile —
icon, name, the remote type as a subtitle, and a `⋮` opening the remote sheet — not a card with a
connection dot and a storage bar.

**Touch browser:** full-width 56px rows, horizontally-scrolling breadcrumb, long-press multi-select →
contextual action bar (Copy, Move, Download, Share link, Delete), on-demand **materialization**
(open → download-then-open with progress; "still uploading" state surfaced after edits).

```
   Files — locations (sketch)  Files — browser
┌─────────────────────────┐  ┌─────────────────────────┐
│  Airclone          ⚙    │  │ ‹  gdrive › Work › Q1   │
│  Your remotes           │  │ ⌂  Work  Q1            🔎│
├─────────────────────────┤  ├─────────────────────────┤
│ ┌─────────────────────┐ │  │ 📁 designs/         2d › │
│ │ ▣  Google Drive   ● │ │  │ 📁 contracts/       1w › │
│ │ ▓▓▓▓▓▓░░░  64% used │ │  │ 📄 plan.pdf  2.1MB  3h ⋯ │
│ │ ☁ Available in Files │ │  │ 📄 budget.xlsx 140KB 1d ⋯│
│ │ Show in Files  [ ●○]│ │  │ 🖼 hero.png  8.4MB  2h ⋯ │
│ └─────────────────────┘ │  │                         │
│ ┌─────────────────────┐ │  │  (long-press to select) │
│ │ ▣  S3 backups     ● │ │  │                         │
│ │ Not shown in files  │ │  │                     (+) │
│ │ Show in Files  [○ ○]│ │  ├─────────────────────────┤
│ └─────────────────────┘ │  │    📁      ⇅      ⚙     │
│                         │  │ Files Transfers Settings│
└─────────────────────────┘  └─────────────────────────┘
```

**Background work is not framed in the Transfers tab.** That tab is a plain **Transfers / Recent**
segmented switch over the same bodies the desktop dock uses — there is **no "Background sync" card**,
so nothing there tells the user what a scheduled run will and will not do; the opt-in lives in
Settings → **Automation** instead. Active transfers do mirror to a system notification: on Android a
`dataSync` foreground service holds one while anything is queued or running, so the OS does not
freeze the app — and the rclone child process with it — when the user switches away
([android_transfer_service.dart](../../app/lib/src/state/android_transfer_service.dart)). Running
with the app *closed* is a WorkManager poll on Android and a Task Scheduler entry on Windows; **iOS
has neither**, and there is no `BGTaskScheduler` anywhere in the project.
[feat-scheduling.md](../features/feat-scheduling.md) owns all of it.

---

## 📺 Television — the mobile shell, wrapped

Android TV and Google TV run the **same APK and the same `MobileHomeScreen`**, wrapped in `TvShell`.
It is a wrapper rather than a third layout on purpose: a television is a phone-shaped, single-pane
browser operated with a five-key remote, so what changes is *input*, not structure. Everything TV-
specific lives in one file, [`ui/tv.dart`](../../app/lib/src/ui/tv.dart), so the affordances can be
audited against Google's TV requirements in one read rather than chased through `if (tv)` branches.

**INVARIANT — every TV branch gates on `androidIsTelevision`, and nothing in `tv.dart` may run off a
television.** That flag is a plain `bool` resolved once by `initAndroidIsTelevision()` in `main()`
**before `runApp`** — the shell is chosen inside a synchronous `build()`, so it cannot be a future.
It is `false` on every other platform *and* until that call returns, so a channel failure degrades a
TV to the touch shell instead of handing a phone the TV one.
[`android_native.dart`](../../app/lib/src/state/android_native.dart) ·
[`home_screen.dart`](../../app/lib/src/ui/home_screen.dart) (`androidIsTelevision || width < 700`) ·
[`app.dart`](../../app/lib/src/ui/app.dart) (the `TvShell` wrap, width-independent).

**INVARIANT — Airclone draws the focus ring itself, once, from outside the widget tree.** With no
pointer the ring *is* the cursor. Material's default focus overlay is a ~10% wash designed for
someone whose finger is already on the control, and across a room it reads as nothing; worse, several
widgets this app is built from decline to draw one at all — `NavigationRail` ignores
`ThemeData.focusColor` outright, and file rows rendered nothing while focus was demonstrably
travelling through them (pressing centre after two arrow presses activated a different tab, while the
screenshots either side were byte-identical). Setting a theme colour and assuming it took looks
exactly like success, which is the trap. The **refuted alternative** was to chase it widget by
widget: that re-opens the question on every screen added afterwards. `TvFocusOverlay` instead tracks
`FocusManager` and paints one ring over whatever holds focus, re-measuring post-frame and on every
scroll notification, so a screen written later is covered without knowing it exists.

`TvShell` composes four things, and the placement of the wrap is itself the fix — it is installed
from `MaterialApp.builder`, **above the Navigator**, because a `showDialog` route is a sibling of the
home screen and not a descendant. Wrapping the home `Scaffold` gave dialogs none of this, and the
field report was exactly that: a passphrase could be typed but Unlock could never be reached.

| Part | What it does |
| :--- | :--- |
| `TvFocusTheme` | Raises `focusColor` to the app accent at 34% for the TV subtree only — read from `AircloneTheme`, not `colorScheme`, which handed the ring Material's default purple. |
| `TvFocusOverlay` | The ring, above. |
| `TvDpadEscape` | Rebinds bare ArrowUp/ArrowDown to `DirectionalFocusIntent(ignoreTextFields: false)`. Flutter binds those to a text-editing intent on Android, and `EditableText` enables it whenever the selection is valid — always — so the key is consumed to move the caret and never reaches traversal. Vertical only: LEFT/RIGHT stay with the caret so a typo is still fixable. |
| `TvFocusSeed` | Directional traversal needs an *origin*; with only a bare `FocusScopeNode` focused (what a freshly pushed route leaves) every arrow press is a no-op. This re-seeds whenever the primary focus is a scope, and settles by itself because a real widget is not a scope. |

Inside the shell, `MobileHomeScreen` swaps its bottom bar for `TvNavRail` and wraps itself in
`TvInitialFocus` — **a side rail, because a bottom bar is the wrong shape for a D-pad**: reaching a
bottom bar means pressing DOWN through every row of the file list first, where one LEFT press reaches
a side rail from anywhere. The rail is hand-built for the `NavigationRail` reason above.
`TvInitialFocus` is the home shell's counterpart to `TvFocusSeed` — it owns its own `FocusScopeNode`
rather than looking one up, because the ambient route scope can already report a focused child for
reasons that have nothing to do with the file list, which made the "is anything focused?" guard read
yes and the seed never run. The whole frame sits inside `tvOverscan` (48dp across, 27dp down —
Google's 5% guidance at 1080p), because a television crops the edge of the picture by an amount an app
cannot query; without it the wordmark and the settings button sat hard against the bezel.

---

## 🔗 Related

- [06-design-system.md](06-design-system.md) — the tokens, components and breakpoints every surface
  described here is built from; read it before touching UI.
- [20-explorer-design.md](20-explorer-design.md) — the explorer direction behind the dual pane: view
  modes, inspector, thumbnails, Quick Look, native feel.
- [03-user-journey.md](03-user-journey.md) — these shells walked per platform
  (Windows/macOS/Linux/Android/Android TV/iOS) with the feature matrix.
- [dev/android-tv.md](../../dev/android-tv.md) — how to actually drive a TV build with a D-pad, and
  what an Android TV image does not have.
- [07-state-context.md](07-state-context.md) — which Riverpod provider owns pane, tab, job and mount
  state behind these layouts.
- [08-core-architecture.md](08-core-architecture.md) — why in-app explorer actions bypass the VFS and
  mount is the secondary convenience.
- [../components/components-index.md](../components/components-index.md) — the reusable primitives
  (remote card, file row, transfer row) these layouts compose.
- [../features/features-index.md](../features/features-index.md) — the per-screen specs for the
  browser, sync, mount and preview surfaces named above.
- [00-system-index.md](00-system-index.md) — the master router.
