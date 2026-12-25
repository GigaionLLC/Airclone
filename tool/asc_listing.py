#!/usr/bin/env python3
"""Push the App Store listing texts from docs/store/apple/listing-en-US.md.

The listing doc is the source of truth - it carries the constraints (no "free"
claim, the rclone non-affiliation line, no console mention) and the reasoning for
each decision. Retyping that into a web form is how copy drifts from the doc that
justifies it, so this reads the doc and PATCHes App Store Connect directly.

Usage:
  python tool/asc_listing.py <key.p8> <keyid> <issuerid> <appid> [options]
  python tool/asc_listing.py --offline [--platform IOS]     only check the document

Options:
  --platform MAC_OS|IOS   which version's localization to write (default MAC_OS)
  --version X.Y.Z         pin the target version (default: the one Apple lets us edit)
  --apply                 actually send it

Without --apply it prints what it WOULD change, old and new, and changes nothing.
The iOS copy is a SEPARATE document, not a find-and-replace of the Mac one: the
iOS build has no arbitrary filesystem, so its description and review notes
describe a different app. "What's new" is docs/store/store-release-notes.txt, or
store-release-notes-ios.txt or -mac.txt beside it when that file is there. A text
that names another version than the one it would be sent to is refused.

What is sent, and from which heading (tool/listing_fields.py has the rules):

  on the version   description, keywords, promotionalText, whatsNew
                   supportUrl        "## Support address"
                   marketingUrl      "## Website address"
  on the app       privacyPolicyUrl  "## Privacy policy address"

A document with none of the three address headings leaves the addresses in the store
as they are, and the run says so. One that has only some of them is refused.

The privacy address belongs to the app, not to a version. It can only be changed
while Apple has an app info that is open for changes, which there is when a new
version has been created and not yet sent. Without one the run says so and goes on:
the address in the store stays, and the next version takes the new one.
"""
from __future__ import annotations

import os
import sys

for _s in (sys.stdout, sys.stderr):
    try:
        _s.reconfigure(encoding="utf-8", errors="replace")
    except (AttributeError, ValueError):
        pass

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import asc_api  # noqa: E402
import listing_fields as lf  # noqa: E402
import store_notes  # noqa: E402

DOCS = {"MAC_OS": "docs/store/apple/listing-en-US.md",
        "IOS": "docs/store/apple/listing-ios-en-US.md"}
# The Mac doc keeps a REJECTED keyword set for the record, and it could come
# first, so there the right one stands behind this marker.
KEYWORD_MARKER = "**Use this one**"
# In bytes, the only field Apple counts that way: an accented letter is two.
MAX_KEYWORDS = 100


def read_fields(doc: str, notes: str,
                notes_from: str = store_notes.COMMON) -> tuple[dict[str, str], str | None, list[str]]:
    """(fields of the version, privacy address, headings that are not there)."""
    keywords = lf.section(doc, "Keywords") or ""
    marked = KEYWORD_MARKER in keywords
    if not marked and len(lf.blocks(keywords)) > 1:
        raise lf.ListingError('"## Keywords" has more than one block, and none is marked %s'
                              % KEYWORD_MARKER)
    fields = {
        "description": lf.field(doc, "Description", 4000),
        "keywords": lf.line_field(doc, "Keywords", MAX_KEYWORDS,
                                  after=KEYWORD_MARKER if marked else None),
        "promotionalText": lf.line_field(doc, "Promotional text", 170),
        # REQUIRED by Apple on every update, and the one field that is per-version
        # rather than per-listing. The same short text the other stores get, unless
        # the platform has its own - docs/store/store-release-notes.md explains why.
        #
        # Apple refuses the submission without it: "English (U.S.) - What's New in
        # This Version - This field is required". Renaming a version does not carry
        # it over, so it has to be written for each one.
        "whatsNew": notes.replace("\r\n", "\n").strip(),
    }
    size = len(fields["keywords"].encode("utf-8"))
    if size > MAX_KEYWORDS:
        raise lf.ListingError('"Keywords" has %d bytes, the limit is %d. A letter with an accent '
                              'is two bytes or more' % (size, MAX_KEYWORDS))
    if not fields["whatsNew"]:
        raise lf.ListingError("%s is empty" % notes_from)
    if lf.length(fields["whatsNew"]) > 4000:
        raise lf.ListingError("%s is over 4000 characters" % notes_from)
    found = lf.addresses(doc, (lf.SUPPORT, lf.WEBSITE, lf.PRIVACY))
    for key, heading in (("supportUrl", lf.SUPPORT), ("marketingUrl", lf.WEBSITE)):
        if found[heading]:
            fields[key] = found[heading]
    return fields, found[lf.PRIVACY], [h for h, value in found.items() if not value]


