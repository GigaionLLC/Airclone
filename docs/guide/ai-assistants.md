# AI assistants on your computer

Airclone has no AI of its own. AI apps you use on this computer (Claude Desktop, opencode and others) can work with it: look at and
change files in the places you choose. This uses **MCP**, a standard way for AI apps to use a tool.
The setup button in Settings fills in the right values for the common programs.

Three things to know first:

- **Airclone limits only Airclone's own tools.** An AI app that has its own command line or file
  tools can read files on this computer without Airclone, including your rclone config file and the
  cloud passwords in it. In that app, turn those tools off or make it ask before it uses them, and
  set a config password in Airclone (**Settings → Config → Encrypt this config…**) so the file on
  disk cannot be read without it.
- **What the assistant reads goes to the company behind it, unless the model runs on your
  computer.** Anything the AI program gets through Airclone — place names, file names and details,
  folder paths, and the text of files it reads — is sent to the company that runs that assistant,
  under your account and their privacy policy. An AI model that runs on your own computer (as with
  LM Studio) keeps it there. Airclone has no account and sends nothing to us.
- **Text in a file can try to give it orders.** A file name or the text of a file can contain hidden
  instructions, such as telling the assistant to send data somewhere else or to change other files.
  Give an assistant only the places and rights it needs, and read what it did in
  [What the assistant did](#the-list-of-what-was-done).

Assistant access is on these builds: Windows (installer, portable zip and Microsoft Store), the
macOS download from the website, and Linux (AppImage, tar.gz and Flatpak).

## Turning it on

Open **Settings → Assistant access**. There are two switches:

| Switch | What it allows |
| :--- | :--- |
| **Let an assistant on this computer use Airclone** | An AI program on this computer can ask Airclone to use the places and permissions you tick below. |
| **Let commands in a terminal use Airclone** | Commands you type with `airclone-cli` can use all saved places and all actions. Delete, replace and sync still ask in an Airclone window. |

Both are **off** until you turn them on. No place is allowed to an assistant until you tick it
below, even after the first switch is on.

Assistant access opens **no network port**. The AI program starts `airclone-cli --mcp` on this
computer and talks to Airclone over a local connection that only your own user account can use.
There is no sign-in and nothing is reachable from another computer.

The settings for assistants are kept in Airclone's own settings folder, in `assistant.json`. If
that file is damaged or from a newer version, both switches go off and the page says so; **Start
fresh** puts the damaged file aside and starts with everything off.

## Choosing what it may do

Under **What it may do**, pick one ready-made choice or your own:

| Choice | What it allows in every ticked place |
| :--- | :--- |
| **Look only** | List folders, search names, see details and measure folder sizes. |
| **Look and read** | Adds reading text files. |
| **Organize** | See names, add files and folders, move and rename. |
| **Everything** | Everything, including delete, replace and saved tasks. Airclone still asks before it deletes, replaces or syncs. |
| **Own choice** | The permissions you choose for each place separately. |

### What each permission allows

| Permission | What the assistant may do with it |
| :--- | :--- |
| **Names and details** (`look`) | List a folder, search names below a folder, see a file or folder's details, count a folder's files and bytes, and show a folder in Airclone's window. It sees names, folder paths, sizes, dates and the kind of file, not file contents. |
| **Read files** (`read`) | Read the text of a file. When copying or moving to another place, the source place also needs this permission. |
| **Add** (`add`) | Make a new folder, and put files or folders into this place. This is what the destination of a copy or move needs. |
| **Move and rename** (`move`) | Move or rename a file or folder. Moving needs this at the source and Add at the destination; when the places differ it also needs Read files at the source. |
| **Delete and replace** (`delete`) | Delete files and folders, and allow replacing an existing file. Delete and replace still ask in an Airclone window every time. |
| **Run saved tasks** (`tasks`) | See and run a saved task when its source and destination are both places allowed with this permission. Tasks that sync, move, delete or replace still ask in an Airclone window. |

To copy or move between two different places, both places need to be ticked: **Add** at the
destination, and **Read files** (for copy) or **Move and rename** plus **Read files** (for move) at
the source. Copying inside one place needs only **Add** there.

`airclone-cli --mcp --only look` gives that one connection only Names and details. `--only read`
gives Names and details and Read files. It can only narrow what you allowed here, never widen it.

## Choosing where it may work

Under **Where it may work** is a list of your saved places: clouds, drives, and folders of this
computer. Tick only the places the assistant may use. Ticked places are shown first. If there are
more than eight, **Show all (N)** shows the rest.

- **Add folder** (the folder icon beside a cloud or drive) lets you tick one folder inside it
  instead of the whole place. The folder becomes its own ticked place.
- A place that changed since you ticked it is **paused** and says *This place changed since it was
  allowed: … It is paused until you tick it again.* It is not used while paused. Ticking it again
  starts its permissions over, like a new place.
- **Others can add files or see them** marks a place where other people can add files, or can see
  what is there. Airclone asks before every copy or move into such a place, and shows a stronger
  warning.
- **Dry run only** (shown when the assistant may change something there) lets the assistant plan
  changes in that place and see what would happen, but Airclone does not make them. Delete, replace
  and sync do not ask: they return a plan and nothing is changed. Saved tasks run with rclone's dry
  run on. It applies to every permission and stays when the permissions change, but it only limits:
  a right that is not ticked is still refused. It is for assistants only; commands in a terminal are
  not limited by it. The row of the place says `Dry run only`, the assistant sees `dryRunOnly: true`
  in `places`, every dry result says `dryRun: true` with a note, and
  `airclone-cli mcp status` shows it.
- If you tick a whole disk or your home folder and give it any permission other than Names and
  details, a warning says *This is your whole disk. Better tick only the folders that are needed.*

When a cloud place, or one marked **Others can add files or see them**, lets the assistant read
files and also add or move files, Airclone shows this warning:

> The assistant can read files here and can put files here. If other people can add files to or see
> this place, a file may contain hidden instructions that tell the assistant to send data somewhere.
> Only allow this on places you control.

## Connecting an AI program

1. Turn on **Let an assistant on this computer use Airclone**.
2. Choose **What it may do** and tick **Where it may work**.
3. Scroll to **How to connect**. Under **Which program do you use?** choose your program. Settings
   shows where to paste the text and a **Copy** button. Paste it there and start the program again.

The setup text has the full path or command for this installation already in it. The programs in
the list and where their server list lives:

| Program | Where to put it |
| :--- | :--- |
| **Claude Desktop** | `claude_desktop_config.json`: `%APPDATA%\Claude\` on Windows, `~/Library/Application Support/Claude/` on macOS, `~/.config/Claude/` on Linux. Then restart Claude Desktop. |
| **Claude Code** | Run the command shown in a terminal (it starts with `claude mcp add airclone --`), then start Claude Code again. |
| **Cursor** | `.cursor/mcp.json` in your project, or `~/.cursor/mcp.json` for every project. Then reload Cursor. |
| **VS Code / Copilot** | `.vscode/mcp.json` in your project. Then reload VS Code. |
| **Codex** | `~/.codex/config.toml` (`%USERPROFILE%\.codex\config.toml` on Windows). Then start Codex again. |
| **Gemini CLI** | `~/.gemini/settings.json` (`%USERPROFILE%\.gemini\settings.json` on Windows). Then start Gemini CLI again. |
| **opencode** | `opencode.json` in your project, or `~/.config/opencode/opencode.json` (`%USERPROFILE%\.config\opencode\opencode.json` on Windows). Then start opencode again. |
| **LM Studio** | `mcp.json` in LM Studio (Program tab, Install > Edit mcp.json). Then restart LM Studio. |
| **Another program** | Settings shows **Program** and **Arguments** separately. Add them as a local MCP server that uses standard input and output. |

The program and arguments are the full path of `airclone-cli` (or `airclone-cli.exe` on Windows) with
`--mcp` after it. For the Linux AppImage the program is the AppImage file itself. For the Flatpak it
is `flatpak` with `run --command=airclone-cli com.gigaionllc.airclone --mcp`. The Windows Store
version uses the full path of `airclone-cli.exe` inside the app package, because the Store package
has no command on your command line. That package folder name changes with each Store update, so
after an update open Settings → Assistant access and copy the setup text again. The Copy button
copies the whole text for the program you chose, with quotes and escapes in the form that program
expects.

If Assistant access is off, the program's connection is refused with a message that says so. If a
call needs a question and no window can be shown, the call fails and nothing is done.

## What is asked each time

Some actions always ask in an Airclone window, whatever permissions you gave:

> **Always ask me in an Airclone window: Delete · Replace · Sync**

This is what is asked:

- **Delete.** Every delete asks. On a disk of this computer items go to the Recycle Bin or Trash; in
  a cloud they are deleted for good, and the question says which. A folder takes everything in it
  along. The question shows the first ten paths, how many more there are, and for folders the number
  of files and their size where it can count them (up to 10,000 files or 20 seconds; otherwise it
  says *more than*). A request that mixes items for the bin with items deleted for good is refused;
  ask for the two kinds one after the other.
- **Replace.** Replacing an existing file on copy, move, rename or a saved task asks first. Only a
  file can replace a file; a folder is never merged or replaced this way. The place needs **Delete
  and replace**. After you answer, Airclone checks again that the file is still the one you were
  shown; if it changed or went, nothing is done.
- **Sync, move and tasks that can delete.** Running such a saved task asks, with what the try-out
  found would be deleted, replaced or copied. The first run of a two-way sync has to be started in
  Airclone itself. A one-way sync from an empty source is refused.
- **Writing where others can see.** Copying or moving into a place marked **Others can add files or
  see them**, or running a task into one, asks every time.
- **Nothing asks in a place marked Dry run only.** The call gets a plan instead, with
  `dryRun: true`, and nothing is changed.

The question shows who asks (the program's own name, which it can choose), what it wants to do,
where, from where when that is another place, the paths and warnings such as that something cannot
be brought back.

- The question is a card above everything in the open Airclone window. If Airclone was closed, the
  command starts a hidden Airclone and a small window comes up with only the question; the window
  hides again after your answer.
- If Airclone cannot show a window, the action is refused and nothing is done.
- There is one question at a time; up to eight can wait. More than that is refused as busy.
- **Allow once** is the only yes; there is no *always allow*. It does nothing during the first
  second, so a click or key meant for something else is not taken for an answer. **Decline** has the
  keyboard focus at first. `Esc` or closing the window also declines.
- **Without an answer within 2 minutes, nothing is done.**
- If the program gives up, cancels or closes, the question goes away and nothing is done. If you
  change the permissions or switch access off while it waits, or the thing you were shown changes,
  nothing is done either.
- **Two questions without a yes.** If two questions in a row from assistants are not allowed —
  declined, closed while it was up, nobody answered, or cancelled while it was up — assistants
  cannot ask another question for 5 minutes, and nothing is done when they try. All assistant
  programs share this pause; commands in a terminal do not. A yes, or changing a setting on the
  Settings page, clears the pause.
- Airclone never sends the question to the program, so a program cannot answer it through its
  connection. A program that runs as you can still click the button for you; see
  [Known limits](#known-limits).

## What Airclone's tools can never do or see

- **Airclone's tools cannot see or use a place you did not tick.** An unticked place is not in the
  list and calls about it are refused. In an assistant connection, a place that does not exist and
  a place that is not shared give the same answer, so the assistant cannot find out which places
  you have.
- **Airclone's tools cannot leave a ticked place by a path or a link they can see.** `..`, absolute
  paths and names with forbidden signs are refused, and on a disk of this computer, an SFTP server
  or a remote built on one of those, a link that leads outside the place is refused too. Links
  inside a copied folder are left out rather than followed. This is not a complete boundary: a
  shortcut in Google Drive or a shared folder in OneDrive inside an allowed folder can lead outside
  it, and on FTP, SMB and WebDAV the server does not say what is a link. See
  [Known limits](#known-limits).
- **Airclone's tools cannot see credentials or your config.** They never get your rclone config,
  tokens, passwords, access keys, engine flags, other remotes or the location of your home folder.
  `places` shows only names, kinds and ids; a folder of this computer is shown by its name, not its
  path.
- **Airclone's tools cannot read files without Read files.** Without it, they see names, sizes,
  dates and the kind of file only. Even with it, they get text files only, never binary files, and
  never an online-only placeholder that has not been downloaded.
- **Airclone's tools cannot change Airclone's settings or their own permissions.** They cannot add
  or edit a remote, mount a drive, serve files on the network, open the command console, run
  arbitrary rclone commands, work with archives, get public links, update the app or change the
  engine. You change these settings in Settings, or with the terminal commands in [The command
  line](command-line.md#settings-commands), which need a real terminal and a typed `yes`.
- **Airclone's tools cannot see your other tasks or transfers.** An AI assistant sees only saved
  tasks whose start and destination are both in ticked places with Run saved tasks. An assistant
  can list and stop only transfers started by an assistant, not those of the person. It cannot
  stop transfers through a connection limited with `--only look` or `--only read`.
- **Airclone's tools cannot delete, replace or sync without the question**, and they cannot answer
  the question through its connection. A program that runs as you can click for you; see
  [Known limits](#known-limits).
- **AI assistants never get `airclone-cli console`.** The terminal's rclone commands are not among
  Airclone's tools and an assistant connection that asks for them is refused, even when both
  terminal switches are on for you.

A program that controls your whole computer can still read files on this computer without Airclone,
change Airclone's settings on disk or use the terminal switch. Airclone cannot stop that; the
Settings page says so too.

## The list of what was done

Open **Settings → Assistant access → What the assistant did**. It keeps two lists:

- **Changes and refusals**: changes, refused calls, failed calls, cancellations and questions.
- **Looked at and read**: calls that only looked around or read a file.

They are kept apart so that looking around never pushes a change out of sight. The page shows the
five newest of both together; **Show all** opens the two full lists. Each list keeps the last 500
entries; repeated equal entries are joined with *N times*.

A row shows the time, the name the program gave (any program can choose any name), what it did and
where, and a status such as *You said no*, *Nobody answered*, *Not asked again*, *Cancelled*,
*Failed*, *Not allowed* or *Not found*. A call that only planned because its place is marked
**Dry run only** is marked `dry run`. Tap a row for details: time, client, action, place, path,
other paths, where it went, the task or permissions note, outcome, whether you were asked (*You
allowed this* or *Nobody was asked*), count, duration, repeats, kind, and error.

Settings changes made from a terminal also appear there: *Allowed an assistant*, *Took permissions
away*, *Turned assistant access off*, *Turned terminal commands on* and *Turned terminal commands
off*.

The list never holds file contents. It holds paths, searched words, byte counts, task names and
permissions notes; sign-ins and home-folder names in what a program sends are replaced before they
are written. The list is in `assistant.jsonl` in Airclone's own settings folder, readable only by
your user.

**Clear list** in the full view removes both lists after asking; it cannot be undone.

## How to switch it off

- **In Settings:** turn off **Let an assistant on this computer use Airclone**. New requests from
  assistants are refused at once. The places you ticked are kept for later but cannot be used while
  it is off. Turn off **Let commands in a terminal use Airclone** to refuse new `airclone-cli`
  commands at once; your places and assistant settings are kept.
- **From a terminal:** `airclone-cli mcp off` turns Assistant access off and
  `airclone-cli cli off` turns commands in a terminal off. Both ask for a real terminal and a typed
  `yes`. See [Settings commands](command-line.md#settings-commands).
- **To take a place away:** untick it under **Where it may work**, or use `airclone-cli mcp deny`.
  To remove all assistant settings at once, use **Start fresh** when the page says the settings
  could not be read, or untick every place and switch both off.
- Removing the Airclone entry from the AI program's own configuration stops that program starting
  the server. The switch in Airclone is what decides whether any request is answered.

## Known limits

- **Some shortcuts and links can lead outside a ticked place.** A shortcut in Google Drive or a
  shared folder in OneDrive inside an allowed folder can lead outside it. On FTP, SMB and WebDAV
  the server does not say what is a link, so Airclone cannot refuse one. A disk of this computer,
  an SFTP server or a remote built on one of those is checked. Give an assistant access only to
  places where that is acceptable.
- **A program that runs as you can click for you.** The question is a window on your desktop, so a
  program with your access can press Allow, close it or change Airclone's settings, as it can any
  other window. The question stops an assistant from acting without your knowledge; it does not
  stop a program you let control your computer.
- **A program may give up before you answered.** Some AI programs stop waiting after a minute or
  their own shorter time. When the program cancels or closes, its question goes away and nothing is
  done. Airclone tells the program it is waiting for your answer every 5 seconds when the program
  accepts progress notes, and waits up to 2 minutes for your answer, but it cannot make the other
  program wait longer.
- **On Linux, a hidden Airclone needs a screen.** Airclone's engine needs a display server and
  OpenGL ES (`libGLESv2`) even when no window is shown. If Airclone is closed on a machine with no
  screen, a command or assistant cannot start it. Under a virtual display (`xvfb-run`), commands
  that only look can work, but there is nobody to answer a question, so anything that needs one
  cannot be done.
- **Text files only, and size limits.** Reading a file gives text only; binary files are refused.
  At most 262,144 bytes (256 KiB) are read per call; an MCP read takes 50,000 bytes unless it asks
  for more, and an MCP answer is cut at 50,000 characters, with `truncated` set when it was cut.
  Each place can give at most 4 MiB of text files per hour. Files that are only online placeholders
  are refused; download them first.
- **More limits.** A folder list returns at most 500 entries per call (the MCP tool can ask for the
  next page with its cursor). A name search returns at most 100 hits and looks at up to 250,000
  entries for its answer; a very large tree still takes time and memory to list. A folder size
  count runs for at most 300 seconds. A delete takes at most 100 paths.
  Assistants have at most 60 calls per minute (commands in a terminal have 600), 8 calls at once on
  one connection and 2 long searches or size counts at once. A question waits 2 minutes and at most
  8 can wait.
- **The hidden Airclone.** If Airclone is closed, it starts hidden for the command or assistant; a
  command waits up to 15 seconds for it. It ends by itself after five minutes with no call, no
  question, no running transfer and no mounted drive. If you open Airclone, you get the same window
  and it is an ordinary Airclone from then on.
- **Saved tasks.** An assistant sees and runs only tasks whose both ends are ticked with Run saved
  tasks. The first run of a two-way sync has to be started in Airclone. Sync, move and replacing
  tasks ask first; a task over its delete cap is refused.
- **No undo command.** An assistant cannot undo its own changes. On a disk, delete goes to the
  Recycle Bin or Trash; in a cloud it is permanent. Moves and renames made while an Airclone window
  is open can be undone there with `Ctrl+Z` (Cmd+Z on a Mac) until that Airclone closes.

## Related pages

- [The command line](command-line.md): every command, `--json`, exit codes and settings commands
- [What works on each platform](platforms.md): where assistant access exists
- [The command console](console.md): rclone commands inside Airclone, for people who type them
- [Your remotes, and moving them between devices](config-and-devices.md): where your connections live
- [When something goes wrong](troubleshooting.md)
- [All guide pages](README.md)
