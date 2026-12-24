#!/usr/bin/env python3
"""Send the Google Play store page: texts, website address and screenshots, in one go.

The page is docs/store/play/listing-en-US.md, and the pictures lie beside it. This
reads them, shows how they differ from what Google has, and sends the difference.

    # What would change? Changes nothing.
    python tool/play_listing.py --package com.example.app

    # Let Google check it too, then throw it away
    python tool/play_listing.py --package com.example.app --mode validate

    # Send it. Google reviews it, and then it is public.
    python tool/play_listing.py --package com.example.app --mode apply

    # Only check the document and the pictures. No sign-in, no internet.
    python tool/play_listing.py --offline

Normally started from GitHub: Actions, "Play Store page (texts and pictures)".

One "edit" of Google holds everything (tool/play_edit.py explains them): all of it
arrives or nothing does. Only `apply` commits it. In every other case, and after
every error, it is deleted.

What is sent:
  App name, Short description, Full description   the listing in English (en-US)
  Website address                                 the contact website of the app
  phone, 7 inch, 10 inch and TV screenshots       each set replaced as a whole

What is never touched: the contact email and phone, the video, other languages
(they are listed, so a forgotten one is seen), icon, feature graphic and TV banner,
prices, builds. The privacy policy address can't be sent: this API has no field for
it. A person sets it in Play Console, App content (dev/google-play-store.md).

A set of pictures that is the same already isn't sent again, and when nothing
differs at all, nothing is committed.

Credentials come from GOOGLE_APPLICATION_CREDENTIALS, same as tool/play_tracks.py.
"""

from __future__ import annotations

import argparse
import hashlib
import pathlib
import sys

# Windows gives Python a stdout that can't print every character of a listing.
for _s in (sys.stdout, sys.stderr):
    try:
        _s.reconfigure(encoding="utf-8", errors="replace")
    except (AttributeError, ValueError):
        pass

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import listing_fields as lf  # noqa: E402
import play_edit  # noqa: E402
import play_images  # noqa: E402

LANGUAGE = "en-US"
DOC = "docs/store/play/listing-en-US.md"

# Google's name for the field, the heading in the document, the limit.
TEXTS = (
    ("title", "App name", 30),
    ("shortDescription", "Short description", 80),
    ("fullDescription", "Full description", 4000),
)

# The slot, and its folder beside the document. The icon, the feature graphic and
# the TV banner are single pictures that hardly ever change: tool/play_images.py.
SETS = (
    ("phoneScreenshots", "store-ready/phone"),
    ("sevenInchScreenshots", "store-ready/tablet-7in"),
    ("tenInchScreenshots", "store-ready/tablet-10in"),
    ("tvScreenshots", "tv"),
)


def read_texts(doc: str) -> dict[str, str]:
    """The three texts, checked. Raises lf.ListingError."""
    texts = {}
    for key, heading, limit in TEXTS:
        read = lf.field if key == "fullDescription" else lf.line_field
        texts[key] = read(doc, heading, limit)
    return texts


def read_sets(folder: pathlib.Path) -> dict[str, list[pathlib.Path]]:
    """Every picture set, checked. Stops at the first thing Google would refuse."""
    return {slot: play_images.pictures(folder / sub, slot) for slot, sub in SETS}


def same_pictures(there: list[dict], files: list[pathlib.Path]) -> bool:
    """Are exactly these pictures in the slot, in this order?"""
    return [i.get("sha256", "").lower() for i in there] == [
        hashlib.sha256(p.read_bytes()).hexdigest() for p in files]


def send_texts(edit: play_edit.Edit, texts: dict[str, str], write: bool) -> bool:
    """Compare the texts, and put them into the edit. True when they differ."""
    listings = edit.get("/listings", "listings.list").get("listings", [])
    names = sorted(x.get("language", "?") for x in listings)
    live = next((x for x in listings if x.get("language") == LANGUAGE), None)
    print("\nTexts (%s)" % LANGUAGE)
    others = [n for n in names if n != LANGUAGE]
    print("  other languages, left as they are: %s" % (", ".join(others) or "none"))
    if live is None:
        raise play_edit.PlayError(
            "the store page has no %s (it has: %s). It is not made here: look at it in "
            "Play Console first." % (LANGUAGE, ", ".join(names) or "nothing"))
    changed = [lf.show_change(heading, live.get(key), texts[key]) for key, heading, _ in TEXTS]
    if not any(changed):
        return False
    if write:
        # The whole listing goes back, so what is not ours (the video) stays.
        path = "/listings/" + LANGUAGE
        edit.put(path, {**live, **texts}, "listings.update")
        now = edit.get(path, "listings.get")
        for key, heading, _ in TEXTS:
            if not lf.same_text(now.get(key), texts[key]):
                raise play_edit.PlayError(
                    "%s reads back differently from what was sent (%d lines, sent were %d)"
                    % (heading, len((now.get(key) or "").splitlines()),
                       len(texts[key].splitlines())))
        if now.get("video") != live.get("video"):
            raise play_edit.PlayError("the video of the listing changed; nothing is sent")
    return True


