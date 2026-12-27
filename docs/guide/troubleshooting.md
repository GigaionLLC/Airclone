# When something goes wrong

This page maps symptoms to causes. Most of the entries are not bugs: they are
Airclone refusing to do something, or a platform limit it cannot argue with. In
each case the page says what actually happened and what to do next.

One thing to know before anything else. **Airclone does not report problems to
anyone.** There is no crash reporting, no analytics, no background upload. If
something fails, the evidence is on your device and stays there until you choose
to hand it over. The place it lives is described in the next section.

---

## Start here: the Problem report

Airclone keeps a local record of failures. Open it at:

- **Desktop (Windows, macOS, Linux):** the `Settings` button at the right of the
  top bar → scroll to the **Diagnostics** group → **Problem report**. Settings is
  a dialog here.
- **Phone and Android TV:** the **Settings** tab → scroll to **Diagnostics** →
  **Problem report**. Settings is a tab, not a dialog, but the contents are the
  same.

The section shows `Nothing recorded this session.`, `4 notices, no problems.`,
or a count such as `12 events recorded, 1 fatal, 3 errors.` Expand it to read
the entries, or use the buttons:

| Button | Platform | What it does |
|---|---|---|
| `Copy report` | all | Puts the report on the clipboard: everything, unless it is too long to paste into a GitHub issue (see below) |
| `▾` next to it | all | Copy only part: `Copy everything`, `Copy errors and fatal only`, `Copy fatal only` |
| `Save report…` | Windows, macOS, Linux | Asks where to save `airclone-diagnostics.txt` |
| `Share report` | Android, iOS | Hands the same file to the system share sheet |
| `Clear` | all | Empties the record |

What the report contains: a short header (app version, platform and OS build,
how the app was installed, which package it is, engine version and engine mode,
and how many entries of each level), then the recorded events oldest first.

Each event has one of four levels:

| Level | Means | Report it? |
|---|---|---|
| `FATAL` | Something stopped working: the engine crashed, or a screen failed to draw | Yes |
| `ERROR` | Something you asked for failed | Yes, if you didn't expect it |
| `WARN` | A problem that may matter, or something degraded | Only alongside an error |
| `NOTICE` | Expected, and not a bug by itself | No |

The commonest notice on Android is `Android closed the engine to save memory
while Airclone was in the background. This is normal and not a bug.` Android
stops background processes when it needs memory. Airclone then shows
`Android closed the engine while Airclone was in the background. Start it again
to continue.` Starting it again is all it needs.

Copying is built so you never have to choose. `Copy report` copies everything
when it fits in a GitHub issue. When it doesn't, it leaves out what helps least
first (notices, then warnings, then the oldest entries), never an error to make
room for a notice. The report's `Included:` line and the message under the
buttons both say exactly what was left out. `Save report…` and `Share report`
always hold everything.

The package line matters more than it looks. One platform ships several, and they
fail in different ways: on Linux the AppImage, the tar.gz, the Flatpak from a
release and the Flatpak from Flathub all download from the same page, and only
the Flatpaks need a permission to mount. So the header names the package —
`AppImage`, `Flatpak (Flathub)`, `Flatpak (release bundle)`, `Snap`, `tar.gz`,
`MSIX package`, `installer`, `portable zip`, `app bundle` — with the processor
architecture. On a phone, tablet or TV it names that instead, with the window
size, and says when a tablet is narrow enough to be showing the phone layout. No
device name, model or serial: knowing it is a tablet is useful, knowing whose is
not.

What it does not contain: secrets. Passwords, tokens, `Authorization` headers,
credentials embedded in a URL, email addresses and your home-directory name are
stripped **as each event is recorded**, not when you export it — so no copy or
save path can leak by forgetting. The report says so itself, and still asks you
to skim it before sharing. That request is worth honouring: redaction is a
filter, not a proof.

Two limits to expect:

- The record is **held in memory only** and is capped at 300 events. It starts
  empty every time Airclone launches, so capture it while the problem is fresh.
  Closing the app loses it.
- It records failures, not everything. A transfer that succeeded leaves no
  entry; the `Recent activity` tab of the transfers dock is where past runs show
  up on the desktop, and the phone's `Transfers` tab has a `Recent` segment.

---

## Your settings came back from a copy, or Airclone started with default settings

