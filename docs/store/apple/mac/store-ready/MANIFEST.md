# Mac App Store screenshots — store-ready

Seven pictures of Airclone 1.3.0, all exactly **2560×1600**. **Drafts until the owner has
seen them; nothing has been uploaded.** The window is the real, sandboxed store build on
a Mac, at 1:1 pixels; [`frame.py`](../../../../../dev/store/frame.py) (`--device mac`)
puts it on the blue ground and writes the caption.

**This directory is the set.** `tool/asc_screenshots.py --device mac` uploads whatever
is in it, and the path `docs/store/apple/mac/store-ready` is the built-in default in that
script — `--dir` can override it, but nothing in the release path passes one, so moving
or renaming the folder breaks the uploader rather than producing an error anyone would
read as "the folder moved". This file, not the listing doc, is the source of truth for
what ships.

| File | Caption | Shows |
| :--- | :--- | :--- |
| `01-all-your-clouds-2560x1600.png` | All your clouds in one app | Windows Style, a photo folder with large thumbnails |
| `02-split-2560x1600.png` | See two clouds at once with Split | Windows Style, folders of two clouds side by side |
| `03-macos-style-2560x1600.png` | Switch to macOS Style | macOS Style, folders in columns and a photo |
| `04-linux-style-2560x1600.png` | Switch to Linux Style | Linux Style, a photo folder |
| `05-copy-running-2560x1600.png` | See how far every copy is | The list of transfers: one copy running, one done |
| `06-sync-preview-2560x1600.png` | See what a sync will change | The dry run of a sync, before anything is copied |
| `07-dark-2560x1600.png` | Light or dark, as you like | Windows Style, dark |

## Why these are legitimate

**They come from the SANDBOXED build**, the one customers get (`AIRCLONE_MAS=true`, signed
ad hoc with `MacAppStore.entitlements`). So the missing Desktop, Documents and Downloads
on the left are *correct*: that build seeds no local folders. No picture shows **mount,
archives or "Show in Finder"**, which it does not have. **macOS Style is in this build
from 1.3.0 on**: the picture of it must not go out with an older version, and one is
enough. It shows only the window, and nothing of Apple's. A screenshot of a feature the
shipped binary lacks is a straightforward rejection.

**The media is real**: CC0 photographs, see
[`../../../play/DEMO-MEDIA-PROVENANCE.md`](../../../play/DEMO-MEDIA-PROVENANCE.md). Google
once rejected drawn pictures as *"placeholder images or stock photos"*. The clouds are
invented; "Home server" and "Photo archive" are two small servers on the same Mac, with
the files of the branch `store-demo-kit`.

## How to take them again

[`mas-screenshots.yml`](../../../../../.github/workflows/mas-screenshots.yml) with the
scripts in `dev/store/mac` (branch `store/shots-mac` until it is merged):

1. `mode=build` makes the app (run 51697748163).
2. `mode=capture`, `build_run=<that run>`, `runner=macos-26` takes the pictures (02 and
   04: run 51697748163; 01, 05 and 07: 51707129259; 06: 51707126388; 03: 51709643550).
3. Look at the takes, choose clean ones, then `frame.py`.

What cost several runs:

- **Our own Mac cannot take them.** Its System Integrity Protection is on, so nothing may
  record the screen or click there unasked. It builds; GitHub's `macos-26` takes the pictures.
- **Sharp pixels need a Retina display**, which no runner has. `vdisplay.m` makes one in
  memory: 1280×800 points, 2560×1600 pixels.
- **The app does not answer while its engine starts**, some seconds. A window that is
  resized, or a click, before that goes wrong.
- **The virtual graphics spoil single letters at random**, and at the first start some
  photos stay away. Hence several takes of each scene. Look at every letter.
- **Now and then a Mac does not take the permission to record its screen.** `prepare.sh` tries
  again, and gives up before any picture is taken. Start the run again.
- The title bar is 32 points high, and is dark only if the whole system is.
