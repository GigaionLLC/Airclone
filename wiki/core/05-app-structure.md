---
type: "core"
name: "App Structure & Layouts"
status: "stable"
dependencies: ["06-design-system"]
description: "The application shell, navigation models, and screen layouts for desktop and mobile, with wireframes."
---

# 🏗️ App Structure & Layouts

Airclone is **one product in three styles and three input models**. The same domain models,
`RcloneClient`, and component primitives back all of them; only the shell and the navigation model
differ. The styles are Windows Style (`explorer`), macOS Style (`mac`) and Linux Style (`linux`);
each is a layout with its own shell, forms for every device, key table and menus. Mobile is **not** a
shrunken desktop — it is touch-first, single-pane by default, and its second pane is an opt-in the user
toggles rather than a standing commander; and a television is a form of the shared layout kit for a
five-key remote, not a fourth style.

**When to read this:** you are adding or moving a surface in the app shell — a toolbar verb, a
sidebar entry, a pane or tab, the job panel, a bottom-nav tab or the FAB — and need to know where it
belongs on desktop versus mobile versus a television, and which form factor the change must not
break.

---

## 🪟 The window: three styles over one model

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

**The three styles.** [`AppLayout`](../../app/lib/src/state/app_layout.dart) has `explorer`, `mac`
and `linux`; [`layout_spec.dart`](../../app/lib/src/ui/layouts/layout_spec.dart) maps each to a
`LayoutSpec` beside its shell (`explorer_spec.dart`, `mac_spec.dart`, `linux_spec.dart`). The spec
says its forms, key table, parts, Settings rows and theme. `HomeScreen` picks the shell from
`chosenLayoutProvider`; `arrangeWindow` ([layout_session.dart](../../app/lib/src/ui/layouts/layout_session.dart))
switches providers and views when the style changes.

- **Windows Style** (`ui/explorer/`): `ExplorerShell` picks `ExplorerWideShell`, `ExplorerMediumShell`,
  `ExplorerCompactShell` or `ExplorerTvShell` from the form in
  [explorer_form.dart](../../app/lib/src/ui/explorer/explorer_form.dart). Its top row has the window
  tabs, address row and command bar; the navigation pane, details/preview and status bar follow the
  active pane. `ExplorerSession` owns the layout's own switches and widths. See below for its details.
- **macOS Style** (`ui/mac/`): `MacShell` places the side bar, toolbar, path bar and columns; narrow and
  touch forms are `MacCompactShell` / `MacTouchShell`; TV is `KitTvShell` with `MacTvStyle`.
- **Linux Style** (`ui/linux/`): `LinuxShell` / `LinuxWideShell` / `LinuxNarrowShell`; its fit comes
  from [linux_fit.dart](../../app/lib/src/ui/linux/linux_fit.dart), and TV uses `KitTvShell` with
  `LinuxTvStyle`.
- **Shared across the styles:** panes and tabs are one `BrowserController` per side
  ([browser_controller.dart](../../app/lib/src/state/browser_controller.dart)); two sides stand in
  `KitSides` ([sides.dart](../../app/lib/src/ui/layout_kit/sides.dart)); commands and their menu
  rows come from [`ui/commands/`](../../app/lib/src/ui/commands/) and the shared menu/place/side-kit
  widgets in [`ui/layout_kit/`](../../app/lib/src/ui/layout_kit/). Quick Look, Preview, dialogs,
  transfers and the Settings body are shared too. Ask the `LayoutSpec`, never "is this Explorer?".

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

**Dragging moves or copies by the shared rule.** `dropMoves` in
[drag.dart](../../app/lib/src/ui/layout_kit/drag.dart) decides: within one remote that can move on its
side it moves; between two folders of this computer it moves when [same_disk.dart](../../app/lib/src/state/same_disk.dart)
says they are on one disk; everywhere else it copies. Hold `Ctrl` to force a copy or `Shift` to force a
move (`Option` / `Command` on a Mac, as the system does). Drops are **target-aware**: hovering a folder
row drops *into* that folder, hovering empty pane space drops at the pane path. Every drag produces a
real `_async` job in the transfers list — never a silent operation.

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

**Start pages.** With no folder open, each style shows its own start page: Windows Style's **This PC**
(or its compact phone page), macOS Style's start page, Linux Style's **All locations** page. They are
built from the shared places and cloud folders in [`ui/layout_kit/places.dart`](../../app/lib/src/ui/layout_kit/places.dart)
and the style's own files; `NewFolderNote`-style empty states are replaced by `Add a remote` entry
points on those pages. The shared behaviour is tested by `startup_browsing_test.dart` and each style's
own start-page tests.

