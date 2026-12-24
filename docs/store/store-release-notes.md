# Store release notes: one short text for every store

Google Play, the Microsoft Store and the App Store get the same short text. When a
release has nothing a buyer would notice, it is this:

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
  1,500) for every English listing, and refuses to submit when the file is
  missing or empty.

**iPhone and iPad can have a text of their own.** When `store-release-notes-ios.txt`
is beside the other one, `asc_listing.py --platform IOS` sends that instead. Use it when
the common text would say something that is wrong there, such as "on your computer".
It stays until somebody deletes it, so **rewrite or delete it for every release**, or
iPhone users read the news of an older version.

**No link to the GitHub releases page, in either file.** It offers downloads outside the
store, which Microsoft's policy 10.2.5 forbids, and on an iPhone it reads like the page of
another app. `tool/test_store_pages.py` refuses it. Every sentence has to be true in every
store that gets the file: a phone has no Recycle Bin, and the Mac App Store version has no
archives.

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
