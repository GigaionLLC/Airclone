# Getting started

Airclone is a file manager for your cloud storage. It runs on your own machine, connects
straight to the storage accounts you tell it about, and copies files between them. It uses
[rclone](https://rclone.org/) as its engine, so anything rclone can reach, Airclone can browse.

Airclone sends nothing to us. There is no account to create, no sign-in to Airclone itself, and
no usage reporting. See [PRIVACY.md](../../PRIVACY.md).

This page covers installing it and the first five minutes: getting the engine running, adding your
first cloud connection, and checking that it works.

## Installing

| Platform | Where to get it |
| :--- | :--- |
| Windows 10/11 | Microsoft Store, or a direct download |
| macOS | App Store, [Homebrew](installing.md#with-homebrew-on-a-mac), or a direct download (signed and notarised) |
| Linux | Direct download — an AppImage, a Flatpak, or a tarball, each for x86_64 and ARM64 (`uname -m` tells you which) |
| Android (phone, tablet, TV) | Google Play, or a direct download |
| iPhone / iPad | App Store, the free [TestFlight beta](https://testflight.apple.com/join/kHRBzZnc), or the unsigned `.ipa` from the Releases page for sideloading (AltStore, SideStore, Sideloadly) |

The store listings and the direct-download page are linked from the
[project README](../../README.md). The store builds and the free direct-download builds are the
same application. The stores install it and keep it updated for you; a direct download you update
yourself.

One purchase on the Apple App Store covers iPhone, iPad and Mac.

Not sure which file to take, or whether your Linux system is supported? See
[Which download to pick](installing.md).

## First launch: the engine

Airclone needs the rclone engine before it can do anything. What you see on first launch depends on
your platform.

| Platform | What happens |
| :--- | :--- |
| Windows, Linux, macOS | The current engine and both in-process libraries ship with the app. Choosing rclone 1.75.2 in program mode downloads its program from rclone.org (about 30 MB) the first time. |
| Android | The engines ship inside the app. On Google Play, an older one is downloaded when you choose it. |
| iPhone, iPad, Mac App Store | The engines run inside the app itself. Nothing to download. |

To use an rclone of your own instead, name it in Settings; see
[The rclone engine and updates](platforms.md#the-rclone-engine-and-updates).

If the engine stops by itself while you work, Airclone starts it again. If it cannot be started, the
card is headed **Engine error** and offers **Start again**, and where Airclone can download the
engine, **Download a new rclone engine**. See [troubleshooting](troubleshooting.md).

If you already have an rclone config that is password-protected, you get a card headed **Unlock your
config** with a **Config password** field. Type the password and press **Unlock**. The password is
sent to the engine and is not written to disk unless you separately turn on "Remember config
password" in Settings → Security.

On Android, browsing the phone's own storage needs a permission Android does not grant
automatically. Until you grant it, a banner reads *Allow file access to browse this device's
storage*. Tap it to be taken to the Android settings screen that grants it. Cloud remotes work
without it; only local browsing needs it.

Once the engine is up, the desktop status bar along the bottom reads `engine ok · rclone <version>`.

## Choosing how Airclone looks

The first time you open Airclone on a new installation, it asks how it should look and work. If you used
the older Airclone look, it asks once more after the update and says that look is gone. If you already chose
Windows, macOS or Linux Style, it does not ask again. There is one choice to make, with a picture of each, and
the window behind the page changes as you try them:

| Style | What it is like |
|---|---|
| **Windows Style** (like Windows Explorer) | Tabs at the top, a row of buttons below them, and your folders and clouds on the left |
| **macOS Style** (like Finder) | A side bar, round buttons, and folders side by side in columns. `Enter` renames, as in Finder |
| **Linux Style** (like Nautilus, the Files app of GNOME) | One slim bar with the path in the middle, and large icons |

Every style works on every system: on a computer, in the browser, on phones and tablets, and on a television
with its remote control. Only the iPhone and iPad version, from the App Store or as the `.ipa`, is without
macOS Style. The Mac App Store version has it since 1.3.0.

**Windows Style** is already selected. Pick another one if you like it better, and press **Use this look**.
On a new installation, closing the page without choosing gives you Windows Style.

### If you had Airclone before

Airclone starts in **Windows Style** and shows this page once if you used the older Airclone look (the look
before these three styles): it says the older Airclone look is gone. While you try the choices the window behind
the page changes; **Use this look** keeps the one you picked, and closing the page with **✕**, `Esc` or Back
keeps Windows Style. Nothing else in your settings changes, and tabs, folders and selections stay open either way.

- If you had chosen the Windows, macOS or Linux colors in an older version, that style is the one selected.
- The older **Airclone** look is gone; it is not in the list any more. Its place is taken by Windows Style.

### Changing it later

Choose again at any time under **Settings → Appearance → Layout**, or with pictures through
**Choose with pictures…** below it. Your tabs, folders and selections stay open. Light, dark or the same as your
system is a separate setting, **Theme**, and works with every style.

Airclone remembers one choice for each kind of device. On a foldable phone, what you choose folded also holds when it
is open, until you choose something else there.

Airclone only asks by itself again when there is a new style for your device. If you start Airclone in the tray,
it waits until you open the window. In the Web UI, each browser is asked once.

## Two folders beside each other

Press **`Split`** to see two folders at once and copy from one to the other. It is beside the `+` for a new tab in
Windows Style, in the toolbar in macOS Style, in the header in Linux Style, and in the bar with the main buttons on a
phone. The new side asks what to show, and the same button puts the window together again.
[Browsing your files](browsing.md#two-folders-at-once-split) has the details.

## Large and small windows

**The three styles** arrange themselves for the size of the window and the kind of device. In a small one, and on
a phone, the list of places on the left becomes a page or a drawer, and the main buttons move to the bottom. On a
tablet everything you press is larger, and on a television there is a list on the left for the remote control.
[Browsing your files](browsing.md#windows-style) describes what is special in each style.

This guide says "on the desktop" to mean a wide window and "on the phone" to mean a narrow one. Where it names a
button or key that differs between the styles, it names the style.

### Making everything bigger or smaller

On Windows, macOS and Linux, **Settings → Appearance → Interface size** makes everything in Airclone
larger or smaller, from 80% to 250%, on top of your display's own scaling. It changes at once and is
remembered. The mouse pointer and other apps are not affected, and it works the same under Wayland
and X11.

To start at a size without opening Settings, set `AIRCLONE_SCALE` before launching, as a number or a
percentage:

```bash
AIRCLONE_SCALE=2 ./Airclone-x86_64.AppImage
AIRCLONE_SCALE=150% airclone
```

It wins over the saved setting every time it is set. A larger size leaves fewer logical pixels, so a
window can switch to the phone form of its style; widen or maximise the window to get the desktop form back.

## What a remote is

A **remote** is a name you give to one storage location, together with the details needed to reach
it. `work-drive` might be a Google Drive account. `photos-s3` might be an Amazon S3 bucket.
`nas` might be an SFTP server in your house.

You will see the word everywhere in Airclone, because it is rclone's word. A remote is not an
account you create with anyone — it is a saved connection. It lives in your rclone config file on
this device. Deleting a remote deletes that saved connection and nothing else; the files stay where
they are in the cloud.

Airclone can connect to dozens of storage types. Some are consumer services you sign in to with a
browser. Some are servers you point at with a hostname and a password. Some, like `crypt` and
`alias`, wrap another remote you have already set up rather than talking to a service at all.

## Adding your first remote

**On the desktop**, find the `CLOUD` section in the left sidebar and press the **+** beside it
(tooltip: *Add or encrypt a remote*). Choose **Add a remote…**. If the sidebar is empty it says
*No cloud remotes yet — click + to add one.*

You can also press the **Add a remote** tile in the `Cloud` section of the Home view — the page a
pane shows before you have opened anything.

If the **+** is greyed out with the tooltip *Start the engine to add a remote*, the engine is not
running yet. Wait for it, or fix it first.

**On the phone**, open the `Files` tab, find the `Cloud` heading in the locations list, and tap the
**+** beside it (tooltip: *Add, encrypt, or import a remote*). A sheet offers **Add a remote**,
**Encrypt a remote** and **Import QR Config**. Choose **Add a remote**.

### Choosing a storage type

The dialog opens on **Add a remote** — *Choose a storage type to connect.* It lists every storage
type your engine supports, each with rclone's own one-line description. There is a
**Search storage types…** box at the top; type `drive`, `s3`, `sftp` or whatever you are looking for
to narrow the list.

The list comes from the engine, so it is exactly what your installed rclone version supports. If a
storage type is missing, your engine is older than that backend.

### Filling in the form

Picking a type takes you to a form headed **Set up &lt;type&gt;**. It asks for:

- **Name** — *A short name for this remote (e.g. my-drive).* This is yours to choose. It is the
  label you will see in the sidebar.
- **The type's own settings** — one field per option, labelled with rclone's option name and its
  help text underneath. Options marked with a `*` are required. Text fields show the option's
  default as grey placeholder text.
- **Advanced** — a collapsed section at the foot of the form holding the type's rarely-needed
  options. It is closed by default; open it only if you know you need something in it. This is a
  disclosure of the remote type, for settings most people leave as they are.

Press **Create remote** when you are done.

Names must be unique. If you reuse an existing name, Airclone refuses and tells you so rather than
creating the remote — creating over an existing name would silently replace that remote's settings.

### Follow-up questions

Some storage types cannot be set up from a single form. After you press **Create remote**, the
dialog may switch to a page headed **Configure &lt;type&gt;** showing one question at a time, with
rclone's own explanation beneath it. Yes/no questions get **No** and **Yes** buttons; everything
else gets a text box and a **Continue** button. Answer each one and the dialog moves to the next.

Providers that sign you in through a web browser, and providers that ask which drive or bucket to
use, arrive this way. Airclone runs the sign-in step for you as part of this flow. There is no
separate command to run: the console deliberately blocks rclone's `authorize` and `config` commands
and points you back at this dialog, because those commands handle your secrets in the open.

**Google Drive and Google Photos** ask one more thing: whether to use a sign-in of your own or the one
that every app with rclone shares. Google limits the shared one from April 1, 2027.
[Your own Google sign-in](google-drive.md) explains why, and shows the steps.

### If it fails

A failure shows **Couldn't create the remote** with the engine's own error message and a
**Start over** button. The message is rclone's, not ours — a wrong password, an unreachable host or
a rejected sign-in reads the way rclone would report it on the command line. Nothing is saved when
this happens.

## Quick Connect: a server without saving it

To look at a server once, you need not add a remote. Press **Quick Connect** below **Add a remote** in the side bar or on
the start page. In Linux Style it is on **All locations**.

1. Type the **server**, or paste a whole address, such as `sftp://anna@files.example.com:2222/photos` or `\\nas\photos`.
   Airclone puts the parts of it into their boxes.
2. Choose the kind: **SFTP**, **FTP**, **WebDAV** (Nextcloud and many others), **Windows share**, or **S3** for storage with
   access keys.
3. Type the user name and the password. For SFTP you can choose **Use a key file instead**.
4. Press **Connect**.

<p align="center">
  <img src="../screenshots/quick-connect.png" alt="The window of Quick Connect, with the server, the kind, the user name, the port and the password" width="760">
</p>

The server is then at the top of your clouds with a lightning bolt, and works like any other: open, copy, move, preview. A
line above its files says that it is temporary. **Save this connection** keeps it as a remote, and asks for a name.
**Disconnect** takes it away. Closing Airclone does too.

**What Airclone keeps:** nothing on your disk, unless you save the connection. Until you close Airclone, the button
**Recent** in the window has the servers you opened, without their passwords. A temporary server can't be pinned, mounted as
a drive, served, used in a saved task or exported. The Web UI and the `Console` don't have it either. Save it first.

One exception is up to you: engine flags in Settings such as `-vv` with `--log-file` make rclone write down much of what it
does. Leave them out if a server must stay out of every log.

### What it asks before your password is sent

- **Is this the right server?** An SFTP server that you open for the first time since you started Airclone. If you were given
  a fingerprint, compare it. For the next time Airclone remembers the server until you close it, and warns you if another one
  answers.
- **This connection is not private.** An FTP server that can't encrypt, or a web address with `http://`. Others on the same
  network could read your password. Airclone uses encryption by itself where the FTP server has it.
- **It could not prove who it is.** The server encrypts with a certificate that it made itself. That is common for a NAS at
  home. Anywhere else, don't go on.

Quick Connect is not in the [Web UI](web-ui.md).

## Testing a connection

Once a remote exists, check that it actually works before you trust it with a transfer.

- **On the desktop**: hover the remote's row in the `CLOUD` section, press the **⋯** button
  (tooltip: *Actions*) and choose **Test connection**.
- **On the phone**: tap the **⋯** at the end of the remote's row (tooltip: *Remote actions*) and
  choose **Test connection**.

A small dialog headed `Test connection · <name>` shows *Checking…*, then one of:

- **Reachable — &lt;free&gt; free of &lt;total&gt;.** The remote answered and reported its quota.
- **Reachable (this backend reports no usage info).** The remote answered. Not every storage type
  can report free space; this is normal for many of them, and not a fault.
- The engine's error message, in red, with a **Retry** button.

The test is read-only. It asks the remote about itself and, if that is unsupported, lists the root
folder. It never writes anything.

## The other things you can do to a remote

The same **⋯** menu carries the rest:

| Action | Desktop | Phone | What it does |
| :--- | :--- | :--- | :--- |
| **Test connection** | yes | yes | As above. |
| **Edit remote** | yes | yes | Reopens the same form with the current values filled in. |
| **Sign in again** | yes | yes | Runs the provider sign-in again and replaces only the saved sign-in. Shown for clouds you sign in to (Google Drive, OneDrive, Dropbox, Box, iCloud Drive and Photos…). |
| **Duplicate remote…** | yes | no | Copies the remote's settings under a new name. |
| **Delete remote** | yes | yes | Removes the saved connection. |

Two behaviours in **Edit remote** are worth knowing. The name is fixed while editing and shown as
plain text — rename by duplicating instead. And password fields are always left **blank**: blank
means *keep the current password*, so you only type in one if you are changing it. The help text
under the field says so.

### Signing in again

A cloud you signed in to keeps working on a saved sign-in (a token). The provider can stop accepting
it: you changed your password, revoked access, it expired, or it belongs to the wrong account. Then
browsing fails with an error about a token, `invalid_grant`, or *401 Unauthorized*.

Choose **Sign in again** from the remote's **⋯** menu. The screen is headed
`Sign in to <name> again`. For clouds that sign in through a browser, press **Sign in with
&lt;provider&gt;**, finish in the browser, and Airclone checks the remote answers. **Other ways to
sign in** works exactly as it does when adding a cloud.
iCloud Drive and iCloud Photos have no browser sign-in: they ask Apple to send a verification code
to your Apple devices; type it (or `sms` for a text message). If Apple asks for your Apple Account
password, Airclone shows a password field and saves it in the rclone config with the remote. See
[iCloud asks to sign in again](troubleshooting.md#icloud-asks-to-sign-in-again) for the web-access
setting Apple needs.
Only the sign-in is replaced: the name, folders, Shared Drive and every other setting stay as they
are. Some providers ask a follow-up question after the sign-in (Google Drive: *Configure this as a
Shared Drive?*, OneDrive: which drive). Answer it the way the remote was set up. Cancelling leaves
the remote exactly as it was.

You do not have to find the menu first. When a folder fails to open, or **Test connection** fails,
because the sign-in stopped working, the error carries a **Sign in again** button.

Editing a **crypt** remote's password is guarded by its own confirmation, headed
**Change encryption password?**, because everything already uploaded under the old password becomes
permanently unreadable. **Cancel** is the focused default there, so pressing Enter by reflex cannot
re-key anything.

**Delete remote** confirms with *This removes the remote from your rclone config. Files stored in
the cloud are not affected.* That is exactly true: it edits your config file, and the cloud never
hears about it.

## Encrypting a remote

**Encrypt a remote…** in the same **+** menu does something different from adding one. It
wraps a remote you already have so that *files and names are encrypted before upload*. It asks for a
**New remote name**, the **Remote to encrypt**, an optional **Subfolder**, an **Encryption
password** and a **Confirm password**. **Filenames** offers **Encrypt (standard)**, **Obfuscate** or
**Leave readable**, with a separate switch for encrypting folder names. An **Advanced** disclosure
adds a second password, labelled *Salt / password2 (optional, recommended)*.

After that you use the wrapper remote like any other. Airclone encrypts on the way up and decrypts
on the way down; the underlying storage only ever holds ciphertext. Keep the password, and the salt
if you set one. Nobody can reset them, and a wrong or extra salt makes the folder list as empty
rather than as an error.

## Every feature is there

There is nothing to turn on first. Older versions hid some features until you switched on a mode for
them in Settings; now everybody has them, whatever that switch was set to:

| Feature | Where it appears |
| :--- | :--- |
| **Saved tasks** | Desktop top-bar button, and Settings → Automation on every platform. See [scheduling](scheduling.md). |
| **Serve / Share on LAN** | Desktop top-bar button, on computers. See [mount and share](mount-and-share.md). |
| **Mount as a drive** | Desktop top-bar button, on computers. See [mount and share](mount-and-share.md). |
| **The command console** | The `Console` button beside the details button, `Ctrl + J`, or the menu. On a phone, the `Airclone` header or the menu. See [console](console.md). |
| **Two-way sync** | The fourth mode in the Copy / Move / Sync dialog. See [transferring](transferring.md#two-way-sync-and-its-baseline). |
| **Set as sync source** and **Sync … into this folder…** | The file list's right-click menu. |
| **Transfer concurrency**, **Engine flags**, **Remember recent folders** | Settings. |

You can leave all of them alone. Three deserve some care:

- **Sync** and **Two-way sync** can delete or overwrite files. Airclone asks before it runs either, and
  offers a dry run that changes nothing.
- **The console** runs rclone commands as you type them. It asks before one that deletes or overwrites.
- **Serve** lets other devices on your network reach a remote, for as long as it runs.

## Opening Settings

- **On the desktop**: the gear button at the right of the top bar (tooltip: *Settings*). It opens as
  a dialog over the app.
- **On the phone**: the `Settings` tab at the bottom. It is a full scrolling page.
- **On the phone, in the other styles**: the Settings button at the bottom in Windows Style, the gear on
  the Browse page in macOS Style, and the main menu at the top right in Linux Style.

Both show the same content in the same order, so a path like "Settings → Automation → Back up a
folder" is valid on either. Groups that make no sense on a platform are simply absent — there is no
download-folder setting on a phone, and no engine-path setting off the desktop.

## Keeping Airclone up to date

**Airclone never checks by itself.** Nothing happens until you open Settings, scroll to **Updates**
and press `Check for updates` — the same as the button that updates the rclone engine. There is no
background check, no "a new version is available" popup, and nothing is downloaded because a release
happened.

What the button does depends on where this copy came from, and it knows:

| Where you installed it from | What happens |
|---|---|
| The Microsoft Store, Google Play, the App Store, the Mac App Store, Flathub, Snap | It names that store and offers to open it. **No request is made to GitHub at all** — those stores deliver their own updates, and their rules say an app must not go around them. |
| A download from the releases page | It asks GitHub what the newest release is and tells you whether you are behind. |

For downloaded copies, a future version will also offer to **download and install** the update
itself. That is off until Airclone releases are signed with a release key, because Airclone will not
install a file it cannot prove came from this project. When it is on, it will:

1. download the release's checksum list and the signature over it;
2. check the signature against a key built into Airclone, **before** trusting anything in the list;
3. check the signature is for the release being installed, so an old one cannot be replayed;
4. download the file for your exact package and check it against the list;
5. refuse, and delete what it downloaded, if any of that does not line up.

Until then, and for any package that cannot replace itself, the answer stays what it is today: a
link to the release page.

### Choosing an earlier rclone version

**Settings → Engine → rclone engine version** offers the two newest rclone versions, 1.76.1 and 1.75.2, on every platform. On direct Windows, macOS and Linux downloads (and the `.flatpak` from the Releases page), choosing 1.75.2 in program mode downloads its program from rclone.org (about 30 MB) and shows progress; the Microsoft Store MSIX, marked Flathub build and Docker image carry both programs inside. On Google Play the older one is downloaded when you choose it. On the Mac App Store and iPhone and iPad a different version takes effect after Airclone restarts. The direct desktop downloads also offer a beta. If a saved 1.5.0 choice asks for 1.75.2 in program mode and the program is not downloaded, an online start fetches it in the background and says that it will be used after Airclone restarts; the running engine stays unchanged until then. Offline, Auto uses the in-process 1.75.2 library and Binary runs 1.76.1 with a one-time reason that keeps the choice and says how to get it back. If a saved choice names a version this build no longer includes, Airclone starts with 1.76.1 and says why once. See [Choose the rclone engine version](engine-versions.md) for the version dates, checks, safety limits and fallback.

### Trying a beta of rclone

When a problem is already fixed in a beta of rclone, you can use that beta before the release: **Settings → Engine**,
**Beta**, then `Use the newest beta`, or type the version that somebody gave you, such as
`1.77.0-beta.10947.8c7410122`. Settings then shows which one runs and when it was built.

A beta can have faults of its own. rclone publishes no checksums for betas, so Airclone can only check that the file
comes from rclone.org over a secure connection, and that it is the version you asked for. The stable engine stays
installed: `Back to stable` works at any time, also without the internet. If a beta does not start, Airclone goes back
to stable by itself and tells you.

This is only in the direct Windows, macOS and Linux downloads, not in store versions, the Flatpak or on
phones. The In-process engine has no betas.

### Using an rclone of your own

On a computer, except in the Mac App Store version, **Settings → Engine** has the field `rclone engine path`.
Type the whole path of the program and press `Apply path`. Airclone checks that it runs and is new enough,
restarts the engine, and from then on uses it for everything, archives and the config included. When a restart
would stop something, it asks first; an archive that is being made or extracted goes on. If the program does not
work, the one from before stays. To go back, empty the field and press `Apply path`. While a beta is in use, the
path waits until you go back to stable.

## Finding your way around

On the desktop, two keys are worth learning now:

- **F1** opens the full list of keyboard shortcuts.
- **Ctrl + K** opens the command palette, which can reach most things by name.

The phone shell has no keyboard shortcuts.

## Where to go next

- [Browsing your files](browsing.md) — panes, tabs, views, previews and selection.
- [Copying, moving and syncing](transferring.md) — the transfer dialog, filters and dry runs.
- [Backing up a folder](backup.md) — the copy-only wizard that keeps old versions.
- [Scheduling](scheduling.md) — what runs by itself, and on which platforms.
- [Photo backup on Android](photos-android.md) — camera roll to a remote.
- [Mounting and sharing](mount-and-share.md) — drives and LAN servers, desktop only.
- [Config and moving between devices](config-and-devices.md) — where your remotes are stored, and
  how to carry them to another machine.
- [The command console](console.md) — running rclone commands inside Airclone.
- [The command line](command-line.md) — Airclone's own commands from a terminal.
- [AI assistants](ai-assistants.md) — letting an AI program on your computer use Airclone.
- [Troubleshooting](troubleshooting.md) — when something does not work.
- [All guide pages](README.md).