On Windows and Linux your settings, scheduled tasks and favorites are in one file. A power cut or a full
disk can damage it, so Airclone keeps a copy of the last good one beside it, `shared_preferences-last-good.json`,
and renews that a few seconds after a change. Remotes are in rclone's own config and are not affected.

- **Your settings are back from a copy.** The file was damaged, and Airclone goes on with the copy. The
  message says from when it is; only what you changed after that is missing. If you have scheduled tasks,
  they are paused: one that you changed or deleted after that may be back as it was. Look through
  `Saved tasks`, then press `Resume` above the list. If Airclone was started in the tray, its window opens
  to tell you.
- **Your settings file is damaged.** The copy could not be put in place, usually because the disk is
  full. Make room, quit Airclone and start it again. Do not delete the copy.
- **Airclone started with default settings.** There was no good copy either. Set up your scheduled tasks and
  favorites again; if you had chosen another config file than rclone's usual one, choose it again in
  Settings.
- **Your settings could not be opened.** Nothing is damaged: another program was using the file. Airclone
  left it alone, and what you change in Settings during that run is not kept. Quit Airclone and start
  it again.

A damaged file is never thrown away. It is kept in the same folder, with `-damaged-` and the date in its
name; the message shows where. The copy and the damaged file hold what your settings hold, which can be
a password in the engine flags, so do not send them to anybody. To start afresh on purpose, quit
Airclone and remove both the settings file and the copy. On Windows both go with the rest when you let the
uninstaller remove Airclone's own settings.

An Airclone older than 1.3.0 does not know the copy: if it is the one that finds the file damaged, it starts
with default settings. The next start of a newer one keeps the copy from before under another name, with its
date, and tells you where it is, unless you had already closed the older one's message about the damaged
file: then the copy is renewed as always. To go back to it, quit Airclone and put it in the place of
`shared_preferences.json`, in the same folder.

Scheduled runs with the app closed, and `--webui`, do not start while the file is damaged or cannot be opened.
They say why, name the copy if there is one, and leave everything as it is. Open Airclone once, or put
the copy in the place of the damaged file yourself. A task that you changed or deleted after the copy was
made is in it as it was, and nothing pauses it when you do that by hand.

On macOS, iPhone, iPad, Android and in a browser the system looks after the settings. Airclone starts
there too, but if the system throws damaged settings away it cannot keep a copy or tell you.

---

## A scheduled task did not run

Scheduling behaves genuinely differently per platform, and most "it did not run"
reports are one of the rows below rather than a fault.

| Platform | What Airclone promises |
|---|---|
| Windows | Scheduled tasks run while Airclone is open. Where "Also run while Airclone is closed" is ticked, they run in the background, even with Airclone closed. |
| Android | Scheduled tasks run while Airclone is open. Where "Also run while Airclone is closed" is ticked, they run in the background, even with Airclone closed. |
| macOS | Scheduled tasks run while Airclone is open. A run missed while it was closed starts once on next launch. |
| Linux | Scheduled tasks run while Airclone is open. A run missed while it was closed starts once on next launch. |
| iOS | Scheduled tasks run while Airclone is open. Where "Also run while Airclone is closed" is ticked, iOS also runs them in the background when it allows, usually while charging on Wi-Fi. A run iOS does not get to starts once on next launch. |

Settings → **Automation** prints the line for the device you are holding. Work
through the checks below in order.

### 1. Was Airclone closed, on a platform that needs it open?

On **macOS and Linux** nothing fires with the app closed. A missed slot is
caught up once on the next launch — once, not once per missed slot. On **iOS**
the system decides when a closed app may run, usually while charging on Wi-Fi; a
run it did not get to starts once on the next launch. `Run` in the `Saved tasks`
dialog starts one at once.

### 2. Is `Also run while Airclone is closed` ticked?

This checkbox only exists on **Windows, Android, iPhone and iPad**, the platforms with
background execution. Without it, even those run the task only while the app
is open. Find it in the schedule editor: Settings → Automation → `Saved tasks` →
a task's `Edit…` → the schedule section.

The `Back up a folder` wizard ticks it by default.

### 3. Is scheduling paused?

If a scheduled one-way `Sync` aborts because it would have deleted more files
than its cap, Airclone stops **every** scheduled task, not just that one, and
stays stopped across restarts. You will see a red band headed **`Scheduling is
paused`** in the `Saved tasks` dialog and in Settings → Automation, naming the
task, the time, and rclone's own words for the failure. A `Resume` button sits
beside it.