---

## 🧩 Layouts and what each one registers

Every `AppLayout` has one `LayoutSpec` in
[layout_spec.dart](../../app/lib/src/ui/layouts/layout_spec.dart), written beside its shell (`explorer_spec.dart`,
`mac_spec.dart`, `linux_spec.dart`): its shell, the device forms that shell
has, whether it uses window tabs, its key table, its parts (path bar, preview pane, column view ...), its
rows in Settings, its theme and title bar. **Ask the spec, never "is this Explorer?"**; a command finds it
as `CommandScope.spec`.

- A form the shell does not have is arranged as Windows Style, its keys and tabs.
- [`arrangeWindow`](../../app/lib/src/ui/layouts/layout_session.dart) switches layouts just after the frame,
  and arranges the first one before the first frame is drawn.
  Between two layouts with window tabs, the tabs are not touched. Until it has run, `arrangedLayoutProvider`
  still names the layout before.
- **Window tabs and "Continue where I left off".** A layout with `windowTabs` (Explorer, macOS, Linux) starts
  `TabKeeper` when it enters ([layout_session.dart](../../app/lib/src/ui/layouts/layout_session.dart),
  [restore_tabs.dart](../../app/lib/src/state/restore_tabs.dart)); all three styles have window tabs. The setting is `restoreTabsProvider`
  (`restore_tabs`), named "Continue where I left off" (formerly "Restore tabs when Airclone starts"): on by
  default for phones and tablets, off on a desktop, and its switch is in Windows Style's Settings → Appearance.
  It restores the places and split sides from `window_tabs_v1` at once, a cloud as an unnamed "Cloud folder"
  until the engine and remotes are ready (on a Mac that needs it, all of it waits for the folder grants), and only
  then writes them back; switched off, it keeps no list. A preview
  look and temporary Quick Connect remotes are not written.
- Keys: one table per layout, by command id, beside its shell (`explorer_keys.dart`, `mac_keys.dart`, `linux_keys.dart`). What they share is in [layout_keys.dart](../../app/lib/src/ui/commands/layout_keys.dart). Menus, tooltips, F1 and the keyboard read the same table. `primary: true` is Command on Apple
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
  On a form where Windows Style is not confirmed nobody is asked there; Windows Style remains the default and fallback.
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

The default style, over the same state. `HomeScreen` picks the shell from `chosenLayoutProvider`
([app_layout.dart](../../app/lib/src/state/app_layout.dart)). It has no minimum window: below its
compact threshold it uses the phone form (`ExplorerCompactShell`).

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
  keeps the file area alive when the form changes. A form only places that content. Its keys come from the command list (`runCommandKey`): Backspace is Back here and Up there.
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
  [explorer_shell_test.dart](../../app/test/explorer_shell_test.dart) walks every surface of the
  Explorer shell and fails when one has no place here.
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

- **One table**, `kLookRows` ([`look_intro.dart`](../../app/lib/src/state/look_intro.dart)): Windows, macOS, Linux,
  always in that order, here and in Settings → Appearance → Layout. A row has its layout, skin, names, sentence, drawing, the
  systems it is suggested on, and its `LookNews`. Each style is a layout of its own in its own skin. Light and dark are not
  part of a look. In a build without macOS Style (`AppLayout.isInBuild`) its row is never offered.
- **Windows Style is the default and fallback** (`defaultLook()`), and the only style with `suggestedOn`
  (every system). The older Airclone look is gone: `AppLayout` has three values, its drawing and row
  are deleted, and `resolveLayout()` falls back to Windows Style for nothing saved, an unknown name,
  a form the layout does not support, or a style that is not shown.
- **The old-look question once (`lookIntroAsk`, `startLookIntro`)**: someone with a stored `airclone`
  layout, or nothing stored but not a new install, is asked once more with
  *The older Airclone look is gone.*; a new install gets the normal page without that sentence;
  anyone with `explorer`, `mac` or `linux` stored is never asked by itself. Closing the page counts as
  an answer. Revision 1 is the Windows Style row's `LookNews`; the old-look page uses revision 2.
- **Migration before the page** ([migrateOldLookPreferences](../../app/lib/src/state/app_layout.dart)):
  `layout_<form>=airclone` is rewritten to `explorer` (1.4.x understands it again), and the old
  `airclone_*` session keys are copied to `explorer_*` only where absent, leaving the old keys for a
  return to 1.4.x. A marker `look_intro_old_gone_<form>` keeps the question open until it is answered
  or closed. Headless, CLI and Web UI host starts return before this and neither rewrite nor use up the
  question.
