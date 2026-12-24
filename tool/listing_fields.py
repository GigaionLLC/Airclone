#!/usr/bin/env python3
"""Read one field of a store listing document (docs/store/**/listing*.md).

Used by tool/play_listing.py and tool/asc_listing.py, so a heading means the same
to both. The convention: a field is the FIRST fenced block after its heading, and
the heading is a level-2 heading spelled exactly, with an optional note in round
brackets behind it ("## Description (4,000 max)").

These texts go to a public store page, so nothing is guessed: a heading that is
missing, there twice or spelled almost right, and a block that is missing, empty
or too long, all raise ListingError with a sentence that says what to repair.
"""

from __future__ import annotations

import difflib
import re

WEBSITE = "Website address"
SUPPORT = "Support address"
PRIVACY = "Privacy policy address"

# No store documents a limit for addresses. 255 is what the forms take.
MAX_ADDRESS = 255


class ListingError(Exception):
    """The document can't be sent as it is. The text says why."""


def length(text: str) -> int:
    """Characters as the stores count them: UTF-16 units, so an emoji is two.

    For ordinary text this is len(). Where the two differ this one is larger, so
    a text is refused here rather than by the store.
    """
    return len(text.encode("utf-16-le")) // 2


def _headings(doc: str) -> list[tuple[int, int, str]]:
    """(line number, level, text) of every heading that is not inside a block."""
    found, fenced = [], False
    for n, line in enumerate(doc.split("\n")):
        if line.startswith("```"):
            fenced = not fenced
        elif not fenced:
            m = re.match(r"(#{1,6})\s+(.*?)\s*$", line)
            if m:
                found.append((n, len(m.group(1)), m.group(2)))
    return found


def _bare(heading: str) -> str:
    """A heading without its note, for "is this the one, spelled wrong?"."""
    return re.sub(r"[^a-z0-9]+", " ", re.sub(r"\(.*", "", heading).lower()).strip()


def section(doc: str, name: str) -> str | None:
    """The text under "## name", up to the next heading of level 1 or 2.

    None when the document has no such heading at all.
    """
    doc = doc.replace("\r\n", "\n")
    lines, heads = doc.split("\n"), _headings(doc)
    exact = re.compile(re.escape(name) + r"\s*(\(.*)?$")
    hits = [n for n, level, text in heads if level == 2 and exact.match(text)]
    if len(hits) > 1:
        raise ListingError('"## %s" is there %d times (lines %s); it must be there once'
                           % (name, len(hits), ", ".join(str(n + 1) for n in hits)))
    if not hits:
        for n, level, text in heads:
            if _bare(text) == _bare(name):
                raise ListingError('line %d says "%s %s"; it must be exactly "## %s"'
                                   % (n + 1, "#" * level, text, name))
        return None
    end = next((n for n, level, _ in heads if n > hits[0] and level <= 2), len(lines))
    return "\n".join(lines[hits[0] + 1:end])


def blocks(text: str) -> list[str]:
    """Every fenced block in `text`."""
    found: list[str] = []
    current: list[str] | None = None
    for line in text.split("\n"):
        if line.startswith("```"):
            if current is None:
                current = []
            else:
                found.append("\n".join(current).strip("\n"))
                current = None
        elif current is not None:
            current.append(line)
    if current is not None:
        raise ListingError("a block is opened with ``` and never closed")
    return found


def field(doc: str, name: str, limit: int, *, after: str | None = None) -> str:
    """The text of a field that must be there. `after`: a marker inside the part."""
    part = section(doc, name)
    if part is None:
        raise ListingError('the document has no heading "## %s"' % name)
    if after is not None:
        if after not in part:
            raise ListingError('under "## %s" the marker "%s" is missing' % (name, after))
        part = part[part.index(after) + len(after):]
    found = blocks(part)
    if not found:
        raise ListingError('under "## %s" there is no block between ``` lines' % name)
    text = found[0]
    if not text.strip():
        raise ListingError('the block under "## %s" is empty' % name)
    if length(text) > limit:
        raise ListingError('"%s" has %d characters, the limit is %d'
                           % (name, length(text), limit))
    return text


def line_field(doc: str, name: str, limit: int, *, after: str | None = None) -> str:
    """A field the store shows on one line."""
    text = field(doc, name, limit, after=after)
    if "\n" in text:
        raise ListingError('"%s" must be one line' % name)
    if text != text.strip():
        raise ListingError('"%s" begins or ends with a space' % name)
    return text


def address(doc: str, name: str) -> str | None:
    """An https address, or None when the document doesn't have the heading.

    A document without the heading is an older one. Its caller leaves what is in
    the store alone and says so. A heading without a proper address is a mistake.
    """
    if section(doc, name) is None:
        return None
    text = line_field(doc, name, MAX_ADDRESS)
    if not re.fullmatch(r"https://[a-z0-9-]+(\.[a-z0-9-]+)+(/[^\s\"'<>\\]*)?", text):
        raise ListingError('"%s" is not a plain https address: %s' % (name, text))
    return text


def wrapped_lines(text: str) -> int:
    """How many lines look cut by an editor: the sentence goes on in the next line.

    The stores show a line break exactly where the text has one, so a paragraph
    that is wrapped at 80 characters in the document is a narrow column there.
    """
    lines = text.split("\n")
    return sum(1 for a, b in zip(lines, lines[1:])
               if len(a) >= 50 and re.match(r"\s*[a-z(]", b))


def show_change(name: str, old: str | None, new: str) -> bool:
    """Print what changes in one field. True when something does."""
    old = (old or "").replace("\r\n", "\n")
    if old == new:
        print("  %s: the same (%d characters)" % (name, length(new)))
        return False
    print("  %s: %d -> %d characters" % (name, length(old), length(new)))
    if "\n" in old or "\n" in new:
        for line in difflib.unified_diff(old.split("\n"), new.split("\n"), lineterm="", n=0):
            if not line.startswith(("---", "+++", "@@")):
                print("    %s" % line)
    else:
        print("    - %s" % (old or "(empty)"))
        print("    + %s" % new)
    return True