This is deliberate and there is no auto-resume and no timeout. The causes of an
unexpectedly large deletion are environmental — a drive that is not mounted, an
expired token, a folder renamed at the source — and those causes are rarely
confined to the one task that noticed. The pause exists so that a person looks
before anything else runs. Check that the source is where you expect it, then
press `Resume`.

A repeating one-way `Sync` that has no cap of its own gets one when it runs:
**100 files**.

### 4. Did the run refuse itself?

Open `Saved tasks` and look at the task's history. A scheduled one-way `Sync`
whose source is empty **or cannot be read** is refused before it starts, and the
refusal is recorded as:

```
Refused to run: the source is empty or could not be read, and a Sync would have
deleted the destination to match it.
```

Unreadable counts as unsafe on purpose. A person watching a preview can be told
"could not read that" and decide; a timer at 3am cannot. This applies only to
`Sync`. Backups are copy-only, so an empty source is a harmless no-op and they
are exempt.

### 5. Was the engine locked or down at the time?

The scheduler cannot run anything without the engine. When a task came due while
the engine was unavailable, the `Saved tasks` dialog shows:

> A scheduled task was due while the engine was locked — unlock to let it run.

That usually means an encrypted rclone config waiting for its password. See
[A transfer will not start](#a-transfer-will-not-start) below.

For a **background** run on an encrypted config there is no one to type the
password, so Airclone blocks you from enabling `Also run while Airclone is
closed` and says:

> This config is encrypted and no password is stored, so a background run could
> never unlock it. Enable "Remember config password" in Settings first.

That setting is in Settings → **Security**.

### 6. It ran, but late

Two mechanisms exist, and which one a schedule gets is decided by whether it
names a wall-clock time.

- **Windows, `Daily` or `Weekly`:** its own Task Scheduler entry, firing at the
  time you chose.
- **Windows, `Interval`:** one shared job, named `Run due tasks`, that wakes
  every 15 minutes and runs whatever is due. So an interval task can start up to
  fifteen minutes late. There is no setting for how often that job wakes.
- **Android, every schedule:** Android has exactly one periodic worker, so even
  a "daily at 09:00" task is served by the shared wake and will not fire at
  09:00 on the nose. Android's own floor is 15 minutes. The app's wording:
  "Android wakes Airclone about every 15 minutes and runs this when it is due,
  so it can start late — and later still if the device is asleep, on battery
  saver, or off Wi-Fi."

On Android, Settings → Automation → **Background on this phone** (or **tablet**, or **TV**) also has two
switches that will hold a run back if they are on: `Only on Wi-Fi` ("Never on
mobile data.") and `Only while charging`. The status line under them reports
what Android currently thinks — `Registered with Android · next wake …` or
`Not registered with Android`, plus the outcome of the last background wake
(`ok`, `a task failed`, or `could not start`). There is also
`Run due tasks in background now`, which queues a real background wake so you
can test the path rather than guess at it.

### 7. Where to look on Windows

Airclone's entries live in the **`Airclone` folder** in Task Scheduler, or in
**`Airclone Store`** for the Microsoft Store version. Only the
shared interval job carries a readable name there — **`Run due tasks`**. An
exact-time task is registered under a generated identifier, so do not expect to
find your task's friendly name in that list.

No entry at all? Entries of the Store and the portable version have an end date. If
Airclone could not run for five months or longer, because the PC was off, you did not sign
in, or the drive with the portable version was not connected, they can run out. Open
Airclone once and it puts them back:
[why they have one](scheduling.md#what-happens-to-these-entries-when-you-remove-airclone).

More on all of this in [scheduling](scheduling.md) and [backup](backup.md).

---

## Thumbnails are missing, blank or out of date

Thumbnail tiles fetch when they scroll into view, and a single fetch can fail
transiently — a cold backend, an engine restarting under you. A tile retries on
its own, four attempts with a growing gap, before giving up and showing the file
kind icon. So the first thing worth doing is waiting a moment. A remote that sends
nothing at all for 20 seconds is not tried again until you refresh the folder.

After that there are three different actions, and picking the wrong one wastes
time. In Windows Style they are under `View` → `Thumbnails` and called
`Load missing thumbnails`, `Load all in this folder` and `Make thumbnails again`.

| Action | Desktop location | Phone location | What it does |
|---|---|---|---|
| `Reload thumbnails` | pane `View` menu | `⋯` → `ADVANCED` | Re-attempts only the tiles that never loaded. Cached ones stay instant. |
| `Load all in this folder` | pane `View` menu | `⋯` → `ADVANCED` | Asks first, then loads every image and video in the current listing, not just the ones on screen, so scrolling is instant afterwards. |
| `Rebuild (clear cache)` — on the phone, `Rebuild thumbnails (clear cache)` | pane `View` menu | `⋯` → `ADVANCED` | Re-fetches every tile, ignoring and overwriting the cache. |

Use **Reload** when some tiles are stuck as placeholders. Use **Rebuild** when a
thumbnail is *wrong* — showing the previous contents of a replaced file, or a
folder picture that does not include images you just added. Rebuild is the expensive one; it re-downloads.

Other reasons a thumbnail may never appear:

- **Thumbnails are off for that place, or everywhere.** Each remote has its own
  choice and so has this computer: the `View` menu, or `Thumbnails` in the
  phone's `⋯` sheet. Settings → **Thumbnails and previews** has a switch that
  turns them off for all places, and the menu says so when it is on.
- **The picture is over 10 MB, or you are on mobile data.** Neither is
  downloaded from a remote unasked. Right-click → `Show thumbnail` makes one
  anyway; `Save mobile data` is in Settings → **Thumbnails and previews**.
- **It is a folder on a remote.** Folders show a picture on this computer only,
  unless `Pictures on folders` in the same place says `Everywhere`.
- **This device cannot decode the picture.** SVG and camera raw files never
  get one from a remote. HEIC, AVIF and TIFF depend on the system; Windows needs Microsoft's
  HEIF and AV1 extensions for the first two.
- **The file is an online-only cloud placeholder.** On Windows and macOS a file
  inside a OneDrive, iCloud, Proton Drive, Dropbox or Google Drive sync folder
  can be a placeholder whose contents are not on the disk. Reading it would make
  the OS download the whole file. Airclone deliberately skips those and shows
  the file kind icon instead. A multi-gigabyte surprise download is the thing
  being avoided; one missing thumbnail is the price.
- **The file is too large, or is a video that will not decode a frame.** A
  captured frame that comes back as one flat shade — the black leader many
  videos open on — is treated as a failure rather than cached, because a cached
  black square looks permanently broken. A video that took too long to give a
  frame is not tried again for the rest of the session either.
- **It is a disc rip or a broadcast recording.** `.vob`, `.m2ts`, `.mts`,
  `.m2t` and `.asf` files play, but always show the film icon: finding a frame in them over a cloud remote takes too long.
- **`Keep in memory only` is on.** In Settings → **Thumbnails and previews**. With it on, nothing is written to disk, so every thumbnail is
  regenerated each session by design.
- **You changed the rclone config password.** Cached previews are encrypted at
  rest and bound to that password. Blobs that no longer decrypt are simply
  regenerated, with no error — the first visit to a folder is slow again.

The same place shows how much is on disk and has a `Clear` button. The oldest
thumbnails go by themselves at 1 GB, or 250 MB on phones and televisions.

---

## Everything is too small (or too big), for example on a 4K Linux screen

Airclone follows your display's scaling. On some Linux desktops, notably Wayland compositors set to a
fractional or automatic scale, that reaches the app as 100% and everything is drawn tiny on a 4K
panel.

Set **Settings → Appearance → Interface size** (for example 200%), or start it with
`AIRCLONE_SCALE=2`. This works natively under Wayland and leaves the mouse pointer alone, unlike the
XWayland workaround `GDK_BACKEND=x11 GDK_SCALE=2`, which also enlarges the cursor. See
[Making everything bigger or smaller](getting-started.md#making-everything-bigger-or-smaller).

---

## A cloud stopped working: token, `invalid_grant` or 401

A cloud you signed in to (Google Drive, OneDrive, Dropbox, Box…) stops opening with an error that
mentions a token, `invalid_grant`, *expired or revoked*, or *401 Unauthorized*. The provider no
longer accepts the saved sign-in: you changed your password, removed Airclone's access, or it
expired.

Press **Sign in again**. It is on the error itself, on a failed **Test connection**, and in the
remote's **⋯** menu. It replaces only the sign-in and keeps every other setting. You do not need to
delete and re-add the remote. See [Signing in again](getting-started.md#signing-in-again).

A remote with a user name and password (SFTP, WebDAV, FTP…) says *did not accept the user name or
password* instead. Correct them with **Edit remote…** under the message, and the folder is
listed again. Where there is no such button, use **Edit** in the menu of the remote, then press **Try again**.

---

## iCloud asks to sign in again

iCloud Drive and iCloud Photos keep a sign-in from Apple that can end: Apple stops accepting it,
the trust token expires, or the saved password changes. Airclone then says `trust token expired,
please reauth`, shows a `421` with `Invalid global session`, or reports `Missing
X-APPLE-WEBAUTH-TOKEN`. Those errors carry a **Sign in again** button.

Press **Sign in again** — on the message in the folder, in a failed **Test connection**, or in the
remote's menu (on a phone, the **⋯** sheet). iCloud has no browser sign-in: Apple sends a
verification code to the Apple devices signed in to your Apple Account. Type that code on the
**Enter the verification code** screen.

- **No Apple device?** Type `sms` instead of a code, choose one of your trusted phone numbers, and
  type the code from the text message. A blank or wrong code keeps the same screen so you can try
  again.
- **Apple asks for the password.** If Apple no longer accepts the saved password, Airclone asks for
  your Apple Account password and lets you type it in before it sends the code.
- **Only the sign-in changes.** Your folders, name and other settings stay as they are. Closing the
  dialog leaves the saved remote in place.
- **Apple says the sign-in was refused.** Apple can refuse a correct Apple ID and password too.
  Check the Apple ID and the normal password of your Apple Account — a password made for a single
  app does not work. Web access to iCloud has to be on (below). After several tries, wait a day
  before trying again, because Apple may refuse for a while. Airclone trims the spaces around the
  Apple ID and lower-cases an e-mail Apple ID automatically; a phone number only loses surrounding
  spaces.

**Web access to iCloud must be on.** Apple requires iCloud data access on the web for rclone's
iCloud sign-in, and turning it off blocks it. On iPhone or iPad with iOS or iPadOS 26.4 or later:
open **Settings**, tap your name, tap **iCloud**, tap **iCloud.com**, and turn on **Allow Data
Access**. On earlier versions: **Settings → [your name] → iCloud → Access iCloud Data on the Web**.
On a Mac the same switches are under **System Settings → [your name] → iCloud** (**Data Access on
iCloud.com** on macOS 26.4 or later, otherwise **Access iCloud Data on the Web**). If **Advanced
Data Protection** is on, it turns web access off automatically; turn it back on there and approve
the request from a trusted device. Apple's page for these switches is
[Manage web access to your iCloud data](https://support.apple.com/en-us/102630).

---

## Google Drive or Google Photos is slow, or says there are too many requests

From April 1, 2027, Google limits the sign-in that every app with rclone shares. A sign-in of your own is
not affected: [Google Drive and Google Photos: your own sign-in](google-drive.md) says why this happens
and how to change over.

## A crypt folder says it is empty, or is missing files

This one is worth understanding, because rclone reports success while doing it.

A `crypt` remote stores file and folder names encrypted. If the password or the
salt (rclone's "second password") does not match the data that remote wraps,
rclone cannot decrypt the names — so it **skips those entries, logs a notice,
and returns the rest with an HTTP 200**. Nothing in the response says anything
was withheld. Six folders come back as an empty list, and a file manager that
trusts the answer confidently renders "Empty folder" over a full one.

Airclone watches the engine's log for those notices and counts them across each
listing, so it can tell you instead. You will see one of two things:

- If **nothing** came back, the pane shows a padlock, `N items hidden`, and:
  "rclone could not decrypt their names, so it returned none of them. This
  folder is not empty — the crypt remote's password or salt probably does not
  match the data it wraps."
- If **some** entries came back, a strip above the listing says
  `N items hidden here: rclone could not decrypt the names. The crypt remote's
  password or salt may not match this data.`

What this means in practice:

- **Your files are still there.** Nothing has been deleted. The remote cannot
  read the names, that is all.
- The usual cause is a **wrong or extra second password**. A crypt remote
  created with a salt and later recreated without one (or the other way round)
  produces exactly this. Check the remote's configuration: select it in the
  `CLOUD` section, open its actions menu and choose `Edit remote…`.
- `Test connection` on the same menu will report the remote as reachable. That
  is not a contradiction — reachability and decryptability are different
  questions.

One limit to be aware of: Airclone can only attribute the hidden entries when
the pane's own remote is of type `crypt`. A crypt reached *through* an alias or
a union remote will not raise either message, and such a folder can still appear
plainly empty.

---

## A local folder is in Explorer or Finder but not in Airclone

Fixed in **v0.13.2**. If you are on an older build, this is why.

rclone treats a *reparse point* as a symlink and skips it when listing the folder
that contains it. On Windows that is not an exotic case: `OneDrive` and
`iCloudDrive` are reparse points, and OneDrive's Known Folder Move turns
`Desktop`, `Documents`, `Pictures` and `Music` into them as well. Any of those
could be missing from a listing with no error and nothing to click. The same
applies to a symlinked folder on macOS and Linux.

Airclone now follows them when listing a local folder, so they appear where you
expect. Nothing else about them changed: they behaved normally once you were
inside one, and they still do.

Two things this is **not**, if a folder is still missing after updating:

- **A hidden file setting**, if you use the Airclone design from before: it has none and shows what the
  engine reports. The three styles do have one, and say how many files are not shown. In Windows Style it is
  **View → Show → Hidden items**, in macOS Style **View → Show Hidden Files** or `Cmd+Shift+.`
  (`Ctrl+Shift+.` on Windows and Linux), and in Linux Style **Show hidden files** in the menu of the view
  button, or `Ctrl+H`.
- **A permission problem.** The legacy compatibility junctions in your home
  folder (`Application Data`, `Cookies`, `My Documents` and friends) are now
  visible too, and Windows genuinely refuses to open them. They are a quirk of
  the operating system, not a fault in the app.

---

## Files copied to "This device" in the Mac App Store version

Before 1.3.0 that version offered **This device** as a place to copy to. It is a folder of the app itself, not your
home folder, so 1.3.0 does not list it any more. The files are still there:

1. In the Finder, choose **Go → Go to Folder…** and enter `~/Library/Containers/com.gigaionllc.airclone/Data`.
2. Move your files where you want them. Leave the folders `Library` and `tmp` alone.

Do this before you remove Airclone, because its folder may be deleted with it.

## "object not found", or a file that is visibly there will not open

Almost always a stale listing. The file list you are looking at was fetched at
some point in the past; if the file has been moved, renamed or deleted since —
by another device, another app, or a transfer of your own — every action built
on that row asks the engine for a path that no longer exists.

Refresh the folder:

- **Desktop:** the `Refresh` button in the pane's address row, or press `F5`.
- **Phone:** pull down on the list, or `⋯` → `Refresh`.

Related messages you may see: the checksum dialog says
`File not found — it may have been moved or deleted.` for the same reason.

Airclone guards against its own version of this. Fast clicking used to let a
slow listing land after you had already navigated elsewhere, overwriting the new
folder's contents with the old one's; listings are now discarded if you have
moved on before they return. What it cannot know about is a change made
somewhere else. There is no live notification from a cloud remote, so a refresh
is the only way to find out.

---

## A playlist file will not play

A `.m3u8`, `.m3u` or `.mpd` is not media. It is a list that names other files by
a path relative to its own location, so a copy saved on its own has nothing to
play: the player asks for a neighbouring file that was never downloaded, and
reports a failure naming an address you have never seen.

To play the original, use **Tools -> Open network stream** and paste the address
you downloaded the playlist from. Airclone fetches it the way a browser does, so
the relative paths inside it resolve against the server they came from.

A playlist *will* play from a remote when everything it names is next to it -
a whole folder you downloaded together, or one you produced yourself.

---

## Subtitles do not show, or a video will not play

- **The subtitle says *can't be shown here*.** It is a picture subtitle (PGS
  from a Blu-ray, VobSub from a DVD), and the player only draws text subtitles
  so far. A film whose default subtitle is a picture starts with subtitles off.
  A text `.srt` for the same film, saved next to the video with the same name,
  is picked up automatically.
- **A subtitle file next to the video is not listed.** It must share the
  video's name (`Film.mkv` and `Film.srt`, or `Film.en.srt`), be `.srt`, `.ass`,
  `.ssa` or `.vtt`, and be under 2 MB. Files that are only online placeholders
  in a sync folder are skipped rather than downloaded.
- **The video will not play at all.** Use `Open in another app` on the error
  card. On a desktop where that remote is mounted, the other app opens it
  straight from the mounted drive. To see exactly which formats this device's
  player supports, open **Settings → Diagnostics →
  `Media capabilities`**, then `Copy` the list into a bug report.

---

## A transfer will not start

Work down this list; they are ordered by how often each one is the answer.

**The engine is not ready.** Airclone drives rclone; without it running, nothing
transfers. A transfer started before the engine is up appears in the transfers
list and immediately goes to `Failed` with the error `Engine not ready`. Look at
the desktop status bar, bottom left:

| Status bar says | Meaning |
|---|---|
| `engine ok · rclone <version>` | Running. |
| `engine error` | It failed; the work area shows why. |
| `engine not installed` | rclone was not found. |
| `engine starting…`, `setting up the engine…` | Still coming up. Wait. |
| `engine needs your password` | Your rclone config is encrypted. Type its password in the work area. |

While the engine is not ready, the work area (and the phone's `Files` tab) shows
a card instead of your files:

- **`Starting Airclone`** — a spinner. Nothing to do.
- **`Set up the rclone engine`** — "Airclone uses the rclone engine. Download it
  now — nothing else to install." with a `Download rclone engine` button. This
  should not appear any more: the engine ships inside the app. If it does, a file
  of the app is missing; the button repairs that.
- **`Engine error`** — with `Start again`. An engine that stops by itself is
  started again without asking; this card comes up when it stops a second time
  within a minute, or does not start. If the message says the installed rclone is
  older than the minimum Airclone supports, the button is `Download rclone
  engine`, which updates it. A [beta of rclone](getting-started.md#trying-a-beta-of-rclone)
  that does not start never gets here: Airclone goes back to the stable engine.
- **`Unlock your config`** — see the next item.

**Your rclone config is encrypted and locked.** The card reads `Unlock your
config`, with "Your rclone config is encrypted. Enter its password to unlock."
Type the password and press `Unlock`. After a wrong one the
card asks again: `Wrong password, try again`. The password is not
persisted unless you have turned on `Remember config password` in Settings →
Security. Nothing can browse, transfer, mount or serve while the config is
locked — the remotes are literally unreadable until it opens.

**The transfer queue is paused.** The transfers dock header has a pause control
whose tooltip is `Pause queue (queued transfers wait; running ones finish)`.
While it is on, new work sits at `Queued`. Note what it does *not* do: a
transfer already running is not interrupted or suspended. The pause is
session-only and is cleared by a restart, on purpose — a paused queue that
survived a restart would be a trap.

**A concurrency limit is holding it.** Settings → Transfers →
`Concurrent transfers`. The default is `Unlimited`, in which
case only what comes after the first 100 pasted or dropped items has to wait, and
the pause control has little visible effect. If you set a limit, the rest wait at `Queued` until a slot frees.

**A confirmation is waiting for you.** A real one-way `Sync` started from the
run-now dialog always raises a dialog headed **`Sync deletes destination
files`**, with `Cancel`, `Dry run first` and `Run sync`. Nothing is dispatched
until you answer. `Copy` and `Move` do not stop to ask. An ad-hoc
`Two-way sync` raises its own separate baseline confirmation, because a two-way
sync with no established baseline would otherwise run a destructive first pass.

**A bandwidth limit is throttling it to near nothing.** The top bar's
`Bandwidth limit` control shows `Unlimited` or a rate, and can also carry a
daily schedule. A transfer that looks stuck may simply be slow.

**On Android, storage access has not been granted.** A tappable banner reads
"Allow file access to browse this device's storage". Until it is granted,
local folders on the device will not list.

A failed transfer keeps a `Retry` button on its row in the transfers list, and
the row carries rclone's own error text. Retry re-runs it in the same row; if it
works the row reads `Done (retried)`, so the old failure is not left behind. More on running transfers in
[transferring](transferring.md).

---

## Mounting and sharing

Both are for computers only, and their buttons are in the desktop layout's top bar.

- **Mounting needs a filesystem driver.** On Windows, if WinFsp is not
  installed the mount panel shows: "Mounting on Windows needs WinFsp. Install it
  from winfsp.dev, then restart Airclone." No drive letters are offered until
  then. On Linux the panel asks for FUSE instead, for example
  `sudo apt install fuse3`.
- **Mounting on Linux did nothing before v0.13.6.** The mount panel offered
  only drive letters, which Linux does not use, so every mount was refused. It
  now asks for a folder. Update if you are on an earlier version.
- **The Flatpak mounts only with an extra permission** you grant yourself. The
  mount panel explains it and shows the command; see
  [mount-and-share](mount-and-share.md#mounting-from-the-flatpak-needs-one-permission).
- **The Mac App Store build cannot mount or serve at all.** FUSE is impossible
  under the App Sandbox, so those buttons are hidden rather than offered and
  failed. The direct-download macOS build can serve; mounting there has not been
  tested end to end.
- **Closing Airclone with mounts live** raises a confirmation first, then
  unmounts before stopping the engine. That is there so a close cannot leave a
  drive letter that looks mounted but answers nothing.

Detail in [mount-and-share](mount-and-share.md).

---

## Alarming-looking messages in a Linux terminal at startup

Starting Airclone from a terminal on a machine with no sound card — a server, a
WSL install, a container — prints several ALSA lines and then:

```
** (com.gigaionllc.airclone:1234): CRITICAL **: Failed to create AudioController:
Failed to attach mixer to card: default
```

Nothing is wrong. That comes from the media plugin's volume control looking for a
mixer and finding no sound card. The plugin catches it, carries on without volume
control, and every other part of the app — transfers, mounting, the Web UI — is
unaffected. On a machine with working sound you will not see it.

`libEGL warning: DRI3 error` on WSL is the same kind of thing: it means graphics
are being drawn in software rather than by a GPU, which is slower and otherwise
fine.

## The AppImage closes at once: `No provider of eglGetPlatformDisplayEXT found`

This one is a real failure, fixed in v0.25.1. Up to v0.25.0, the AppImage always
used its own copy of the Wayland libraries, from the Ubuntu it is built on. A
distro with a newer graphics driver (Arch with Mesa 26.2, for example) needs its
own, newer copy, so the driver could not load and the app aborted:

```
No provider of eglGetPlatformDisplayEXT found.  Requires one of:
EGL_EXT_platform_base
```

From v0.25.1 the AppImage uses whichever copy is newer, yours or its own. On an
older version, use the tar.gz, or extract the AppImage and remove its copy:

```
./Airclone-x86_64.AppImage --appimage-extract
rm squashfs-root/usr/lib/libwayland-*
./squashfs-root/AppRun
```

## Nothing here matches

Two things worth trying before filing anything:

1. **`Test connection`** on the remote. Desktop: the actions menu on the
   remote's row in the `CLOUD` section. Phone: the `⋯` on the remote's row,
   tooltip `Remote actions`. It reports `Reachable`, usually with free and total
   space, or the engine's error verbatim.
2. **The command console**, if you are comfortable with rclone's own vocabulary.
   It runs real rclone commands against the same engine and prints what rclone
   prints, which is often more specific than a dialog can be. It is available on
   every platform. See [console](console.md).

Then export the Problem report as described at the top of this page and attach
it to a bug report. That is the only supported way to get evidence out of
Airclone, and it happens only because you asked for it.

---

## What Airclone will not do

Worth restating, because it shapes everything above:

- It sends **no** telemetry, analytics or crash reports.
- The Problem report leaves your device only when you press `Copy report`,
  `Save report…` or `Share report`.
- On a version installed from an app store, `Check for updates` makes no request
  to GitHub at all — it only names the store it updates through.

The full statement is in [PRIVACY.md](../../PRIVACY.md).

---

## Related pages

- [Getting started](getting-started.md)
- [Browsing your files](browsing.md)
- [Copying, moving and syncing](transferring.md)
- [Backing up a folder](backup.md)
- [Scheduling](scheduling.md)
- [Photo backup on Android](photos-android.md)
- [Mounting and sharing](mount-and-share.md)
- [Config and devices](config-and-devices.md)
- [The command console](console.md)
- [The command line](command-line.md)
- [AI assistants](ai-assistants.md)
- [Guide index](README.md)
