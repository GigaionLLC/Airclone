# Store release notes: one short text for every store

Google Play, the Microsoft Store and the App Store get the same short text, unless one
of them has a file of its own (below). When a release has nothing a buyer would notice,
it is this:

```
Bug fixes and improvements.
```

The text lives in `store-release-notes.txt`, and three pipelines read it:

- `publish-play.yml` copies it to `distribution/whatsnew/whatsnew-en-US` for Play.
  Play truncates past **500 bytes** silently, so the job hard-fails above that
  rather than shipping a fragment.
- `tool/asc_listing.py` sends it as Apple's `whatsNew` (limit 4,000). Apple
  **requires** that field on every update and it is per-*version*, not
  per-listing: it starts empty each release and nothing carries it forward.
  `asc-submit-review.yml` writes it, pinned to the version the operator
  confirmed, immediately before it audits and submits.
- `tool/store_submit.py` sends it as the Microsoft Store's "What's new" (limit
  1,500) for every English listing, and refuses to submit when there is no text.

## A file of its own for one store

When it is there, it is sent instead of the common text:

| File | Store | For 1.5.0 because |
|---|---|---|
| `store-release-notes-ios.txt` | App Store, iPhone and iPad | the common text is about Android: rclone versions, phone folders |
| `store-release-notes-mac.txt` | Mac App Store | the same, and that version has no QR scanner or version choice |
| `store-release-notes-windows.txt` | Microsoft Store | the same, and Windows has no QR scanner; the Microsoft Store version has no version choice |

Google Play always gets the common text. Use a file of its own when the common text would be wrong
in a store, or would leave out what matters there, and **delete it again when it is not needed**.

**It has to begin with "Airclone X.Y.Z".** Apple's and Microsoft's tools refuse a text, the common
one too, that names another version than the one it would go to ([`tool/store_notes.py`](../../tool/store_notes.py)).
`tool/test_store_pages.py` refuses one that is older than the version in `app/pubspec.yaml`, so after
raising that version, first write these files anew or delete them. The common text need not name a version.

**No link to the GitHub releases page, in any of them.** It offers downloads outside the store, and
our own rule is that a store page does not send people out of the store. On an iPhone it also reads
like the page of another app. `tool/test_store_pages.py` refuses it. Every sentence has to be true in
every store that gets the file: a phone has no Recycle Bin, and the Mac App Store version has no archives.

## Why

Play allows 500 bytes per locale and truncates past it **silently**. The
pipeline used to build that text by taking `dev/releases/<tag>.md`, stripping
its headings, and cutting the result at 480 characters — so each release shipped
a mid-sentence fragment of notes written for a completely different reader, and
someone had to check by hand what had survived the cut.

A patch release that fixes one thing does not need its own marketing paragraph in
three stores, and writing one every time is how the copy goes stale or contradicts the
GitHub notes. `dev/releases/<tag>.md` stays as detailed as it needs to be: that is
the page for people who want everything.

## When to write more than the one line

A release that brings something people can see, or that changes something they must act
on (a permission that now behaves differently, a removed feature, a migration), gets
a real text for that version. Write it before the tag, and put the one line back
afterwards. The one line is the default, not a law.

The tightest limit governs: stay under Play's 500 bytes even though Apple would take
4,000. Apple's copy is written at *submit* time by `asc-submit-review.yml`, so putting
the file back afterwards does not revert a version already submitted: that version
keeps whatever the file said when it went in.
