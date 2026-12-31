# Browsing your files

The file browser is the part of Airclone you will spend most of your time in. It lists a folder on
a cloud remote or on a local disk, and it works the same way for both: the same views, the same
sorting, the same menus. Nothing is mounted and nothing is downloaded in the background — the
listing you see is fetched from the remote when you open the folder.

If you have not connected anything yet, start with [getting started](getting-started.md).

## When Airclone opens

The sidebar and your device folders are available while the engine starts.
Actions that change files and connections are available after the engine starts.
A saved cloud folder shows a loading indicator until its connection can be
read. If your config is locked, the unlock card appears and cloud names stay
hidden until it is unlocked. Your device folders can be used beside the card.

## Which design this page is about

Airclone has three styles, and you pick one the first time you open it: [Windows Style](#windows-style),
[macOS Style](#macos-style) and [Linux Style](#linux-style). They do the same things with the same files, but
buttons, menus and keys are where you know them from. What is special in each is in its own section below.

The rest of this page also describes the **Airclone design** from before, which you still have if you
updated and kept it. Where it names a button without naming a style, it means that design. The names of most
commands are the same everywhere, and `Ctrl+K` finds any command in every style.

### The two arrangements of the Airclone design

Which one you see depends on the **width of the window in logical pixels**, not on the operating system:

- **700 pixels wide or more** — the desktop shell: sidebar, the files on one side or two, a details panel, a
  transfers dock along the bottom.
- **Narrower than 700** — the phone shell: a bottom `Files` / `Transfers` / `Settings` bar, bottom
  sheets instead of menus.

So an Android tablet or an iPad gets the desktop layout, and a desktop window dragged narrow
switches to the phone layout while you watch. An Android TV always gets the phone shell, with the
bottom tabs moved to a left-hand side rail.

Everything below says which of the two it applies to when they differ.

## Two folders at once: Split

Press **`Split`** and the files take one half of the window, with a second side beside them. The new side
starts with the list of your folders, disks and remotes and the line `Choose what to show on this side`.
It is the side in use, so the next place you click in the side bar opens there too. The button is always
in sight, with its word where there is room for it:

| Style | Where `Split` is | On a phone and in a narrow window |
|---|---|---|
| Windows Style | in the row of tabs, beside `+` for a new tab | in the bar at the bottom |
| macOS Style | in the toolbar, beside the views | in the bar at the top |
| Linux Style | in the header | in the bar at the bottom |
| Airclone design | in the address row, beside `+` for a new tab | at the top of the folder |
| Any style on a television | above the files, before `More` | - |

`Ctrl+Shift+S` (`Cmd+Shift+S` on a Mac) does the same, also while you are typing. In a browser it has no
key, because some browsers use that one themselves.

- **The side in use** has its name in bold with a colored line. Click or tap anywhere in a side to use it. The
  keyboard, the side bar, the details and the status bar all follow the side in use.
- **To close the split**, press the same button. The side in use stays. The small `x` beside the name of a side,
  `Close this side`, closes that side and keeps the other one.
- **To get a closed side back**, press `Split` again: beside the line at the top is, for example,
  `Open "Reports" again`. Its folder, its history and what was selected are kept until you close the tab or Airclone. In
  the Airclone design it is simply there again.
- **`Open on the other side`** is in the menu of a folder and of a place: right-click it, or hold it on a touch
  screen. It splits the window if it is not split yet.
- **Drag the line between the sides** to give one of them more room. Airclone remembers it.
- **`Copy to the other side`** and `Move to the other side` are among the commands while the window is split, and you can
  drag files from one side to the other.

**Without room for two halves beside each other** the sides stand one above the other. That is how it is on a
phone held upright; turn it on its side and they stand next to each other. When a window gets too small even
for that, you see one side at a time, with both names above it to change. Where a split could not be used at
all, the button is dimmed and says why when you press it, such as `Make the window wider to show two sides`.
In a small window of the Airclone design the open list of transfers closes to make room, and comes back when you close the split.

On a television one side fills the screen. Above the files are then `Other side`, with the name of the folder that is
open there, and `Close this side`.

In the Windows, macOS and Linux Style the split belongs to its tab: another tab is split or not, as you left it.

In the Airclone design on a phone, the `⋯` (`More actions`) sheet of a folder also has a choice for how the
sides stand under `Layout`:

| Choice | What it does |
|---|---|
| `Adaptive` | side by side where there is room for it, otherwise stacked |
| `Side by side` | left and right |
| `Stacked` | top and bottom |

`Adaptive` is the default. This page calls a list of files a **pane**. Without a split there is one; with a
split each side is one, with its own folder, selection, view and back/forward history.

## Visible marks in names

Airclone shows hidden characters in names as marks like `⟦U+202E⟧`. Check the
whole name before opening, deleting, or replacing it. Copying a path gives you
the original characters, and the name on disk stays as it was.

## Tabs

Each pane holds tabs. On the desktop, `New tab (Ctrl+T)` in the address row adds one and `Ctrl+W`
closes the current one. The tab strip only appears once a pane has more than one tab, or when its
only tab is a console.

A tab is labelled with the folder name, or the remote name at a remote's root, or `New tab` before
you pick anything. The last tab in a pane cannot be closed.

The `Console` button, or `Ctrl+J`, opens a **console** below the files of the tab, which runs rclone
commands in the folder you have open. It can also have a tab of its own, labelled `Console`. See
[the command console](console.md).

## The address bar and getting around

The desktop address row, left to right: `Back (Alt+←)`, `Forward (Alt+→)`, `Up (Alt+↑)`, `Refresh`,
`New tab (Ctrl+T)`, the breadcrumb path, the search box, and `Home`, the list of places. `Split` is
beside `New tab`.

The breadcrumb shows the remote followed by each folder in the path. Click any crumb to jump
straight there. When the trail is too long for the width, the middle collapses into a `…` chip whose
menu lists the folders it hid.

To **type a path instead**, click the empty space to the right of the breadcrumb or the `Edit path`
button, and the bar turns into a text field (`Type a path…`) with the remote name shown as a fixed
prefix. Press Enter to go, Esc to cancel. `Ctrl+L` or `Alt+D` puts the bar into that mode from the
keyboard.

On the phone the header shows a scrollable breadcrumb you can tap to jump to any ancestor. The
button at the left of the header changes meaning with where you are — its tooltip reads `Up` inside
a folder, `All locations` at a remote's root, and `Close console` on a console tab. Inside a folder a
**Home** button beside it (`All locations`) goes straight back to the list of locations, and so does
tapping `Files` in the bottom bar when you are already on it.

**Disks on Windows:** a USB stick or another disk you plug in shows up within a few seconds, and one you pull out
goes. If it does not, press `F5`. A tab that is open on a disk you pulled out says that the disk is not connected,
and shows the folder again when the disk is back. When you change the memory card in a card reader, an open tab
shows the new card within a few seconds, with nothing selected.

**Free space** is asked again after your own copies, moves and deletes there, when you press `F5`, and every few
minutes while it is on screen. A cloud is asked at most twice a minute, so its number can lag a little behind. One that did not accept the user name,
password or sign-in is not asked again until you press `F5` or correct it, so that it does not lock you out.

Opening things:

| Gesture | Desktop | Phone and tablet touch |
|---|---|---|
| Single click or tap on a folder | opens it | opens it |
| Single click or tap on a file | selects it | opens Quick Look |
| Double click on a file | opens Quick Look | — (no double tap; it would delay every single tap) |
| Right click / long press | opens the item menu | opens the item menu |

On touch you can also **pull down on the list to refresh** it. The desktop refreshes with the
`Refresh` button or `F5`.

If a refresh fails, the files you were looking at stay on screen under a bar that says they may be out
of date. You can keep working with them. The bar has `Try again`, and `Sign in again` when the sign-in
has expired. If the folder itself is gone, the error replaces the list instead.

## View modes

| View | Called | Shows | Available on |
|---|---|---|---|
| List | `List` | rows with Name, Size and Modified columns | everywhere |
| Icons | `Icons` on the desktop switcher, `Grid` in the phone sheet | thumbnail or icon tiles | everywhere |
| Gallery | `Media gallery` in the desktop View menu, `Gallery` elsewhere | images and video only, grouped by day | everywhere |
| Tree | `Tree` | folders you expand in place, with the same columns | Windows, macOS and Linux only |

The **Tree** is absent on Android and iOS. That is deliberate rather than an oversight — there is no
room on a touch screen for indentation plus three columns — and it holds even on an Android tablet
or an iPad showing the desktop layout. A remote you last viewed as a tree on a computer opens as a
list on a phone.

On the desktop the `View` menu in the command row carries the modes plus four icon sizes:
`Extra large icons`, `Large icons`, `Medium icons` and `Small icons`. Picking a size also switches
the pane to Icons. If you kept the Airclone design in the colors of a system (`Airclone with Windows colors` and the like), the pane
additionally gets a small segmented switcher next to the `Sort` menu, and the Windows colors put
`Details view` and `Large thumbnails` toggles in the bottom-right of the status bar.

On the phone, `⋯` → `View` lists `List`, `Grid` and `Gallery`, and the view button in the header
cycles through those three in that order. Its tooltip tells you where you are: `View: List`,
`View: Grid`, `View: Gallery`.

Airclone remembers the view mode, sort order and icon size **per remote**, so a photo remote can
open in Gallery while a documents remote opens as a list.

### The Gallery

The Gallery shows images and video and nothing else. Items are grouped by the day they were last
modified, newest day first, under headers that stay pinned as you scroll; anything without a
modification time is collected into a final `Unknown date` group. In the preview of a photo or video from
here, Next and Previous go through them in that order; from a video they go to the next video.

Because it filters, a folder of documents looks empty in this view. Rather than leave you at a dead
end, the Gallery says `No photos or videos here`, tells you how many folders and files it is
hiding, and offers a `Show all files` button that switches the pane to the list.

### The Tree

Click a folder's arrow to expand it; the contents are listed the first time you open it and cached
after that. With the tree focused, the arrow keys move a cursor (Left collapses or climbs to the
parent, Right expands or steps into the first child), Home and End jump to the ends, and Enter or
Space toggles a folder or previews a file.

Two behaviours are worth knowing because they look like bugs and are not:

- **Collapsing a folder drops any selected rows inside it.** A selection you cannot see is a
  selection a later Delete would act on blindly, so the app lets it go.
- **The details panel shows the folder summary, not the row, while the tree is showing.** A tree row
  can live several levels down, and the details panel is built around one flat folder.

## Sorting

Sort by `Name`, `Size` or `Modified` — from the `Sort` menu on the desktop, from `⋯` → `Sort by` on
the phone, or by clicking a column header in the List and Tree views. Choosing the column you are
already sorted by flips the direction.

Two rules never change, whatever you sort by:

- **Folders always come before files.**
- **Items with no modification time sort last**, in both directions, because the remote did not tell
  us when they changed rather than telling us they are old.

In the List and Tree views the `Size` and `Modified` columns can be resized by dragging the thin
divider on their left edge. The widths are remembered.

## Searching

Every pane has one search box. On the desktop it sits in the address row (`Ctrl+F` puts the cursor
in it). On a phone or a TV, tap the magnifier in the folder header (or `⋯` → `Search` when the pane
is narrow) and the box takes the folder title's place.

**It starts with this folder.** The hint says `Search this folder`, and typing narrows the list as you
type. It is instant because it works on the listing already on screen. Every word you type has to
appear in the name, in any order, ignoring case. A line under the box says how many items in this
folder match. When nothing does, the pane says `No matches` rather than `Empty folder`.

**One step reaches every subfolder.** Two ways to get there, whichever is nearer:

- the switch under the box, `This folder | Subfolders`;
- the row at the bottom of the pane, `Search subfolders for "<what you typed>"`. It shows whenever
  the box has text, including under `No matches`, and on a TV it is where DOWN takes you.

`Ctrl+Shift+F` on the desktop does the same and keeps what you typed. In Windows Style on a
desktop or tablet the switch is the drop-down inside the search box, and the results are rows like
any other files, with a `Folder` column.

Subfolders scans the folder you are in and everything beneath it once, then searches that as you
type, so refining a search costs nothing. The line under the box shows `Scanning <folder>…` with a
clock and a `Cancel` button while it runs. On a large cloud remote that can take a while, and the
scan is one listing request. The results replace the folder's list. Each row shows the folder the
match lives in. A word can match the name or that folder path, so `2024 beach` finds
`Photos/2024/beach.jpg`. Matches whose name starts with what you typed come first.

Open a result the way you would open it in the folder: a folder opens, a file previews. Its
right-click (long-press, or RIGHT on a remote) menu has the usual actions plus `Show in folder`,
which goes to the file's folder and selects it there. Selecting several results at once is not
supported yet.

`Esc` (or Back on a phone or TV) steps out one level at a time: from the results back to this folder,
then clears the text, then closes the box. Going to any other folder also resets the search to `This
folder`, because a search describes the folder it started from.

Two notes can appear above the results. On an encrypted (crypt) remote, `N names could not be
decrypted — results may be incomplete.` means rclone skipped names it could not decrypt during the
scan; see [When a folder looks empty](#when-a-folder-looks-empty). A search looks at up to 250,000
items for its answer and says so when it cuts; a very large tree still takes time and memory to
list. Start from a smaller folder to search the rest.

## Selecting files

**On the desktop**, click a file to select it and click it again to deselect. Click more files to add
them. `Ctrl+A` selects everything currently displayed and `Esc` clears the selection. The status bar
shows the count and the total size, and the command row shows `N selected` with the actions that
apply to it. Folders have no size in a listing, and some online documents have none either, so a
selection with any of those reads `at least 12 MB`, or shows no size when none is known. To measure
a folder, use `Folder size`. A big folder in a cloud can take minutes: `Stop`, or leaving the place,
ends the counting.

**On touch**, long-press an item and choose `Select` at the top of the menu. The pane drops into
selection mode: a plain tap now toggles items instead of opening them, and the pane header turns
into a selection bar with a close button, the live count, select-all, `Copy`, `Cut` and `Delete`.
The system Back button clears a selection before it does anything else. In Windows Style, Back at
the top of a tab goes to the start page (**This phone** or **This tablet**, for example), from there to the tab you used
before, and only then out of the app.
Leaving with Back while files are on their way puts Airclone in the background: they go on, and are still
listed when you come back.

`Select all` is deliberately narrower than it sounds in two views:

- In the **Gallery** it selects the photos and videos on screen only — never the folders and other
  files the gallery is hiding. Selecting something invisible and then deleting it would remove far
  more than you asked for.
- In the **Tree** it selects the rows currently expanded and on screen, for the same reason.

## The details panel

`Show details (Ctrl+I)` opens a 300-pixel panel on the right of the desktop shell, headed `DETAILS`.
It follows the active pane and has two tabs, `Overview` and `More`. For one file it shows the date and time
it was changed in full; the list has only a short form such as `3w`. There is no details panel in the
phone shell.

With one file selected, `Overview` shows a large thumbnail or type icon, the name, the kind and
size, `Modified`, `Path` and `Remote`, and a row of quick actions:

| Action | When it appears |
|---|---|
| `Preview` | always |
| `Open` | local files, desktop |
| `Show in folder` | local files, on builds allowed to launch your file manager |
| `Download` | files on a cloud remote |
| `Copy path` | always |
| `Copy link` | only when the backend supports public links |

`More` shows the MIME type, the full path, the remote's rclone `fs` string, the backend type and
whether the backend supports public links. With several files selected you get the count, the total
size and `Download all`. With nothing selected you get a summary of the folder itself.

## Quick Look and Preview

Airclone has two viewers, and they are not the same thing.

**Quick Look** is the immersive one. Press `Space` on a selected file, or double-click a file on the
desktop, or tap a file on a phone. It opens over the whole window and you can move through every
file in the folder without going back to the list.

- **Desktop:** chevrons at the sides, `←` and `→` to move, `Space` or `Esc` to close. The hint at
  the bottom says so. An image can be sent to its own resizable window with
  `Pop out to a new window`; the overlay stays open behind it.
- **Android and iOS:** edge to edge on black with the system bars hidden. Swipe between items, tap
  once to hide or show the controls. The overflow holds `Open in another app` and `Share…`.

**Preview** is the smaller dialog. It comes from `Preview` in the right-click menu and from the
`Preview` pill in the details panel. It shows one file, with its name, size and a close button.

Both render the same things:

| Kind | Extensions recognised |
|---|---|
| Images | png, jpg, jpeg, gif, webp, bmp |
| Video | mp4, mkv, mk3d, webm, mov, avi, divx, m4v, mpg, mpeg, vob, m2ts, mts, m2t, wmv, asf, flv, f4v, ogv, 3gp, 3g2 |
| Streams | m3u8, m3u (HLS), mpd (MPEG-DASH) |
| Audio | mp3, flac, wav, aiff, aif, ogg, oga, spx, m4a, m4b, aac, opus, wma, mka, ape, wv, tta, dsf, ac3, dts, mpc |
| Documents | pdf, md, markdown |
| Text and code | txt, log, json, yaml, yml, dart, js, ts, py, sh, c, cpp, h, xml, csv, ini, conf, toml |

Disc rips and broadcast recordings (`vob`, `m2ts`, `mts`, `m2t`) and the older ASF container play,
but show the film icon rather than a thumbnail: taking a frame from a
multi-gigabyte file on a cloud remote can take longer than the thumbnail is worth. A `.ts` file is
treated as TypeScript code, not video, because in a file manager it almost always is. In the Web UI
the browser plays the file itself, so most of these containers say plainly that the browser cannot
play them. RealMedia (`rm`, `rmvb`), MXF and bare E-AC-3 (`eac3`) files are not played in the app at
all: the built-in player has no decoder for them, so they offer **Open in another app** instead.

### Audio tracks and subtitles

When a video has more than one audio track, or any subtitles, the player shows an **audio** and a
**subtitles** button next to repeat. They list each track by language, with the channel layout and
the format for audio (`English · 5.1 · AC-3 (default)`), and switch it while the video plays. On
Android TV the same two buttons sit at the end of the control row: press **UP** to reach the row,
**RIGHT** to the button, **OK** to open the list, and **BACK** to close it.

- **Subtitle files beside the video are picked up.** `Film.srt`, `Film.en.srt` or
  `Film.de.forced.srt` next to `Film.mkv` appear in the subtitle list, marked *external*. Airclone
  reads `.srt`, `.ass`, `.ssa` and `.vtt` files up to 2 MB. If the video has no subtitles of its
  own, a file in your preferred language (or the only one there is) is switched on.
- **Your choice is remembered.** Pick a language once and the next video starts in it when it has
  that language. Switching subtitles off is remembered too.
- **Picture subtitles do not show yet.** Blu-ray and DVD rips carry subtitles as images (PGS,
  VobSub). They are listed as *can't be shown here*, and a film whose default subtitle is an image
  starts with subtitles off instead of showing nothing.
- **Not in the Web UI**, where the browser plays the video and offers no track choice.

### Streams and network playback

A `.m3u8`, `.m3u` or `.mpd` on a remote is a **playlist**, not a video: a short text file listing
the segments that make up the stream. Opening one plays it — Airclone fetches the segments as it
goes. Playlists never get a thumbnail, because there is no picture in the file to take one from.

You can also play a stream that is not on a remote at all. **Open network stream…**, in the pane
menu and in the `+` sheet on a phone, takes an address and plays it: HLS, MPEG-DASH and RTSP, plus
RTMP and SRT. It needs no remote, because a stream is not a file on one.

Airclone sends **no account details** to an address you type. The sign-in Airclone uses for its own
engine is for a port on your own machine, and it never travels anywhere else.

A file with no extension falls back to the type the remote reports. Anything else gets a
`No preview available` card with an `Open in another app` button where handing the file to another
app is possible. On a desktop, if the remote is already mounted, `Open in another app` opens the
file straight from the mounted drive, so a large video starts at once instead of downloading first. Text and markdown are capped at 512 KB and truncated past that, with a note, so a
stray multi-megabyte log cannot lock up the window.

### Operations from the preview

Both preview surfaces have a **delete** button. It asks first, with the same confirmation the file
list uses.

Quick Look carries the rest of the file's operations behind its `⋯` menu, so you rarely need to
close it and go and find the file again. The menu is the same everywhere: a bottom sheet on a phone,
a drop-down from the toolbar on a desktop, and the same set of operations in the Web UI.

| | |
| :--- | :--- |
| **Rename** | Keeps the file on screen under its new name — a rename is not a reason to lose your place in a folder you are working through. |
| **Public link** | A shareable link, where the backend can mint one. This is usually where you decide a file is the one to send. |
| **Checksums** | The same dialog the file list offers. |
| **Copy path** | The full `remote:path`, for the console, a script or a message. |
| **Delete** | Always last in the menu and set apart from the rest. On a disk of this computer it moves to the Recycle Bin or Trash; elsewhere it cannot be undone. |
| **Open in another app** | Hands the file to whatever your system uses for it. On iPhone and iPad it is **Open in Quick Look**: the previewer Files and Mail use, which shows Word, Excel, PowerPoint, Pages, Numbers, Keynote and more, with its own share button. A type Quick Look cannot show opens the share sheet instead. Android and desktop have no built-in previewer, so there the file opens in another app. |
| **Share…** | Phones only, where the system has a share sheet. |

Copying or moving to another folder is still done from the file list: those need a destination, and
choosing one from inside a fullscreen preview is a different design problem than adding a button.

The smaller **Preview** dialog has delete and nothing else. It opens from the details panel, where
`Copy path` and `Copy link` are already a row away from the `Preview` pill that opened it.

In Quick Look the overlay **stays open and moves to the next file**, which is the point: culling a
folder of photos is one confirmation per file instead of preview, close, find, delete, reopen. It
closes when the last file is gone. The folder behind it re-lists straight away, so what you see is
what is there.

## Thumbnails

<p align="center">
  <img src="../screenshots/thumbnails-grid.png" alt="A folder of a cloud shown as a grid of pictures" width="760">
</p>

Thumbnails are generated by Airclone itself: images are decoded from their bytes, videos have a
frame captured. They are cached on disk, and **the cache is encrypted at rest** — bound to your
rclone config password when the config is encrypted.

Thumbnails are **on by default**. In Windows Style each remote has its own choice, and this
computer has one for all its disks and folders: `Pictures and videos`, `Pictures only`, or
`Off, show icons`. It is under `View` → `Thumbnails` (in the View sheet on a phone), and in the
right-click menu of every drive, remote and location. The first line of that menu says which place
the choice is for, or what overrules it: `Off everywhere (Settings)` or `Saving mobile data`.
The Airclone design has one switch for the open place, `View` → `Thumbnails` or `Thumbnails` in the
phone's `⋯` sheet, which turns all of them on or off.

Settings → `Thumbnails and previews` holds what counts everywhere:

| Setting | What it does |
|---|---|
| `Always show icons, never thumbnails` | turns thumbnails off for all places. The choices of the places are kept for later. Also under `View` → `Show` in Windows Style. |
| `Pictures on folders` | `On this PC` (the default; on another device its own name), `Everywhere` or `Never`. A folder shows the first picture inside it. On a remote that takes a listing and a download for each folder on screen, so it is off there unless you choose `Everywhere`. |
| `Save mobile data` | Android phones and tablets. On mobile data only pictures up to 1 MB load, and no videos. On by default. |
| `Stored thumbnails` | how much is on disk, with `Clear`. At most 1 GB, or 250 MB on phones and televisions; those not looked at for the longest go first. Not in the Web UI, where a browser keeps none. |
| `Keep in memory only` | never writes a thumbnail to disk. |

A thumbnail that is stored is always shown, whatever the network. Otherwise Airclone downloads the
original to make one, but on a remote not when:

- the picture is **over 10 MB**, or the remote does not say how large it is. Point at the icon to see
  why; right-click → `Show thumbnail (downloads 38 MB)` makes that one anyway.
- **this device cannot decode it.** HEIC, AVIF and TIFF depend on the system, so Airclone tries a tiny
  picture of each once per start. SVG and camera raw files keep their icon.

A remote that sends nothing for 20 seconds is given up and not asked again until you refresh the
folder or use `Load missing thumbnails`. A slow one may take as long as it needs. Every remote has its
own places in the line, so one that hangs does not hold up another, or this computer.

A folder's picture is remembered too. On a cloud remote Airclone looks for changes when a tile appears
and the last look was more than 15 minutes ago, when the remote reports that the folder changed, or
when you opened the folder and its first picture was different.

Three actions appear once thumbnails are on for the place you are looking at. The Airclone design has
the older names, in brackets:

| Action | What it does |
|---|---|
| `Load missing thumbnails` (`Reload thumbnails`) | asks tiles that never loaded to try again; tiles that already have a picture are untouched. This is the cheap fix for "some of them didn't appear". |
| `Load all in this folder` | loads a thumbnail for every image and video in the folder, not only the ones on screen, so scrolling is instant afterwards. It first asks, and says how many there are and how much that downloads; the ones already stored are left out. The status bar counts along with a `Stop`; leaving the folder stops it too. |
| `Make thumbnails again` (`Rebuild (clear cache)`) | makes the thumbnails on screen again from the files; in Windows Style only those of the place whose menu it is. Use it when a cached picture is stale or plainly wrong. |

In the Airclone design these sit at the foot of the `View` menu. On its phone version they are inside the collapsed
`ADVANCED` group at the bottom of the `⋯` sheet.

Two things Airclone will refuse to do:

- **It will not download an online-only file just to draw a thumbnail.** See
  [Files stored online only](#files-stored-online-only) below — Airclone shows the plain type icon
  rather than pulling the whole file down to make a picture of it.
- **It will not fetch an enormous image original.** Images above 128 MiB are skipped, also when asked for. Videos are not
  size-limited, because a frame is streamed rather than the whole file read.

Copies of files you previewed or opened in another app are kept apart, in Settings →
`Storage & updates` → `Cache`.

## Files stored online only

A folder synced by OneDrive, Proton Drive, iCloud or Dropbox can hold files that are not really on
the disk — only a placeholder. Opening one makes the system fetch the whole file first. Airclone
recognises these on **Windows** (Files On-Demand) and on **macOS** (File Provider), and marks them in
the file list with a **cloud outline** instead of the usual type icon, so you can see which files
would need downloading before you touch them. **Folders are marked the same way** when the provider
says the folder's contents are not here — worth seeing before opening one that would pull down
gigabytes.

Asking for one thumbnail anyway is a right-click: `Show thumbnail (downloads 3.0 MB)`. That choice lasts
for the session and is not remembered, because a decision made on home wifi should not still apply
on a hotel connection next week.

**Browsing costs nothing.** Names, sizes, dates, sorting, searching, renaming and moving all read the
placeholder, never the file, so you can work through a synced folder freely on any connection.

**Reading the contents is what downloads it,** and Airclone always asks first:

| Action | What happens |
| :--- | :--- |
| Browse, sort, search, rename, move | Free. Nothing is downloaded. |
| Preview / Quick Look | **Asks.** Shows the size and a `Download & preview` button. |
| Checksum | **Asks**, the same way. |
| Thumbnail | Skipped, and the file shows a cloud outline instead. Right-click → `Show thumbnail (downloads 3.0 MB)` if you want one for that file. |
| Duplicate scan | Skips them, and tells you how many it skipped and how much they hold. |
| Download, Copy, Sync, Backup | **Proceeds.** Downloading is the thing you asked for. |

That last row is the deliberate exception. Everywhere else a download would be a side effect of
looking at something; in a transfer it is the point, and asking twice would just be nagging.

## The item menu

Right-click an item on the desktop, or long-press it on a phone. What you get depends on the item
and on the platform, which is why the list is not identical everywhere:

| Item | Where it appears |
|---|---|
| `Select` | touch only — this is the way into multi-select |
| `Open` | folders |
| `Preview` | files |
| `Open in another app…` (`Open in Quick Look…` on iPhone and iPad) | where handing the file to another app is possible |
| `Share…` | files, on phones |
| `Open with default app` | local files on desktop |
| `Show in File Explorer` | local files, on builds allowed to start another program — not the Mac App Store build, not iOS, not Android |
| `Download` | files on a cloud remote, everywhere except Android |
| `Open in Terminal` | one folder that is on this computer, on Windows, macOS and Linux — not the Mac App Store build; see [Open in Terminal](#open-in-terminal) |
| `Copy path`, `Checksums…` | always (Checksums for files) |
| `Copy`, `Cut`, `Paste` | always (Paste when something is on the clipboard) |
| `Copy to…`, `Move to…` | always |
| `Open on the other side` | folders |
| `Set as sync source`, `Sync … into this folder…` | folders; the second once a source is set |
| `Compress…` | builds allowed to start another program |
| `Extract here`, `Extract to…`, `List contents…` | the same builds, and only on a recognised archive. Extracting also needs rclone 1.76.1 or newer, since older versions have flaws in extracting; Settings says so when yours is older |
| `Rename`, `Delete` | always |
| `Get public link` | only when the backend supports it |

Where it can do so quickly, Airclone looks through an archive before unpacking
it: a zip anywhere, and another archive up to 1 GiB on a disk of this computer.
It stops on a name that would leave the folder, on names that would collide, and
where there is not enough free space. Larger or slower ones are unpacked without
this look; the engine still keeps every file inside the folder. A tar may name
a file twice, and the later one is kept. If unpacking
stops, the transfers list says why and whether anything was left in the folder.

There is no `Download` item on Android. Android's folder picker hands back a kind of address that
rclone's local backend cannot write to, so on a phone you copy the file and paste it into a local
folder instead.

Right-clicking or long-pressing **empty space** in a pane gives a shorter menu: `Paste`,
`New folder`, `Refresh`, `Select all` and `Open in Terminal`, plus the sync-source items.

A **new folder** is looked for after it was made. If it is not there, because you may not write there
or the name is not allowed, a message says so and why.

S3 and other bucket storage keeps files only, so an empty folder does not last there. Airclone adds a
small file called `.airclone` to a folder you make there, and to an empty one you copy or move there.
It goes along when the folder is renamed, moved or copied, and does not count in the size of a folder.
You can delete it. If nothing else is in the folder, the folder then goes too. At the top of such a
remote a new folder is a new **bucket**: it gets no file, and its name has rules, which the dialog says.

**Deleting on a disk of this computer** moves files and folders to the Recycle Bin on Windows, or to the
Trash on a Mac and on Linux. It asks nothing, a short message says where they went, and you bring them
back with the system's own bin. To delete for good, press `Shift+Delete`, or `Option+Cmd+Backspace` on a
Mac: that always asks. Airclone also asks, and says why, when something cannot go to the bin: on a
network drive, on a stick without a bin, when the bin is switched off, or when a file is too big for it.
Folders that the system needs, such as your home folder, are not deleted at all.

**Everywhere else deleting is for good and always confirms first:** on a remote, also one that is an
alias of a folder here, and on phones, tablets and televisions. The question names the folder the item is
in, `Cancel` has the keyboard, so Enter deletes nothing, and the wording is blunt on purpose:
"This permanently deletes the folder and everything inside it. This cannot be undone." What the remote
itself does with a deleted file is the remote's business.

Deleting a **link** to a folder removes the link, never what is in the folder it leads to. That holds on this
computer and on an SFTP server, also for the links in a folder you delete, and behind an alias, a crypt or a union.
Airclone looks for links on the server first, which takes a moment in a big folder. To remove one it needs to write
a small file next to it. If a link cannot be removed, nothing is deleted, and the message names the link.

On an SFTP server a link looks like an ordinary folder, and you can open it as before. It cannot be **renamed** from
here. A folder with one in it can be renamed where that is one step for the server, and the links go along. It is
refused, and the message names the link, when files would be moved one by one: with a filter in the engine flags, or
behind a union or a combine with a remote in it that cannot rename folders. **Moving** it is not always possible
either: see [links on an SFTP server](transferring.md#links-on-an-sftp-server). Two ways around Airclone still follow links: a
[mounted drive](mount-and-share.md#managing-mounted-drives) and [the command console](console.md).

**Renaming** asks the remote first whether the new name is free, so it never replaces another file. If
the name is taken, or the remote cannot be asked, nothing is renamed and a message says why.

Renaming a **folder** is instant on most remotes. On those without folder renames, such as S3, every
file in it is moved, which takes a while for a big one. If that stops half way, nothing is lost: the
message names the folders the files are in now.

Google Drive allows **two items with the same name** in one folder. Airclone cannot tell those apart:
deleting one says that the other may be deleted instead, renaming one is refused, and
`Find duplicates` leaves them out and says how many. Selecting one selects all of that name, and
deleting them all together is safe.

`Find duplicates` also leaves out links: shortcuts in Google Drive, and links on an SFTP server, whatever that is
behind. A link is no second copy.

## Very large S3 folders

On an S3 connection, a folder whose normal listing has not answered after about 8 seconds
starts loading in parts: the first 5,000 items appear and the notice above the list says
`Very large folder. Showing the first 5,000 files; more load as you scroll.` Scrolling near
the end or pressing `Load more` adds 5,000 more, up to 100,000. `Stop` stops loading and
keeps the rows already shown. `Name starts with` asks S3 for names with that prefix, so it
can find items in a huge folder without loading all of it.

It works for plain S3 connections with the access key and secret saved in Airclone and no
engine flags that change what S3 lists; other clouds and other S3 setups keep the normal
whole-folder listing.

While the listing is only part of the folder (the notice says so):

- Sorting by size, date or type (or by name descending) sorts only the loaded files; the
  notice says so. The default order is by name as S3 returns it.
- Search checks only the loaded files, and the notice says so.
- `Select all` selects the loaded files only, not the whole folder, and the notice says so.
- If a later chunk fails, the rows already loaded stay, and `Try again` continues from the
  failed page.

## Undo a rename or move

Press **Ctrl+Z** (**Cmd+Z** on a Mac), or choose **Undo rename** or **Undo move**
from the folder menu. On a TV it is in the menu **More**, and in the earlier Airclone look in **Tools** or
**More**. On a phone or tablet, you can also use **Undo** in the notice after the action. When a text
field has focus, the shortcut edits its text.

Airclone remembers up to 20 actions while it is open. When you undo, it first checks that the item is
still there, that the old folder is, and that the old name is free; a file must not have changed since.
A folder moves back with whatever is in it by then. Airclone tells you about anything it could not put
back. A file created by another program during the move can still race the engine.

Only renames and ordinary moves that succeeded are remembered. A copy, delete, replaced
file, merged folder or scheduled transfer has no Undo. Changing the engine or
removing or renaming a remote clears the history.

## Open in Terminal

On Windows, macOS and Linux, `Open in Terminal` opens a window of your system's own terminal in a folder.
Right-click the folder, or the empty space in it; in macOS Style it is under `More`. A disk or a folder in the
sidebar has it as well. The `More` or `⋯` menu, the main menu and the command palette (`Ctrl+K`) have it too, for
the folder that is open, and in a [split](#two-folders-at-once-split) window for the one on the side in use.

**Which terminal it is, you decide in your system:**

| System | What opens |
| :--- | :--- |
| Windows | Windows Terminal with your default profile. Without it PowerShell, and if that does not start the Command Prompt |
| macOS | Terminal, or the app that you made the default terminal, if it can open folders |
| Linux | The terminal chosen on your desktop. If none is, the one that belongs to the desktop, or another that is installed |

**The folder has to be on this computer.** A folder on a remote has the command only while Airclone has that
remote [mounted as a drive](mount-and-share.md), and the terminal then opens in the drive. An alias of a
folder here counts as a remote.

- **The window is yours.** It stays open when you quit Airclone. Airclone does not give it the password of your
  rclone config or of the Web UI, and does not run anything in it.
- **In a mounted remote, close the terminal** (or leave the drive in it with `cd ~`) before you unmount or quit
  Airclone. On macOS and Linux a drive that a terminal stands in is busy and may not come off; see
  [Closing Airclone with a drive still mounted](mount-and-share.md#closing-airclone-with-a-drive-still-mounted).
- **The Flatpak** may not start other apps until you allow it, so there the command is greyed out. The
  permission is the one that [mounting](mount-and-share.md#mounting-from-the-flatpak-needs-one-permission) needs.
- **Windows** opens no terminal in a folder whose path is longer than 258 characters, or with a dot or a space
  at the end of its name. A message says so.
- **Windows PowerShell** (the old one, version 5.1) cannot begin in a folder with `[` or `]` in its path: it
  begins in its own folder instead. If it is the default profile of your Windows Terminal, look at the prompt
  first. Without Windows Terminal, Airclone opens the Command Prompt for such a folder.
- To run rclone commands on your remotes instead, use [the command console](console.md) in Airclone.

## Drag and drop

Dragging is a **desktop** gesture. On Android and iOS it is switched off deliberately, because the
long press that would start a drag is the long press that opens the item menu. The one exception is a
mouse attached to a tablet in [Windows Style](#windows-style).

On the desktop you can:

- Drag items from one pane onto the other, or onto a folder tile or row, to copy them there.
- Drag files in from Explorer, Finder or your Linux file manager to upload them into the folder
  you drop them on.
- Drag **local** files and folders out of Airclone onto the desktop or a file manager window to copy
  them out, all that are selected. This works for files on a local disk only: a file on a cloud remote
  has no path for the operating system to fetch, and the other program gets no more than its name as text.

Dragging near the top or bottom of a list scrolls it.

## Folder sizes in the list

Use **Calculate size** in a folder's menu to fill in its size cell. With a mouse, you can also move the
pointer over the empty size cell, or focus it, and press **Calculate**; press the cell again to stop. **Calculate sizes in this folder** counts the folders
shown, one at a time; the same menu then has **Stop calculating folder sizes**.

On a computer, Airclone also counts folders on your own disks by itself. To turn that off, choose
**When I click** in **Settings → Appearance → Folder sizes on this computer**. It never does this for:

- clouds, network drives and mounts, including Airclone's own
- folders with files that are only online
- the folders at the top of a disk
- on a Mac: the folders of your home folder (Desktop, Documents, Downloads and the rest), anything in
  Library, app and media libraries and removable disks, so that macOS does not ask you for permission
  one folder after another
- a folder that takes more than about a second, or holds more than 50,000 items
- phones, tablets, TVs and the Web UI

It waits while a transfer runs or the window is hidden, and stops when you go elsewhere. Those
folders are counted when you ask.

A size starting with **≥** is not complete: some of it could not be read, or has no size. Sizes are
remembered while Airclone is open, and forgotten when the folder changes or you refresh. Rows do not
move while sizes arrive; choose **Size** again to sort by them.

## Folder tools

The desktop `Tools` menu, and the phone's `⋯` sheet, carry the things that act on the whole folder:

| Item | Desktop | Phone |
|---|---|---|
| `Copy / Move / Sync this folder…` | `Tools` menu | `⋯` → `ADVANCED` |
| `Compare with the other side` | `Tools` menu | `⋯` → `ADVANCED` |
| `Upload from URL…` | `Tools` menu | the `+` button → `Upload from URL` |
| `Folder size` | `Tools` menu | `⋯` → `Tools` |
| `Storage breakdown…` | `Tools` menu | `⋯` → `Tools` |
| `Empty trash…` | `Tools` menu | `⋯` → `Tools` |

Copying, moving and syncing are covered in [moving files around](transferring.md).

`Upload from URL…` never replaces a file: if the folder already has one with the name from the address,
nothing is uploaded and a message says so.

## When a folder looks empty

Three different messages, three different meanings:

- **`Empty folder`** — the remote listed the folder and there was nothing in it.
- **`No matches`** — there are items, but none matches what is in the search box. Clear it, or try
  `Search subfolders`.
- **`N items hidden`**, with a padlock — this appears on an encrypted (crypt) remote. rclone could
  not decrypt a single name, so it returned none of them, and the folder is **not** empty. Almost
  always the crypt remote's password or salt does not match the data it is wrapping. If only some
  entries were withheld you get the same fact as a strip above a listing that did come back.

That last message exists because "Empty folder" would be a lie there, and an expensive one — it
sends people looking for missing data instead of a mistyped password.

## Keyboard shortcuts

These work in the desktop shell. **The phone shell has no keyboard shortcuts.** Press `F1` at any
time to see the list in the app; this is the whole of it.

| Keys | Does |
|---|---|
| `Ctrl + K` | Command palette |
| `Ctrl + J` | Open or close the console below the files |
| `Ctrl + Shift + F` | Search here and in subfolders |
| `Alt + ←` | Back |
| `Alt + →` | Forward |
| `Alt + ↑` | Up a folder |
| `Ctrl + F` | Search this folder |
| type… | Jump to a name |
| `Ctrl + T` | New tab |
| `Ctrl + W` | Close tab |
| `Ctrl + Shift + S` | Split, or close the split |
| `Ctrl + I` | Toggle details |
| `Ctrl + A` | Select all |
| `Esc` | Clear selection, then step out of the search |
| `Enter` | Open folder / preview file |
| `Space` | Quick Look |
| `F2` | Rename |
| `Del` | Delete, to the Recycle Bin or Trash on a disk of this computer |
| `Shift + Del` | Delete permanently, after a question |
| `Ctrl + C` | Copy |
| `Ctrl + X` | Cut |
| `Ctrl + V` | Paste |

Four more are bound but not printed in that dialog: `F1` opens it, `F5` refreshes the active pane,
`Ctrl + L` and `Alt + D` focus the address bar for typing a path, and `Backspace` goes up one
folder.

Typing plain letters jumps to the first item whose name starts with what you typed, scrolling the list
only when that item is off screen; the buffer
clears after about a second of not typing.

None of these fire while you are typing in the search box or the address bar, except `Esc`, which
steps out of the search there too, and `Ctrl + Shift + S`. The keys belong to the
field you are in.

In the three styles `F1` lists the keys of that style instead.

## Pinned folders and the order of the side bar

Every style has a list of places on the left. You decide which folders are in it, and what comes first.
It is called the navigation pane in Windows Style and the side bar elsewhere. Pinned folders are
`Quick access` in Windows Style, `Favorites` in macOS Style, `Bookmarks` in Linux Style, and they are in
`Locations` in the Airclone design.

A cloud has the logo of its service there, such as Google Drive or Dropbox. Your own servers, iCloud Drive and
services without a usable logo have a plain icon. The logos belong to their owners, and none of these companies
is behind Airclone or recommends it.

**Pin a folder** in one of these ways:

- Use `Pin to …` or `Add to …` in its menu. It goes to the end of your pins.
- Drag it to the list: from the files, another tab or side, the start page, or from Windows Explorer, the
  Finder or a file manager of Linux. A line shows where it will be. Several folders stay in their order.
  With nothing pinned yet, drop it where it says `Drag a folder here`. The Mac App Store version does not
  say that, because a folder of your Mac has to be added there first (the table below says where). A folder
  of a cloud can be dropped in the same place.

**Between or on?** Between two pins, or on the upper or lower edge of one, the label says `Pin to Quick
access` (or `Add to Favorites` ...) and nothing is copied. On the middle of a row it says `Copy to` or
`Move to` with the name of that folder, and the files go into it. Files cannot be pinned, only folders.
If your hand slips off the edge while you let go, the folder is still pinned and nothing is copied.

**Folders for your clouds.** With many clouds, sort them into folders and subfolders, such as `Work` with
`Clients` in it. In the menu of a cloud choose `Move to folder` → `New folder…`, or pick a folder you have. You
can also drag a cloud onto a folder, or right-click the heading of your clouds and choose `New folder…`. Click a
folder to fold it. Its own menu has `Rename…`, `New folder inside…`, `Move to folder` and `Remove the folder`;
removing it never removes a cloud, they only move one level up. All of this is only about the list: nothing
changes in your clouds. The folders come along when you [export your remotes](config-and-devices.md#folders-for-your-clouds)
to another device. A television shows the clouds without their folders.

**From Explorer** (on a Windows computer) is a group of its own below your pins, in every style. It shows
the Quick access of Windows Explorer, and the folders that OneDrive, Proton Drive, iCloud Drive and similar
programs keep on your computer, in the same order as Explorer. Airclone only shows this list: pin or remove
something in Explorer, and it changes here when you come back to the Airclone window. Click the heading to fold
the group. To hide it, right-click the heading, or one of its folders, and choose `Hide "From
Explorer"`. The menu of every other heading brings it back, and so does **Settings → Appearance → Show "From
Explorer" in the side bar**. These are ordinary folders on your computer. To keep one in Airclone's own
`Quick access` too, choose `Pin to Quick access` in its menu.

On a Mac the group is called **From Finder** and has the folders of iCloud Drive, OneDrive, Google Drive and
similar programs. macOS does not let other apps read Finder's own favorites, so those are not in it. The Mac App
Store version does not have the group. On Linux it is **From the file manager**: the bookmarks of Files, Nemo
and Thunar, and the places you added to Dolphin. Linux Style shows them below its bookmarks, without a heading.

**Move a pin** by dragging it to another spot. Or use `Move up` and `Move down` in its menu, or
`Alt+Shift+↑` and `Alt+Shift+↓` while it has the keyboard. With a finger, hold it and then drag; on a phone
and a television use the menu. `Esc` calls a drag off. Your clouds can be moved in the same way within their group. Disks stay as
the system has them.

**Move a whole group**, for example your pins below your clouds: drag its heading, or choose `Move the
group …` in the menu of one of its places. Linux Style has no headings, so there it is only the menu.
`Reset the order` puts groups and clouds back; your pins stay as they are. The page or place on top (Home,
All locations) does not move.

Airclone keeps this order on this device, and it is the same in every style. A pinned folder that is not
there any more stays in the list until you remove it. In a browser you can drag folders of your clouds,
but not of the computer in front of you. The Mac App Store version cannot pin a folder of your Mac by
dropping it, because macOS gives it no lasting permission that way. Add it with this instead:

| Style | Where |
| --- | --- |
| Windows | `New`, then `Add a folder to the navigation pane…` |
| macOS | `Add a folder…` in the side bar, under `Favorites` |
| Linux | the main menu, then `Add a folder to the sidebar…` |
| Airclone | the `+` beside `LOCATIONS` |

## Windows Style

Arranged like Windows Explorer. It is the one a new installation starts with, on every system.
[Getting started](getting-started.md#choosing-how-airclone-looks) says how to change it.

- **Tabs** run along the top of the window, one row for everything. A tab shows one folder, or two with
  [`Split`](#two-folders-at-once-split), the button beside `+`. Drag tabs to reorder them; `Ctrl+Shift+T` brings back a closed one.
  On Windows they stand in the title bar, and the empty part beside them moves the window. **Settings →
  Appearance → Use the Windows title bar** puts them below an ordinary one. In a narrow or very low
  window, and with a Windows contrast theme, the title bar is always the ordinary one.
  **Settings → Appearance → Continue where I left off** opens the folders and split tabs of last
  time again. It is on for phones and tablets and off on a computer until you turn it on; switched off,
  Airclone keeps no list of them.
- **The address row** has back, forward, up, refresh, the path and the search box. Above the top folder
  of a remote is **This PC**, a page with your folders, disks and remotes, and it is a step like any
  other: Back returns from it. The page has the name of the device you are on: **This Mac**, **This computer** on
  Linux, **This phone**, **This tablet**, **This TV**, **This iPhone**, **This iPad**, and **Host computer** in a
  browser. Typed into the address, each of these names and `This PC` leads there on every device. A folder at the top of a remote that really is called
  `This PC` opens with `work:This PC`, and by its name alone while you are in that remote and Airclone has just listed it. While a folder loads, refresh becomes a stop button, and `Esc` stops it too.
  A path copied in Windows can be pasted with its quotes, and `~` is your own folder.
- **The command bar** has `New`, the clipboard, `Rename`, `Share`, `Delete`, `Sort`, `View` and
  `Transfer`. While the tab is split it also has `Copy to` and `Move to` with the name of the other folder.
  Everything without a button is under `More` (`...`), and a button that cannot be used says why when you
  point at it.
- **Console**, left of `Details`, opens [the command console](console.md) below the files.
- **Transfers** is a button of its own at the right, beside `Console`. It shows how far your transfers are
  and what failed. When you start one, its list opens by itself, without taking the keyboard; a click on
  the files closes it. The check box `Open this when a transfer starts` in that list turns this off, and so
  does **Settings → Transfers**. `Show all` in the list opens the full transfers panel.
- **The navigation pane** on the left has your pinned folders under `Quick access`, This PC and your
  remotes. A folder is listed only when you open or expand it. Drag its edge to resize it.
  `From Explorer` and This PC start closed. What you open or close there, down to the last folder, is the
  same the next time you start Airclone. Remotes that were open are listed again one after the other, and one that
  cannot be reached is closed until you open it.
- **Settings → Appearance → Show the open folder in the side bar** opens the navigation pane down to the
  folder you are in, wherever you go. It is off until you turn it on. What you opened there yourself stays
  open.
  [What is in it and in which order](#pinned-folders-and-the-order-of-the-side-bar) is up to you.
- **The preview pane** on the right shows the selected file itself: `Alt+P`, or **View → Show → Preview
  pane**. It takes the place of Details, needs a window at least 960 pixels wide, and is not there on a
  phone or a television. A file from a remote that is over 10 MB, or any file from one while you are on
  mobile data, is only downloaded after you press **Show preview**. Sound and video wait for **Play**.
- **The status bar** counts items and what is selected, and has the bandwidth limit and two views.
- **In a smaller window**, under 960 pixels wide, the navigation pane opens over the files from the
  button before Back. Details stand beside the files down to 600 pixels, and below that they come up from the
  bottom. The two sides of a split stand one above the other when there is no room for them side by side. In a very low window all the
  bars share one row, and the tabs are under the button with their number.
- **On a tablet** everything to press is larger. A long press on a file starts picking files: each then
  has a circle, a tap picks one more or lets it go, and Back or `...` → `Select none` ends it. The menu
  is under the `⋮` button of each file and place. With a mouse attached the tablet becomes a desktop
  window, and the mouse can drag files inside Airclone. The first touch brings the larger sizes back.

What works differently from the Airclone design:

- A click selects only that item. `Ctrl` adds or removes one, `Shift` selects a range, and dragging from
  an empty spot draws a box.
- `Backspace` goes **back**; `Alt+↑` goes up. The mouse's back and forward buttons work.
- `Ctrl+Tab` and `Ctrl+1` to `Ctrl+9` switch tabs. `F4` edits the address and `F3` searches.
- `Ctrl+Shift+1` to `Ctrl+Shift+8` choose the view, `Ctrl+D` deletes as `Delete` does, `Shift+Delete` deletes for good,
  `Ctrl+E` searches and `Ctrl+R` refreshes.
- On a Mac, an iPad and in a browser on a Mac, `Cmd` takes the place of `Ctrl`, and `Ctrl` keeps working.
  `Cmd+Backspace` deletes and `Cmd+D` does nothing. Tabs stay on `Ctrl+Tab`, and the views of
  `Ctrl+Shift+3` to `6` keep `Ctrl`, because a Mac takes pictures of the screen with `Cmd`. While
  dragging, `Option` copies and `Cmd` moves. In a browser, menus and `F1` leave out the keys the browser keeps for itself,
  such as `Ctrl+T`.
- **Open** comes first in the menu of a file. A file on this computer opens in its own app, and `Preview`
  is the row below. A file on a remote opens in the preview.
- **Sorting by `Date modified` or `Size`** starts with the newest or the largest. A second click on the
  title turns it round.
- **Right-click on a column title** fits that column or all of them to what is in them, and shows or hides
  `Date modified`, `Type` and `Size`. This and the widths are remembered, the same for every folder.
- **View → Show** has `Compact view` and `Item check boxes` for a mouse, and `File name extensions` and
  `Hidden items`. Without those, hidden files and folders are in no list, navigation pane or address
  menu, and the status bar counts them. **Sort → Group by** puts the rows of `Details` and `Content` in groups.
- Dates are written the way your system does: as the region settings of Windows say, elsewhere as is
  usual in your language.
- Typing a name on This PC goes to that place. Files can be dropped on a folder in the address, too.
- `Ctrl+K` finds every command of the menus, by the same name.
- In a split tab, two folders of the same name also say which remote they are on.
- `F6` goes to the next part of the window (tabs, address, commands, navigation pane, files, status bar)
  and `Shift+F6` to the one before.
- What you paste, drop or make is selected when it arrives. After a delete the next item is selected, and
  after going back or up the folder you came from.
- When Quick Look closes, the file you went on to in it is the selected one.
- `F2` edits the name in place.
- There are four more ways to look at files: `List`, `Tiles`, `Content` and sorting by `Type`. The view is
  remembered per remote, separately from the Airclone design's.
- Dragging files to another folder **on the same remote moves them** when the remote can do that itself.
  A label beside the pointer says `Move to` or `Copy to` before you let go; hold `Ctrl` to copy or
  `Shift` to move. Between two folders of this computer it moves when both are surely on one disk, also
  onto the navigation pane or This PC. Everywhere else it copies.

`Delete` works as everywhere in Airclone: to the bin on a disk of this computer, otherwise for good, after a
question.

## macOS Style

A side bar, round buttons, and folders side by side in columns. You can have it in every version but the one for
iPhone and iPad, in the Mac App Store version since 1.3.0. Keys are written for a Mac here; elsewhere `Ctrl` takes
the place of `Cmd`.

- **`Enter` renames** the selected file. To open it, double-click or press `Cmd+↓`. If you would rather
  have `Enter` open files, turn on **Enter opens** in **Settings → Appearance**; `F2` renames then.
- **Four views** are in the toolbar: icons, list, columns and gallery (`Cmd+1` to `Cmd+4`). In the **column view** a
  folder you click opens in a new column to the right, so you see where you are and what is beside it.
- **Quick Look:** the space bar shows the selected file, and the arrow keys go on to the next one.
- **The side bar** has your favorites, clouds and disks, in
  [the order you like](#pinned-folders-and-the-order-of-the-side-bar). In a window under 960 pixels wide it opens over the files.
- **The path bar** at the bottom shows the folders above the one you are in. Click one to go there.
- **`Cmd+I`** opens Get Info, and **`Cmd+Shift+G`** asks for a folder to go to. There `~` is your own folder.
- **Hidden files**, whose names start with a dot, are shown paler. `Cmd+Shift+.` or **View → Show Hidden Files** hides
  them and brings them back. While they are hidden the status bar says how many there are, and nothing you do to
  all files touches them. Only a folder you copy, move or delete still takes everything that is in it.
- **`Cmd+↑`** goes to the folder around this one. From Documents, Downloads and other places in your own folder that is your
  own folder, and from there the page with all places.
- **The `...` button** has every command, sorted like the menu bar of a Mac: File, Edit, View, Go and Window.
- **On a Mac `Cmd+Backspace` deletes**; elsewhere `Delete` does. As in the Finder there is no cut on a Mac: copy, then
  `Cmd+Option+V` moves the files here.
- **`Split`** is in the toolbar, beside the views. Each side has a path bar of its own under its files.
- **In the Mac App Store version** your own folders are in the side bar and on the start page once you have added them
  with **Add a folder…**. macOS lets that version open only those, so **Go to Folder** goes there and to your clouds.
  When macOS stops letting Airclone read one, the folder says so and has **Add the folder again…**.
  What else it cannot do is in [What works on each platform](platforms.md#why-some-features-are-missing).
- **On a phone** one page is shown at a time, with **Browse**, **Recents** and **Transfers** at the bottom. Hold a file
  for its menu, or use **Select** to pick several.

## Linux Style

Arranged like Nautilus, the Files app of GNOME. You can have it on every system.

- **One bar at the top** has back and forward, the path, search and the view. Press `Ctrl+L` to type a path.
- **Just start typing** to search the open folder.
- **Two views:** a list (`Ctrl+1`) and icons (`Ctrl+2`). `Ctrl` with `+` and `-` makes them larger and smaller.
- **All locations** lists your disks and clouds, and the side bar has your bookmarks. `Ctrl+D` adds the open
  folder to them, and so does [dropping one there](#pinned-folders-and-the-order-of-the-side-bar). It does
  not delete anything.
- **`Split`** is in the header, and in a small window in the bar at the bottom. In the menu of a folder
  `Open on the other side` is under `Open`.
- **Transfers** is at the bottom of the side bar while it is shown, otherwise in the top bar.
- **Hidden files** are shown or not with `Ctrl+H`; on a Mac use the menu. The three styles share this choice.
- **In a small window and on a phone** the path is at the top and the buttons are at the bottom. Hold a file to
  begin a selection, or choose **Select items** in the menu.

## Where next

- [Moving files around](transferring.md) — copy, move, sync, and what the confirmations protect you
  from
- [Backing up a folder](backup.md)
- [Scheduling](scheduling.md) — and which platforms can run a task while Airclone is closed
- [Mounting and sharing](mount-and-share.md) — desktop only
- [The command console](console.md)
- [Config and moving between devices](config-and-devices.md)
- [Troubleshooting](troubleshooting.md)