def send_version(api, version: dict, fields: dict[str, str], apply: bool) -> None:
    """The texts and two addresses of the version."""
    loc = asc_api.english(
        api, "/v1/appStoreVersions/%s/appStoreVersionLocalizations" % version["id"])
    if loc is None:
        raise asc_api.AscError("the version has no en-US texts")
    live = loc["attributes"]
    changed = {k: v for k, v in fields.items() if lf.show_change(k, live.get(k), v)}
    if not apply or not changed:
        return
    now = api.call("PATCH", "/v1/appStoreVersionLocalizations/%s" % loc["id"],
                   {"data": {"id": loc["id"], "type": "appStoreVersionLocalizations",
                             "attributes": changed}})["data"]["attributes"]
    empty = [k for k in fields if not now.get(k)]
    if empty:
        raise asc_api.AscError("sent, but still empty at Apple: %s" % ", ".join(empty))
    print("  sent: %s" % ", ".join(changed))


def send_privacy(api, app: str, address: str, apply: bool) -> None:
    """The privacy address of the app, on the app info that is open for changes."""
    infos = api.call("GET", "/v1/apps/%s/appInfos?limit=50" % app)["data"]
    is_open = False
    for info in infos:
        a = info["attributes"]
        state = a.get("state") or a.get("appStoreState") or "?"
        loc = asc_api.english(api, "/v1/appInfos/%s/appInfoLocalizations" % info["id"])
        have = (loc["attributes"].get("privacyPolicyUrl") or "") if loc else ""
        if state not in asc_api.EDITABLE:
            print("  privacyPolicyUrl on the app info that is %s: %s" % (state, have or "(empty)"))
            continue
        is_open = True
        print("  the app info that is %s:" % state)
        if loc is None:
            raise asc_api.AscError("the app info has no en-US texts")
        if lf.show_change("privacyPolicyUrl", have, address) and apply:
            api.call("PATCH", "/v1/appInfoLocalizations/%s" % loc["id"],
                     {"data": {"id": loc["id"], "type": "appInfoLocalizations",
                               "attributes": {"privacyPolicyUrl": address}}})
            print("  sent: privacyPolicyUrl")
    if not is_open:
        print("  note: no app info is open for changes now, so the privacy address was left as "
              "it is. Run this again after a new version was created.")


def main(argv: list[str]) -> int:
    offline = argv[:1] == ["--offline"]
    if len(argv) < 4 and not offline:
        sys.exit(__doc__)
    opts = argv[1:] if offline else argv[4:]
    try:
        platform = asc_api.option(opts, "--platform", "MAC_OS")
        if platform not in DOCS:
            sys.exit("--platform must be one of: %s" % ", ".join(DOCS))
        # A caller that has confirmed a version - asc-submit-review.yml names the
        # exact one - must be able to say which, or the notes can land on a
        # different version than the one submitted.
        want = asc_api.option(opts, "--version")
        apply = "--apply" in opts
        with open(DOCS[platform], encoding="utf-8") as f:
            doc = f.read()
        notes_from = store_notes.source(platform)
        with open(notes_from, encoding="utf-8") as f:
            notes = f.read()
        fields, privacy, missing = read_fields(doc, notes, notes_from)
        print("Checked: %s" % DOCS[platform])
        print("  What's new comes from %s" % notes_from)
        for k, v in fields.items():
            print("  %-16s %s" % (k, v if k.endswith("Url") else "%d chars" % lf.length(v)))
        print("  %-16s %s" % ("privacyPolicyUrl", privacy or "-"))
        for heading in missing:
            print('::warning::%s has no "## %s". That address stays as it is in the store.'
                  % (DOCS[platform], heading))
        # A version that was named is checked before anything goes to Apple.
        old = store_notes.problem(notes, notes_from, want) if want else None
        if old:
            raise lf.ListingError(old)
        if offline:
            return 0

        api, app = asc_api.Api(*argv[:3]), argv[3]
        print()
        version = asc_api.pick_version(api, app, platform, want, apply)
        old = store_notes.problem(notes, notes_from, version["attributes"]["versionString"])
        if old and apply:
            raise lf.ListingError(old)
        if old:  # a report that named no version may be looking at one that is out
            print("::warning::%s" % old)
        send_version(api, version, fields, apply)
        if privacy:
            send_privacy(api, app, privacy, apply)
    except lf.ListingError as e:
        sys.exit("refusing: %s: %s" % (DOCS[platform], e))
    except asc_api.AscError as e:
        sys.exit("error: %s" % e)
    print("\ndone" if apply else "\ndry run - pass --apply to send")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
