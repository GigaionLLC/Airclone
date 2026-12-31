---
type: "feature"
name: "File Browser (Rebuilt rclone Explorer)"
status: "stable"
platforms: ["desktop", "mobile"]
dependencies: ["08-core-architecture", "05-app-structure", "06-design-system"]
description: "Airclone's hero feature: a file explorer purpose-built for rclone — multi-remote, drag-and-drop, inline config, and a direct (non-VFS) transfer engine."
---

# 🗂️ File Browser — the Rebuilt rclone Explorer

This is **the hero feature** of Airclone. It is a file explorer rebuilt specifically for rclone: it
opens and configures **many remotes at once**, supports **full in-app drag-and-drop** (including
dropping files *onto a folder*), and moves data through a **direct, non-VFS transfer engine** that is
faster than operating on an OS mount. Everything else (mount, serve, scheduler) orbits this surface.

> The OS mount is a *secondary convenience* for using a remote inside other apps. For everyday
> browsing, uploading, and moving, the in-app explorer is the primary and more performant path — see
> [08-core-architecture.md §4](../core/08-core-architecture.md).

---

## 1. Why a rebuilt explorer (not just a mount)

Mounting a remote routes every read/write through rclone's **VFS cache** (write-back, chunking,
eviction) plus the kernel FUSE/SAF layer — which makes uploads and moves slow and occasionally
fragile. The in-app explorer instead drives the rclone **RC surface directly**, so it can:

- **Move/copy server-side** within a remote (`operations/movefile` / `operations/copyfile`) — bytes
  never leave the cloud; a "move" is near-instant.
- **Stream cross-remote** transfers (`sync/copy`) without staging through a local VFS cache.
- **Upload from a local path** straight into a target folder, with a real progress job.

Result: the same actions that feel sluggish on a mounted drive are fast in the explorer, and they
appear as first-class, cancellable jobs.

## 2. Multiple remotes, open at once