def send_website(edit: play_edit.Edit, website: str | None, write: bool) -> bool:
    """Compare the contact website, and change that one field. True when it differs."""
    print("\nContact details")
    live = edit.get("/details", "details.get")
    # Whether there is an email or phone, never which: this log is public.
    for key, name in (("contactEmail", "email"), ("contactPhone", "phone")):
        print("  %s: %s, left as it is" % (name, "set" if live.get(key) else "empty"))
    if live.get("defaultLanguage") not in (None, LANGUAGE):
        print("  note: the default language of the app is %s, not %s"
              % (live["defaultLanguage"], LANGUAGE))
    if website is None:
        print('  website: the document has no "## %s", so it stays %s'
              % (lf.WEBSITE, live.get("contactWebsite") or "(empty)"))
        return False
    # Google may keep an address without the "/" at its end. That is the same place.
    if (live.get("contactWebsite") or "").rstrip("/") == website.rstrip("/"):
        print("  website: the same (%s)" % website)
        return False
    lf.show_change("website", live.get("contactWebsite"), website)
    if write:
        edit.put("/details", {**live, "contactWebsite": website}, "details.update")
        now = edit.get("/details", "details.get")
        rest = [k for k in set(live) | set(now)
                if k != "contactWebsite" and live.get(k) != now.get(k)]
        if rest:
            raise play_edit.PlayError("other contact fields changed too (%s); nothing is sent"
                                      % ", ".join(sorted(rest)))
        if (now.get("contactWebsite") or "").rstrip("/") != website.rstrip("/"):
            raise play_edit.PlayError("the website reads back differently from what was sent")
    return True


def send_sets(edit: play_edit.Edit, sets: dict[str, list[pathlib.Path]], write: bool) -> bool:
    """Compare every picture set, and replace those that differ. True when one does."""
    print("\nPictures")
    changed = False
    for slot, files in sets.items():
        there = edit.get("/listings/%s/%s" % (LANGUAGE, slot), "images.list").get("images", [])
        if same_pictures(there, files):
            print("  %s: the same %d pictures" % (slot, len(files)))
            continue
        changed = True
        print("  %s: %d there now, replaced by %d:" % (slot, len(there), len(files)))
        for p in files:
            print("    %-28s %s" % (p.name, play_images.verify(p, slot)))
        if write and not play_images.replace_set(edit, LANGUAGE, slot, files):
            # It would be public in this order, and nobody would look before.
            raise play_edit.PlayError(
                "Google lists the %s in another order than they were sent. Send the page "
                "without pictures (pictures=false, or --no-pictures), and this set alone with "
                "play-images.yml, which goes on; then look at the order in Play Console."
                % slot)
    return changed


def run(http, package: str, mode: str, texts: dict[str, str], website: str | None,
        sets: dict[str, list[pathlib.Path]], in_review: str = "refuse",
        not_sent_for_review: bool = False) -> bool:
    """Everything that talks to Google. True when something was sent."""
    write = mode in ("validate", "apply")
    with play_edit.opened(http, package) as edit:
        # A list, not `or`: every part must run.
        differs = any([send_texts(edit, texts, write),
                       send_website(edit, website, write),
                       send_sets(edit, sets, write) if sets else False])
        print()
        if not differs:
            print("Google has all of this already. Nothing was sent.")
            return False
        if not write:
            print("REPORT: nothing was changed. mode=validate lets Google check it, "
                  "mode=apply sends it.")
            return False
        edit.validate()
        print("Google checked it and found no mistake.")
        if mode != "apply":
            print("VALIDATE: thrown away again, nothing was changed. The right to publish is "
                  "only checked by apply.")
            return False
        edit.commit(in_review, not_sent_for_review)
    if not_sent_for_review:
        print("SENT, but not to review yet: press \"Send for review\" in Play Console, "
              "Publishing overview.")
    else:
        print("SENT. Google reviews it now. It is public when that is through (with managed "
              "publishing on, after you press Publish).")
    return True


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--package", help="applicationId, e.g. com.example.app")
    ap.add_argument("--mode", choices=("report", "validate", "apply"), default="report")
    ap.add_argument("--doc", default=DOC, help="the listing (default: %(default)s)")
    ap.add_argument("--no-pictures", action="store_true", help="only the texts and the website")
    ap.add_argument("--offline", action="store_true", help="check the files, then stop")
    ap.add_argument("--in-review", choices=sorted(play_edit.IN_REVIEW), default="refuse",
                    help="when other changes of the app are in review now (default: refuse)")
    ap.add_argument("--not-sent-for-review", action="store_true",
                    help="only when Google asks for it: a person then sends it in Play Console")
    args = ap.parse_args(argv)
    if not args.package and not args.offline:
        ap.error("--package is needed (or --offline)")

    doc_path = pathlib.Path(args.doc)
    try:
        doc = doc_path.read_text(encoding="utf-8")
        texts, website = read_texts(doc), lf.addresses(doc, (lf.WEBSITE,))[lf.WEBSITE]
    except OSError as e:
        play_images.fail("can't read %s: %s" % (doc_path, e.strerror))
    except lf.ListingError as e:
        play_images.fail("%s: %s" % (doc_path, e))
    sets = {} if args.no_pictures else read_sets(doc_path.parent)

    print("Checked: %s" % doc_path.as_posix())
    for key, heading, limit in TEXTS:
        print("  %-18s %4d of %d characters" % (heading, lf.length(texts[key]), limit))
    print("  %-18s %s" % ("Website", website or "not in the document"))
    if website is None:
        print('::warning::%s has no "## %s". The website stays as it is in the store.'
              % (doc_path.as_posix(), lf.WEBSITE))
    for slot, files in sets.items():
        print("  %-22s %d pictures" % (slot, len(files)))
    cut = lf.wrapped_lines(texts["fullDescription"])
    if cut:
        print("::warning::%d lines of the full description end in the middle of a sentence. "
              "Google shows every line break, so write each paragraph on one line." % cut)
    if args.offline:
        return 0

    try:
        run(play_edit.session(), args.package, args.mode, texts, website, sets,
            args.in_review, args.not_sent_for_review)
    except play_edit.PlayError as e:
        play_images.fail(str(e) + ("" if e.unsure else "\n\nNothing was sent."))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