- **What is selected**: the look someone picked before (`pickedLook()`: a stored layout, or the stored skin alone, as version
  1.1.0 left it, which means the row with that skin), else Windows Style, on every system (`suggestLook()`). Somebody with
  the macOS colors in a build without that style gets the suggestion. A foldable follows its partner form
  (`savedLayoutFor()`, and phone/tablet follow for the old-look marker).
- **A look is offered where its layout is confirmed**, else only with experimental layouts shown, and then it is never the
  suggestion. Nobody is asked before the look meant for their device is confirmed there (`lookIsReady()`).
- **Trying a look on stores nothing.** `lookPreviewProvider` goes before the stored look in `HomeScreen` and `app.dart`.
  Window tabs merge the tabs of both panes, so `LookPreview` keeps each pane's list and puts it back afterwards. Meanwhile
  `TabKeeper` neither writes the open tabs down nor opens those of last time. The page itself does not move when another look
  is tried: on a television it takes its letters from `TvOwnText`, not from the layout behind it.
- **It waits its turn**: for the window of a tray start, and for any dialog that is open. It does not wait for the engine; the
  password card and the download card are behind it, and it keeps the focus until it is closed. The offer to restore a backup
  waits for the page (`LookIntro.done`).

---

## 📱 Phone and tablet forms

Every style has touch-first forms for phones and tablets; they are not a second product. Each is
single-pane by default and opens the side bar or navigation pane as a page or a drawer, with the main
buttons in the bar at the bottom (Windows Style's `ExplorerCompactShell`, macOS Style's
`MacCompactShell` / `MacTouchShell`, Linux Style's `LinuxNarrowShell`). The shared rule for the
window's form is in each style's fit/spec: `ExplorerForm`, `MacFit`, `LinuxFit`.

**`Split` shows the second pane, on a phone too.** The sign is in the header of a folder, or in the
bottom bar. It is the split the desktop forms have: `singlePaneProvider` decides, the same button, the
same x on each side, and the same room rule (`sidesFit`). The stored orientation
(`paneSplitOrientationProvider`: `adaptive`, `sideBySide`, `stacked`, default `adaptive`) is honoured
by `KitSides` in all three styles, and offered from the shared command tables: the Split button on
hold or right-click, menus and sheets, the command palette and TV. System-back walks the active pane
up and then closes a side that shows the list of locations, before it leaves the app.
`paneSplitOrientationProvider` is in [pane_layout.dart](../../app/lib/src/state/pane_layout.dart);
the design for every style and size is in [20-explorer-design.md](20-explorer-design.md), "Two Sides".
Each touch form keeps its main buttons in a bar at the bottom and its own sheets for the phone's actions.

**System integration is still design, not shipped.** Remotes appearing in the phone's own Files app via
an Android `DocumentsProvider` / iOS File Provider, toggled per remote, is planned; there is no
`DocumentsProvider` in `app/android/` and no File Provider target in `app/ios/`.
[02-product-context.md](02-product-context.md) owns that status.

**Background work** is in the shared transfers surface: Android mirrors active transfers to a
`dataSync` foreground service ([android_transfer_service.dart](../../app/lib/src/state/android_transfer_service.dart));
running with the app closed is a WorkManager poll on Android and a Task Scheduler entry on Windows;
iOS has neither. [feat-scheduling.md](../features/feat-scheduling.md) owns it.

---

## 📺 Television forms

Every style has a television form built on the shared `KitTvShell` (`ui/layout_kit/kit_tv_*.dart`) with
its own look (`ExplorerTvStyle`, `MacTvStyle`, `LinuxTvStyle`). A television is not a separate shell:
the form gets large tiles and rows and a five-key remote through the shared kit. Everything specific to
the remote lives in the style's TV style files and the shared layout kit, with keys routed through the
same command tables as keyboard layouts. `tv.dart` carries the shared television helpers; see
[dev/android-tv.md](../../dev/android-tv.md) for driving a TV build.

**INVARIANT — every TV branch gates on `androidIsTelevision`, and nothing in `tv.dart` may run off a
television.** That flag is resolved once by `initAndroidIsTelevision()` in `main()` before `runApp`.
[`android_native.dart`](../../app/lib/src/state/android_native.dart).

**INVARIANT — Airclone draws the focus ring itself, once, from outside the widget tree.** With no
pointer the ring *is* the cursor. `TvFocusOverlay` tracks `FocusManager` and paints one ring over
whatever holds focus, re-measuring post-frame and on every scroll notification; `TvFocusSeed`,
`TvDpadEscape` and `TvFocusTheme` sit beside it in `ui/tv.dart` so a screen written later is covered
without knowing it exists.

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