- **Sidebar** — every configured remote + local disks as peers (provider icon, connection dot,
  storage bar). Click to open (clicking the open one closes it); each tile's **⋯ menu** holds Test
  connection · Edit · Duplicate · Delete remote — see
  [Remote & Config Management §1](feat-config-management.md#1-where-these-actions-live). Mount and
  Serve are toolbar buttons, Advanced-gated, not tile actions; a sidebar tile is also a **drop
  target** (§4). In Windows Style the navigation pane starts with `From Explorer` and This PC closed
  and Quick access and Cloud open, remembers every opened or closed group, disk, cloud and folder
  (`side_tree_memory.dart`), and can follow the open folder with **Show the open folder in the side
  bar**; see [Side Bar: Pins and Order](../core/20-explorer-design.md).
- **Dual pane** (desktop) — two independent browsers side by side; target any remote in either. The
  classic "source on the left, destination on the right, action between them" model.
- **Tabs per pane** (desktop) — each pane holds multiple tabs, each pinned to a remote + path, so you
  can have Drive, S3, Dropbox, and a local folder all open simultaneously without extra windows.
- **Single pane** (mobile, and a desktop toggle) — one browser with fast remote-switching.

## 3. Add & configure remotes inline

Adding/editing a remote never leaves the explorer:

- **+ Add remote** → provider grid → a **dynamic form generated from `config/providers`** (field types
  mapped to widgets, `Examples`/`Exclusive` selects, conditional fields, Advanced expander,
  `IsPassword`/`Sensitive` redaction).
- **OAuth / interactive** backends run the `opt.nonInteractive` + `continue`/`state`/`result` state
  machine (system browser → loopback callback) without dropping to a terminal.
- **Edit** is atomic (`config/update`), not delete-and-recreate. Capability-gating from
  `operations/fsinfo` hides actions a backend can't do (public links, about, empty dirs).

See [Core Architecture §5](../core/08-core-architecture.md) for the form/secrets details.

Displayed names and paths use [displayName](../../app/lib/src/state/display_name.dart)
to mark invisible controls, including in confirmation text. Original names drive
search, sorting, clipboard paths, and engine calls. Regression checks cover
[the formatter](../../app/test/display_name_test.dart),
[rendered views](../../app/test/display_name_surfaces_test.dart) and
[the view sources](../../app/test/display_name_source_test.dart).

## 4. In-app drag-and-drop (target-aware)

Drag-and-drop works **inside the app**, not only via the OS mount — exactly like dragging files into a
folder in a native explorer:

| Gesture | Result |
| :--- | :--- |
| OS files → the pane body | Upload into the pane's current folder. One drop can carry paths from several source folders, so it is split into one checked transfer per source folder |
| Row/tile → a folder row or tile | **Copy into that folder** (it highlights on hover). In-app drags only: a folder row registers no OS-file format, so dropping a file from Explorer *onto a folder row* is not an upload into that folder |
| Row/tile → the other pane | **Copy** into that pane's folder |
| Row/tile → the middle of a sidebar row | **Copy into that place** |
| Row/tile → the OS (Explorer/Finder) | Copies the file out — but only from a **local** location, and only the first item of a multi-selection carries a real file URI |
| Multi-select + drag | Dragging a *selected* row carries the whole selection; dragging an unselected one carries just it |
| Folder → beside a pin, or on the heading of the pins | Pinned at that spot; nothing is copied. A folder of the OS becomes a location. Several keep their order, files are refused |
| Pin, cloud or heading of a group → another spot of the sidebar | Moves it there. It carries no files |

Rules: **every drop is a copy.** The drag advertises `DropOperation.copy` and nothing else, so there
is no drop-time Move or Sync — those are menu actions (cut/paste, "Move to…", or the marked source in
§5.2). Drops are **target-aware** (hovering a folder drops *into* it; empty space drops at the pane
path), a drop onto a name that already exists **stops and asks** (§5.1), and every drop becomes a
visible `_async` job — never a silent operation.

Dragging is **desktop-only**: on a touch-primary device both the draggable and the drop region opt
out entirely (they would swallow the long-press that opens the context menu), so the phone uses
long-press multi-select + the action sheet instead.

> **Corrected against the code (0.7.6 doc pass).** This table used to promise `Shift`+drag for Move,
> an `Alt`/right-drag menu offering Copy / Move / Sync at the target, and a drag-out to the OS from
> any row. None of it is implemented: [`native_drag.dart`](../../app/lib/src/ui/native_drag.dart)
> allows exactly one operation, reads no modifier keys, and attaches an OS file payload only for a
> local remote. Said out loud rather than quietly deleted, because the gap is the interesting part —
> those gestures are a fair backlog item, but a doc that lists them as shipped is how someone
> concludes the modifiers are broken and goes looking for the bug.

Implementation note (desktop/Flutter): the Rust-backed `super_drag_and_drop` plugin carries the
in-app [`PaneDragData`](../../app/lib/src/ui/pane_drag.dart) as `localData` and, for local files, a
the real files ([`drag_out.dart`](../../app/lib/src/ui/drag_out.dart)) — one gesture serving both an in-app drop and an OS drag-out. Plain text rides
along as the in-app marker, which is how a drop region tells our own drag from an OS one.

Rename and ordinary browser moves can enter [Undo history](../../docs/guide/browsing.md#undo-a-rename-or-move).
A move or rename that succeeded and replaced nothing is its own proof of arrival, so recording lists
nothing: one `stat` of what arrived. The checks are made when undoing. A folder is recorded by kind and
name only. A reverse move is a regular transfer with a final check at dispatch.

Folder sizes use a memory-only cache and one count queue. Manual counts use the
existing cancellable engine job. Desktop local counts read metadata in an isolate
with a one-second and 50,000-entry limit, and only publish the result after the
walk. The sort order takes a snapshot when requested, so cells can update without
moving the list.

## 5. The transfer engine (stat-then-dispatch)

While a Replace question is up, the app looks at [the existing destination](../../app/lib/src/state/replacement_check.dart):
a file, or a folder and what lies directly in it. It looks again at dispatch, and for staged extraction
before putting the files in place, and refuses only a change it saw. A look that takes more than 10 seconds
or fails holds nothing up. Times of a folder's files are left out where the storage says reading them is slow.

1. **Stat the source** (`operations/stat` / list metadata) to learn `IsDir`.
2. **Dispatch on that answer** (the source's shape, not the pair of ends):
   - A file → `operations/copyfile` / `operations/movefile`. Within one remote that is the
     **server-side** copy; across two remotes the same call streams.
   - A directory → `sync/copy` / `sync/move`. A `stat` that *failed* also takes this branch — the
     directory-safe fallback, because treating a folder as a file is the worse mistake.
   - A link on a disk that is **copied** by itself → what it leads to (asked with `listFs`), unless the
     destination is in there, under its own name or any other (`TransferService._leadsTo`). A **move** takes
     the link, so it never empties what is behind it; it fails across disks, and `_orLink` says why.
   - rclone 1.76.1 and later say of a link that there is nothing, so `movefile` refuses one and would silently
     replace one in the way. [`disk_links.dart`](../../app/lib/src/state/disk_links.dart) names the link as itself
     (`links=true`, `name.rclonelink`), allows only a rename (`MaxTransfer: 0`), and looks for a link at the
     target first. A browser may not set `links`, so there the move of a link is refused.
   - After a folder from a disk, `TransferService._linksIn` lists the links that rclone left out, which it
     only logs. They become `Job.notice` of a job that went well, shown in every transfers list.
   - **Stop while the end of a job is looked into** (`JobsController.onEnded`) only cuts that short. The job
     still ends with what is known, never with a bare "Done" when something was left behind.
   - OS → remote is the same call with a `local` fs on one side; a download is its mirror.
3. **Run async** with `_async:true` + a `_group`; a **single shared ~1 Hz poller** reads
   `core/stats {group}` + `job/status` and feeds per-file + aggregate progress/ETA into the Job panel.
4. **Cancel** via `job/stop` / `core/stats` group; **bandwidth** via a live `core/bwlimit` slider.

Destructive operations are gated — but not uniformly, and the difference is worth knowing before you
rely on it:

- **Overwrites** are caught by the collision preflight in §5.1 on the paths that route through
  `transferNamesIntoFolder`: paste, Copy/Move to…, Copy/Move to the other pane, Download, and a
  drag in from Explorer or Finder.
  **Two paths do NOT reach it**, and saying "every path" here was wrong: the advanced
  Copy/Move/Sync dialog run WITH a selection loops `transferAdvanced` per entry
  (`commands/file_actions.dart` `runAdvancedTransfer`), and Upload-from-URL writes straight to the
  destination name. The advanced dialog has its own confirmation, dry run and *keep replaced*
  option, so it is a deliberate path rather than a silent one — but it does not ask about a name
  collision, and a reader planning work off this page needs that stated rather than assumed.
- **A one-way Sync** started from the transfer options dialog confirms first (Cancel / *Dry run
  first* / Run) and carries a Sync-only **`--max-delete`** field — empty by default, which means no
  cap.
- **A change-set preview** — what would be deleted, overwritten and created, by name — exists in the
  marked-source flow (§5.2) and nowhere else yet. Everywhere else "Dry run" still dispatches the real
  job with `DryRun` set and leaves the answer in the Transfers dock. There is no color diff anywhere;
  [01-vision](../core/01-vision-north-star.md) states the destination, and this is how far the code
  has actually got.

### 5.1 Nothing lands on an existing name without asking

One routine owns every "put these named items into that folder" transfer:
[`transferNamesIntoFolder`](../../app/lib/src/ui/paste_action.dart). It exists because **rclone
overwrites by default** — a same-named file at the destination is replaced with no prompt, no warning
and no undo.

What it does, in order: ask the remote for the destination's names (one `operations/list` for each
user action, right before sending; the rows on screen only add to it), add the names that waiting and
running transfers are about to write there, compare them with the incoming names, and if anything
collides, ask — *"N of M already exist here"*, with the colliding names listed, and four answers:
**Cancel · Skip these · Replace · Keep both**. "Keep both" renames through `uniqueName`, which puts
the counter before the extension the way desktop file managers do (`report.pdf` → `report (2).pdf`;
before the whole of `.tar.gz`; a folder, a dotfile or an extension-less name gets it at the end) and counts up against names it has already
assigned in the same batch, so a plan never collides with itself. Names that differ only in case are
one name unless the remote says that it tells them apart. Files a browser uploads go through the same
question (`uploadNamesIntoFolder`). Nothing is moved onto itself, a copy beside the original keeps both
without asking, and no folder is put inside itself, also when the same folder is reached as a disk and as
a pinned location. A moved folder takes its empty folders along, and its own emptied folder is removed
before the job counts as done (`JobsController.onEnded`).

The question covers what was there when it was asked. For what comes later, a transfer of a name that was
not answered with Replace carries an override that makes rclone leave an existing file alone
(`TransferService.transfer`, `replaces`), and a retry carries it too. It is `IgnoreExisting` for single
files and moves, and `Immutable` for copied folders: `copyfile` and `movefile` ignore `Immutable`, and a
`sync/move` with it could delete a source it has not copied. rclone calls a skipped file a success, so the
job checks and ends as Failed. When the engine goes away its jobs fail at once, because a new engine
numbers its jobs from 1 again.

Three properties hold the whole thing together:

- **It fails closed.** A destination that cannot be listed used to become an empty name set, which
  reads as "no collisions" and dispatches a plain overwrite — the one path here that could destroy a
  file without ever asking. Now it transfers nothing and says so.
- **It is re-entrant-safe.** A latch blocks a second paste or drop while one is resolving, so a
  double gesture cannot stack two conflict dialogs or dispatch the same move twice.
- **It reports whether anything actually ran**, so a cut clipboard is cleared, and a selection
  dropped, only on a real dispatch — cancelling a prompt used to be indistinguishable from
  succeeding.

**v0.7.6 finished the job.** Paste, "Copy to…" and "Move to…" already went through it; five paths
went straight at the transfer service and so overwrote silently — **Download** from the pane's
context menu, from the [inspector](../../app/lib/src/ui/inspector_panel.dart) and from the
[selection action bar](../../app/lib/src/ui/selection_actions.dart), the **OS drag-and-drop upload**,
and the **"Copy / Move to other pane" buttons**. Downloading a file you already have, and dragging one
into a folder that holds that name, are ordinary actions, not exotic edges. All five now share the
helper.
An OS drop that carries paths from several source folders is grouped by folder and asked about once
per group (a drag out of a single Explorer window — the normal case — is still one prompt).

**What this does not cover**, so nobody assumes more than is there: the prompt guards transfers of
*named items into a folder*. A whole-folder Copy/Move/**Sync** from the options dialog is a different
shape of operation and is governed by its own confirm and by the §5.2 preview — a sync has no list of
incoming names to intersect, which is exactly why it needs a change-set instead.

**A move that replaces, inside one remote.** rclone deletes the old file there before it asks the remote
for the move, so a move that then failed left neither. With Replace such a move now sets the old one aside
first ([`set_aside.dart`](../../app/lib/src/state/set_aside.dart)): `Suffix` for a file, `BackupDir` for a
folder. It is deleted when the new one is there, and put back after a failure or a Stop. That is one rename
and one delete per replaced file, only where the backend has `Move`. An alias counts as the remote it leads
to. If the app or the engine is killed in between, the old file is still there under a name with
`airclone-old-` in it; a retry that cannot put it back stops there, so that it does not go over it.

**What looks alike is sent all the same.** rclone takes two files of one size and time for the same file, and
of one size alone where a backend has no times (plain WebDAV). It then copies nothing, but a move still
deletes the source, which was the only copy of the new contents. So Replace sends `IgnoreTimes` with every
move, with a copy of one file, and with a copy of a folder where one side has no times.

**A Move with options**, ad hoc, saved, scheduled or headless, has the same protection
(`transferAdvancedRaw`). `IgnoreTimes` goes with every one of them, whatever *Compare by* says. The kept files
go into `airclone-old-…` *inside* the destination, because that can be a whole remote; a filter rule in front
of the user's own (`filterLeavingOut`) makes rclone accept that. *Skip newer files* would let rclone delete
the older source without sending it, so a move with it runs with `IgnoreExisting`: what both sides have stays
on both, and the job says how many. *Skip existing* and *Immutable* replace nothing. *Keep replaced files*
keeps the old ones under `.replaced`, also after a failure. The scheduler waits until the job has put things
right (`Job.settles`) before it records a run.

**Links on an SFTP server.** rclone lists a link to a folder as a folder, with nothing to tell it by. A purge, a
move file by file, a sync that deletes and even a rename then act on the folder it leads to.
[`server_links.dart`](../../app/lib/src/state/server_links.dart) finds them: what a listing with `skip_links`
lacks is a link. It follows alias, crypt, union, combine, chunker, compress and hasher down to the server, and
throws for a wrapper it does not know. What it is used for:

- **Delete** (`FileOps._deleteServerFolder`) looks for links to folders first, removes them, and purges with
  `skip_links`. rclone has no call that removes such a link, so a small file is renamed over it (`NoCheckDest`) and
  then deleted; the server refuses that where a real folder is. One it cannot remove stops all of it before a file
  is deleted. `skip_links` alone is not enough: a link named itself, and one half of a union, are still followed.
- **Move, Sync, Two-way sync** (`TransferService._linkInTheWay`) do not begin. A move that is one rename on the server
  does, and so does a **Rename** (`linkInRename`). rclone renames a folder in one step only when every remote behind it
  can (`DirMove`) and **no filter at all** is active, which includes the engine's own flags: `isFiltered` asks
  `options/local`, and no clear answer counts as a filter. A rename of a link itself is refused.
- **Find duplicates** and **Clean up old versions** list without links.

The search costs one listing for each folder, two for one with folders in it. It uses the remote as it is and with
`skip_links`, which are two pools of connections to rclone, so it stays at nine together (fewer with `Checkers` or
`connections`), and `idle_timeout` closes them before the real work needs its own. After any failure it starts again
with one folder at a time: where rclone has no connection left to ask what a link leads to, it lists a file and no
error. A folder that may not be read stops a delete, but not a sync or a move, which do not get into it either.

The console and mounted drives follow links, as rclone does.

**One thing under two names.** A disk and a WebDAV server on it, or a remote and the drive it is mounted as,
are two remotes to rclone: it would send the file over itself and then delete it as the source.
[`same_place.dart`](../../app/lib/src/state/same_place.dart) finds out before every transfer, tasks
of all kinds included. A copy or sync needs it as much as a move: while the server shows an old listing, rclone
takes the file for missing there and empties the one it is reading. When the names or contents suggest it, it
makes an empty folder `airclone-check-…` (a tiny file on object storage) in one folder and looks for it in the
other. Many services keep that in their trash and may tell others, so it starts with a disk and goes online only
for the rest. **A mark is still made online** when:

- a disk is compared with a file server (WebDAV, SFTP, FTP, SMB), a bucket or a remote of unknown type, and the
  mark on the disk was not seen there (it may show an old listing);
- a disk is compared with a cloud service and the disk cannot be written to;
- both sides are online: on one of them (the server, if one is), and on both when neither is a known service that
  always shows what it has, or one is of a type that is not known;
- the "disk" is really a drive mounted by another program, or a folder that a sync client watches.

It is never made between two different services (Google Drive and OneDrive), nor in a cloud service that is
compared with a disk that can be written to. A drive that this engine has mounted counts as its remote
([`remote_nature.dart`](../../app/lib/src/state/remote_nature.dart)). An answer that needed a mark online is kept
for 30 days per pair of folders ([`places_apart.dart`](../../app/lib/src/state/places_apart.dart), hashes only), for
every kind of transfer. The hash holds everything that could make it wrong: the settings of both remotes and of those
they lead to (a chunker, union or combine), the lasting part of the sign-in where a service has one, and for a disk
which folder of which volume it is ([`disk_identity.dart`](../../app/lib/src/state/disk_identity.dart)). So another
disk under the same letter, a link that leads elsewhere, an edit, a rename or a mount asks again. What cannot be told
is not kept: a crypt on a disk, and any disk on iOS. Signing in, editing or importing remotes in the app forgets all
answers. What a server itself serves at one address can change without any of this showing. This does not notice a
chunker or union over the other side, nor a server whose top folder is involved while its listing is still an old
one.

**A server that does not show a folder yet.** A folder moved within one WebDAV, SFTP, FTP or SMB server to a name
that it says is free: rclone asks for one rename of the whole folder, and `rclone serve` then puts it over files
that are there on its disk. Nothing was set aside, and Stop did not reach it. `_lookAgain` makes the folder first,
which makes the server read it, and removes it again when it is empty. Files that are there are then set aside like
others. WebDAV servers with a database of their own (Nextcloud, ownCloud, SharePoint) are not asked to look again,
because the empty folder would go to their trash. In a folder that the server shows with an old listing, single files it does not show are still replaced
without being set aside, each at the moment when the new one is there.

**Speed.** On one Windows drive a move with old files set aside runs with one transfer and one checker
(`oneByOne`), unless the task sets its own numbers: renames between folders hold each other up there.

**The engine goes away** in the middle of a move that replaces: the job names the folder or file with the old
ones, and Retry puts them back first.

**The app goes away.** What is about to be set aside or extracted is written down first, one small file each in
`leftovers/` of the app's own folder ([`leftovers.dart`](../../app/lib/src/state/leftovers.dart)), and struck out when
it is over. At the next start [a dialog](../../app/lib/src/ui/leftovers_dialog.dart) offers to put the old files back or to
remove the leftovers. Nothing happens by itself. Every run of the app, headless ones too, holds a lock that the
system releases when it ends; what belongs to a run that is alive is not offered. While old files are put back, a
transfer to the same folder waits (`whileOthersWait`): tasks that are due begin at the same start. Putting back replaces nothing:
old files that have a new one in their place stay where they are until they are removed. Not written down, and so
not offered: a remote written out with its options, because these can hold a password. The Type column calls the
names `airclone-old-…` and `airclone-extract-…` what they are.

**Two transfers to one name.** The second waits until the first is over, also when they reach the place under
two remote names. Without Replace it then leaves the first one alone and ends as Failed. This is inside one
app only; a headless run beside it is another process.

**A folder with `A.txt` and `a.txt`** copied to where these are one name: rclone takes one and calls it a
success. The job ends as Failed and names them. This lists the source once more, only for such a pair of
remotes and up to 50,000 entries.

**Not protected:** an upload to another remote that fails on a full WebDAV server. rclone deletes what is left
of it, and the old file with it. Every kind of transfer says then what is gone (of a folder, among the last
100 files) and that the new one is still in the source. rclone also looks for a file with the name
only when a transfer starts, so what another program writes there during a long copy is replaced.

**Archives.** *Extract here* (into a subfolder named after the archive), *Extract to…* and *Compress…* ask
the same question (`askWhereToWrite`). The archive commands ignore `--ignore-existing` and `--immutable`,
so `ArchiveService.runJob` looks once more right before it starts them; what appears after that is not
protected. Extraction uses the engine version gate. A zip, and another archive of up to 1 GiB on a local disk,
is listed first: unsafe or conflicting paths and too little free space refuse it, and the listed size is the
extraction limit. A list that takes more than 20 seconds or cannot be read is done without. rclone 1.75.1 and
later refuses a member with `..` in its path and puts absolute paths inside the chosen folder. Over an existing folder an archive is extracted into a new
folder `airclone-extract-…` inside it and moved into place when it is complete, so a Stop or a full disk
changes nothing there. A remote that can neither move nor copy by itself is written to directly, and the job
names the file that may be cut off. Members that get one name overwrite each other; the job then
ends as Failed and names them.

**Deletes** of several things, or of a folder, are one job with a count and a Stop
([`delete_service.dart`](../../app/lib/src/state/delete_service.dart)). It ends with what is gone and what is not.

On a disk of this computer (`Remote.isLocal`, never an alias or a crypt over one) they go to the bin of the
system without a question: [`recycle_bin.dart`](../../app/lib/src/state/recycle_bin.dart) and
`native/recycle_bin_*.dart`, `IFileOperation` on Windows, `FileManager.trashItem` on macOS, GIO on Linux.
`DeleteService.plan` asks the bin about every item first. A bin never deletes for good: it throws
`BinRefused`, which leads to the question, or `BinFailed`. It gets the one exact path that was picked, and
the names the engine shows with look-alike signs are looked up on the disk. A browser asks the computer that
serves it, over `/api/bin`, which takes the same paths as a delete and nothing else.

For good, a folder on a disk is first removed as if it were empty: that takes a link, and fails for a folder
with something in it. A purge of a link would empty the folder it leads to.

The confirmation catalogue that this belongs to lives in
[Validation Standards](../core/11-validation-standards.md) — the rule there is that anything which
can delete or overwrite names the consequence before it happens.

### 5.2 Marked sync source ("sync to here")

The two-pane transfer needs both endpoints open at once. The **marked source** is the one-pane form:
right-click a folder (or empty pane space) → **Set as sync source**, navigate anywhere — another
folder, another remote — then right-click → **Sync … to here…**, which opens the same transfer
options dialog pre-aimed at Sync. Both rows are Advanced-mode only (Settings → Advanced), because a
one-way sync deletes. Marking raises a snackbar naming what was marked, with a **Clear** action on
it — a mark that produced no visible change is indistinguishable from a menu item that did nothing,
and this one arms a destructive action several clicks later.

The mark lives in `syncSourceProvider` ([sync_source.dart](../../app/lib/src/state/sync_source.dart)),
deliberately NOT on the copy/cut clipboard: the clipboard is a list of names inside a folder, this is
the folder itself, `isNotEmpty` there already drives whether Paste appears, and the two gestures are
orthogonal. Session-only — a mark that survived a restart would be a forgotten pointer attached to an
operation that deletes.

**The gap between the two halves is the hazard**, and is what
[sync_here_action.dart](../../app/lib/src/ui/sync_here_action.dart) exists to close. The source was
chosen minutes ago and may since have been renamed, emptied or deleted, and a one-way sync from an
empty source deletes everything at the destination. So before any options are offered:

- **Overlapping paths are refused**, not warned about — `syncTargetRefusal` rejects identical and
  nested pairs in both directions (case-insensitively, `\` normalized). The marked flow is the first
  one where "sync a remote's root into a folder inside it" is two clicks with nothing on screen to
  make the overlap obvious. A shared name *prefix* (`Photos` vs `Photos-old`) is not containment.
- **An unreadable or empty source is refused**, fail-closed, on the same rule `paste_action.dart`
  applies to an unreadable destination: if we cannot see what is there, we do not write over it. The
  check is an `operations/size` on the marked fs, and a count of zero refuses — including the zero
  that comes back when the engine is not ready, which is the fail-closed half.
- The refusal is a **dialog, not a snackbar** — each one means "the sync you asked for would have
  destroyed something".

**The dry run now answers the question it exists for.** Choosing "Dry run" in the options dialog used
to dispatch the real job with `DryRun` set, which arrives in the Transfers dock as a row reading
"Done" beside a byte count — for a Sync, the one number a dry run is for (how many files it would
DELETE on the destination) appeared nowhere. It now runs a comparison first and shows
[sync_preview_dialog.dart](../../app/lib/src/ui/sync_preview_dialog.dart): deletions first and in
the error colour, then overwrites, then new files, each with its file list one click away, and "Run
it, deleting N" as the commit button.

Built on **`operations/check`**, not on a dry run's transfer log — an evidence-based choice, from
running both against a throwaway `rcd`. `core/transferred` does carry the deletions (`what:
"deleting"`) and its numbers match the real run exactly, but it is a ring buffer capped at ~100
entries per group and returned in completion order: a 300-file dry run comes back as 104 entries,
all deletions, with the transfers evicted. A preview built on it would quietly lie on any sync big
enough to need one. `operations/check` is uncapped and sorted, and `missingOnSrc` **is** the delete
list.

Two correctness rules for that comparison, both load-bearing:

- **It must compare under the transfer's own `_filter`** (hence `filterBlock` being public).
  `operations/check` honours filters, so a preview given different rules than the run reports a
  different set of deletions than the run performs.
- **It must compare the transfer's way** — `--size-only` / `--checksum` decide whether two files
  count as equal, so `previewConfig` carries those and nothing else. Everything else in a transfer's
  config changes what happens to a difference, not whether there is one, and belongs in
  `previewFrom`.

`previewFrom` is where "how the sides differ" becomes "what this would do": only Sync turns
`missingOnSrc` into deletions (Copy and Move report none — reporting them would invent a threat),
`--ignore-existing` means nothing is overwritten, `--suffix` means the overwrites are recoverable,
and `--update` means some overwrites may not happen after all, which is stated as "some" because
rclone decides per file at run time. If the deletions alone would trip `--max-delete`, the preview
says the run would **abort** — worth knowing before starting rather than after.

The menu row names the source (`Sync gdrive:Photos to here…` on empty pane space, `Sync gdrive:Photos
into this folder…` on a folder row, truncated from the left when long) rather than saying "Sync to
here", because the thing about to overwrite this folder was chosen somewhere else entirely. It is
offered even when the paths overlap, so the refusal can explain; a row that is silently absent teaches
nothing. bisync re-uses the existing baseline confirm — an ad-hoc pair has no baseline, so
`TransferService` would otherwise fire `--resync` silently.

## 6. Browsing & viewing

- Navigation: editable path bar + breadcrumb, back/forward/up, per-tab history.
- Views: four `ViewMode`s per pane tab — **list** (sortable Name/Size/Modified/Status columns),
  **icons** (grid/thumbnails), **gallery** (`ViewMode.media`) and **tree** (§6.2, desktop only —
  the switcher hides it on a touch-primary shell). A fifth, `columns`, shows folders side by
  side; only a layout with `LayoutPart.columnView` offers it. The selection and the open folder
  (`BrowserState.openFolder`) are two folders there: Delete acts on the first, Paste on the second.
  [`ColumnView`](../../app/lib/src/state/column_view.dart) decides both, in one step, and does the
  listing; `BrowserState` is its copy, written only in `_columnsChanged`
  ([`pane_columns.dart`](../../app/lib/src/state/pane_columns.dart)). Never change `tree` or `path` by
  hand in this view. `path` is the first column, which is where the user started and not always the
  top of the remote.
  A sixth, `gallery`, is one folder with one entry large and all in a strip, for `LayoutPart.galleryView`. Plus one per-pane **search box** (§6.1).
- **Search (`Ctrl+F` / `Ctrl+Shift+F`) is not a backend search.** One box, one string
  (`BrowserState.filter`), two scopes (`PaneSearch.scope` in
  [`pane_search.dart`](../../app/lib/src/state/pane_search.dart)). *This folder* filters the listing
  on screen (`visibleEntries`, every word in the name). *Subfolders* runs one `operations/list` with
  `recurse: true` over the pane's folder **as an async job** (`_async` + `job/status`, `job/stop` on
  Cancel / navigation / tab close) — the synchronous form hit the 30-second rpc timeout on exactly
  the trees worth searching. The answer is cached per session (`fs|folder`, 2 minutes, dropped by
  `refresh()`), so refining the query never re-lists; matches are ranked in Dart (`matchHits`). No
  backend query API, no capability gate: on a large remote it costs a full recursive listing of the
  subtree, capped at 250,000 entries. It lists `remote.fs`, not `listFs` — following symlinks is
  right for one folder and a loop hazard for a tree.
- **Results carry full paths, like tree rows.** A `SearchHit` resolves rclone's relative `Path`
  against the search root once, at ingest; every row action builds its `_EntryLoc` from the hit
  (`_hitLoc`), with the scan's own listing of that folder as siblings. While results show,
  `selectedEntries` is empty and select-all is inert (the tree's "safe failure") — multi-select over
  results is Phase B of [the search plan](../../dev/plans/search-scope-plan.md). Navigation of any
  kind resets the scope to *This folder*.
- Selection: multi-select (Ctrl/Cmd-click, Shift-range, Ctrl+A), keyboard ops (`F2` rename, `Del`
  delete, `Ctrl+C/X/V` across panes).
- Preview: inline image/audio/video/PDF/text, streamed via the engine (no full download); pop-out
  viewers for media.
- File ops: new folder, rename, delete (with confirm), copy/cut/paste across remotes, public link
  (capability-gated), get size/about, **checksums** (per file, from the context menu), **compare two
  panes** (`operations/check` between them, bucketed into match / differ / missing either side) and
  the **duplicate finder** (same-content copies grouped, each deleted by its own unique path, so
  same-name Drive duplicates stay unambiguous).
- **The archive actions are build-gated.** *Compress…*, and on an archive *Extract here* /
  *Extract to…* / *List contents…*, shell out to the `rclone archive` CLI, so they appear only where
  this build may spawn a subprocess (`subprocessAllowedHere`). A store build bundles no binary, and
  the rows are absent there rather than present and dead.
- **Recent folders are opt-in and never written to disk.** Off by default; the switch is in Settings
  and *it* persists, while the trail itself is session-only (capped at 12, newest first) and feeds
  the Home screen's "Recent" row and the Ctrl+K palette. Turning it off drops what was already
  collected rather than merely hiding it, and while it is off nothing is recorded at all. The reason
  is that a trail nobody asked for puts remote and folder names on the first screen of the app, where
  anyone glancing at the window can read them.

### 6.1 "Empty folder" is a claim, and sometimes a false one

A `crypt` remote whose password or salt does not match the data it wraps behaves perfectly in every
way a UI can see: it constructs, it reports quota, `operations/list` returns 200. Only the **names**
fail to decrypt — rclone skips those entries, logs a `NOTICE: … Skipping undecryptable file name: …`
per entry, and returns the listing minus them. Six directories therefore arrive as an empty list, and
a pane that trusts the response renders a confident "Empty folder" over a full one. That reached a
real user, who reasonably concluded their backups had vanished.

So the pane no longer says "Empty folder" when it can tell the difference. It samples the engine
log's notice counter either side of its own listing and, for a `crypt` pane, reports the delta as
**"N items hidden"** with the likely cause (a padlock, not a spinner) — or, when *some* entries did
come back, as a strip above the listing saying the same thing. Attribution is deliberately a miss
rather than a false alarm: the notice carries the encrypted name and no remote, so a crypt reached
*through* an alias or union is not attributed and keeps the old, silent behaviour. The counter, the
regex that feeds it and the sampling rule are owned by
[Performance & Reliability Standards §3.4](../core/14-performance-standards.md); the browser only
decides how to say it.

### 6.2 The tree view

The fourth view mode ([`explorer_file_area_tree.dart`](../../app/lib/src/ui/explorer/explorer_file_area_tree.dart), state in
[`tree_state.dart`](../../app/lib/src/state/tree_state.dart)) is an expandable hierarchy inside one
pane, with the Details columns and keyboard expand/collapse. It is **one flat `ListView` over a
flattened forest** rather than a scrollable per level, so a deep tree costs what any other long
listing costs. The view-mode comparison table lives with
[Explorer design § View Modes](../core/20-explorer-design.md#-view-modes).

Two properties are worth knowing here because they are the opposite of how the flat listing works:

- **A folder's listing is fetched on first expand and kept across collapse**, so re-opening costs
  nothing. The set of open folders is session-only on purpose — a tree that reopened forty folders
  at launch would issue forty listings. Selection likewise spans folders, which the flat pane's
  per-folder selection cannot express, so the tree carries its own.
- **Every row resolves its path from the folder it was listed from, never from `state.path`.** The
  tree holds many listings at once, so "the pane's current path" is not an answer to "where is this
  row" — in this view `state.path` is only the root the tree hangs from. That is the v0.5.0
  stale-listing race written down as an invariant rather than re-fixed, and it is the thing to
  preserve when adding an operation to this view.

## 7. Relationship to the OS mount

The explorer and the mount are **complementary**:

- **Explorer** = primary, fast, in-app file work (drag-drop, server-side moves, jobs).
- **Mount / system Files** = a convenience so the remote is reachable in *other* apps; slower for
  upload/move due to VFS. The UI nudges heavy file work back into the explorer.

**A mount can keep its letter.** rclone's `*` takes the next free drive letter, which is right for a
one-off and wrong for a drive you have shortcuts, scripts or muscle memory pointed at — mount two
remotes in the other order and yesterday's `K:` is today's `L:`. The mount dialog therefore offers
*"Always mount this on K:"* (or, with Auto selected, *"Reuse whichever letter this mount gets, next
time"*), and a ticked box pins the mount point in
[`mount_letters.dart`](../../app/lib/src/state/mount_letters.dart). Three details are deliberate: the
pin is keyed by the **full fs** (`gdrive:` and `gdrive:work` hold different letters instead of
fighting over one), it is written **after** the mount succeeds and to the letter rclone *actually*
used — so ticking the box with **Auto** selected means "put it back where it landed" — and unticking
forgets the pin rather than leaving a stale one behind. Opening the dialog preselects a pinned letter,
and stays silent when there is none rather than resetting your last choice to Auto.

On **mobile** there is no equivalent of mount yet: the per-remote **"Show in Files"** toggle
(`DocumentsProvider` / File Provider) is designed but not built — see
[02-product-context](../core/02-product-context.md), which owns that status. The in-app explorer is
therefore the *only* surface on a phone, as well as the primary one.

---

## RC surface used (quick map)

`config/providers · config/create · config/update · config/delete · operations/list · operations/stat
· operations/mkdir · operations/copyfile · operations/movefile · operations/deletefile ·
operations/copyurl · operations/purge · operations/publiclink · operations/fsinfo · operations/about
· operations/size · operations/check · sync/copy · sync/move · sync/sync · sync/bisync · core/stats ·
core/bwlimit · job/status · job/stop`

`operations/list` is also the collision probe behind §5.1, and `operations/check` is what makes the
§5.2 preview trustworthy — `core/transferred` would have been the obvious source and is a capped ring
that silently loses entries. [External Integrations](../core/10-external-integrations.md) owns the
per-method contracts and that trap.

**Related:** [App Structure & Layouts](../core/05-app-structure.md) ·
[Core Architecture](../core/08-core-architecture.md) · [Design System](../core/06-design-system.md) ·
[Features Index](features-index.md)
