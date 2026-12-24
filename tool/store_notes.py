"""Which "What's new" text a store gets, and whether it is about this version.

One short text goes to every store. A store can have a file of its own beside it,
which is sent instead: macOS Style is news on a Mac and not on a phone. Such a file
stays until somebody deletes it, so without a check the next version would go out
with the news of this one. docs/store/store-release-notes.md has the rules.

Used by asc_listing.py and store_submit.py. publish-play.yml copies COMMON by itself.
"""
from __future__ import annotations

import os
import re

COMMON = "docs/store/store-release-notes.txt"
OWN = {
    "IOS": "docs/store/store-release-notes-ios.txt",
    "MAC_OS": "docs/store/store-release-notes-mac.txt",
    "WINDOWS": "docs/store/store-release-notes-windows.txt",
}


def source(store: str) -> str:
    """The file for `store`, a key of OWN: its own one when it is there."""
    own = OWN[store]
    return own if os.path.exists(own) else COMMON


def named_version(text: str) -> str | None:
    """The version in the first line: "Airclone 1.2.1 for iPhone" is 1.2.1."""
    lines = text.strip().splitlines()
    found = re.search(r"\bAirclone (\d+(?:\.\d+)+)", lines[0]) if lines else None
    return found.group(1) if found else None


def problem(text: str, path: str, version: str) -> str | None:
    """Why `text` from `path` can't go out with `version`, or None.

    The common text may name no version ("Bug fixes and improvements." fits all of
    them). A file of one store has to: nothing else would show that it is old.
    """
    named = named_version(text)
    if named == version:
        return None
    if named:
        return ("%s is about Airclone %s and this is %s. Write it anew%s"
                % (path, named, version, ", or delete it" if path in OWN.values() else ""))
    if path in OWN.values():
        return '%s has to begin with "Airclone %s", so that an old one is noticed' % (path, version)
    return None
