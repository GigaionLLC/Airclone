#!/usr/bin/env python3
"""The Microsoft Store listing, read from this repo and put into a submission.

tool/store_submit.py uses this to send the texts of
docs/store/windows/listing-en-US.md and the pictures of
docs/store/windows/screenshots/. Everything here works on ONE listing (the
`baseListing` of one language). It never sees the price, the packages or the
other languages, so it cannot change them.

Run it alone to check the files. No network, no credentials (CI does this):

    python tool/msstore_listing.py

Field names and limits come from Microsoft's own pages, read 2026-12-23:
  * learn.microsoft.com/windows/uwp/monetize/manage-app-submissions
    ("Base listing resource", "Image resource")
  * learn.microsoft.com/windows/apps/publish/publish-your-app/msix/
    add-and-edit-store-listing-info, add-additional-information,
    screenshots-and-images

THE THREE ADDRESSES (website, support, privacy policy) ARE A SPECIAL CASE.
Microsoft documents them as obsolete in this API: "If you set this value, it
will be ignored." They are sent, because that costs nothing, but they only
really change in Partner Center -> Properties, by hand. So nothing here ever
reports them as done.
"""
from __future__ import annotations

import argparse
import difflib
import hashlib
import os
import re
import struct
import sys
from dataclasses import dataclass, field

LANGUAGE = "en-us"
LISTING = "docs/store/windows/listing-en-US.md"
SCREENSHOTS = "docs/store/windows/screenshots"
CAPTIONS = "docs/store/windows/screenshot-captions.txt"

# heading (without a trailing "(...)") -> (API field, most characters)
TEXTS = {
    "Description": ("description", 10000),
    # The Store takes 1000, but shows only the first 270 in some places.
    "Short description": ("shortDescription", 270),
    "Copyright and trademark info": ("copyrightAndTrademarkInfo", 200),
    "Applicable license terms": ("licenseTerms", 10000),
}
# heading -> (API field, most entries, most characters in one)
LISTS = {
    "Product features": ("features", 20, 200),
    "Keywords": ("keywords", 7, 40),
}
MAX_KEYWORD_WORDS = 21  # separate words, in all keywords together
# heading -> API field. Obsolete in the API: see the note at the top.
ADDRESSES = {
    "Website address": "websiteUrl",
    "Support address": "supportContact",
    "Privacy policy address": "privacyPolicy",
}
MAX_ADDRESS = 2048
MAX_RELEASE_NOTES = 1500

SCREENSHOT = "Screenshot"  # the API's imageType for a desktop screenshot
MAX_SCREENSHOTS = 10
MAX_CAPTION = 200
MAX_IMAGE_BYTES = 50 * 1024 * 1024
MIN_SIZE = (1366, 768)    # long side, short side
MAX_SIZE = (3840, 2160)

# Store policy 10.2.4.1: software the app depends on is named in the first two
# lines of the description. Certification failed on this on 2026-07-29.
RUNTIME = re.compile(r"Visual C\+\+ runtime")

# A line that git leaves behind when a merge was not finished.
CONFLICT = re.compile(r"^(<{7}|\|{7}|>{7})( .*)?$|^={7}$", re.M)


class ListingError(Exception):
    """The files cannot be sent as they are. The message lists every reason."""


@dataclass
class Picture:
    path: str
    name: str      # in the ZIP and in the submission
    caption: str


@dataclass
class Listing:
    texts: dict[str, str] = field(default_factory=dict)
    lists: dict[str, list[str]] = field(default_factory=dict)
    addresses: dict[str, str] = field(default_factory=dict)
    pictures: list[Picture] = field(default_factory=list)
    notes: list[str] = field(default_factory=list)  # worth saying, not wrong


def length(text: str) -> int:
    """Characters the way .NET counts them, never fewer than Python does."""
    return len(text.encode("utf-16-le")) // 2


def plain(text: str | None) -> str:
    """For comparing only: line ends and spaces at the ends do not matter."""
    lines = (text or "").replace("\r\n", "\n").replace("\r", "\n").split("\n")
    return "\n".join(line.rstrip() for line in lines).strip()


# -- Reading the files --------------------------------------------------------


def conflict(text: str) -> str | None:
    """What to say when a file holds an unfinished merge, else None."""
    found = CONFLICT.search(text)
    if not found:
        return None
    line = text.count("\n", 0, found.start()) + 1
    return f"line {line} is left over from a merge conflict: {found.group(0)!r}"


def blocks(doc: str) -> dict[str, str | None]:
    """{heading: the first fenced block after it} for every `## ` heading.

    None when the heading has no complete block before the next heading. A
    trailing "(up to 7)" is not part of the name.

    A block that holds a heading or the start of another block has lost its own
    end. Everything up to the next ``` would go to customers, so it is refused.
    """
    out: dict[str, str | None] = {}
    heading = None
    inside: list[str] | None = None
    for line in doc.splitlines():
        if inside is not None:
            if line.strip() == "```":
                if out.get(heading) is None:
                    out[heading] = "\n".join(inside).strip("\n")
                inside = None
            elif line.startswith(("## ", "```")):
                raise ListingError(f'the block under "## {heading}" runs into {line!r}: '
                                   "its closing ``` is missing")
            else:
                inside.append(line)
        elif line.startswith("```"):
            inside = []
        elif line.startswith("## "):
            heading = re.sub(r"\s*\([^()]*\)\s*$", "", line[3:]).strip()
            if heading in out:
                raise ListingError(f'the heading "## {heading}" is there twice')
            out[heading] = None
    if inside is not None:
        raise ListingError(f'the block under "## {heading}" has no closing ```')
    return out


def read_texts(doc: str, listing: Listing) -> list[str]:
    """Fill `listing` from the file; return what is wrong with it."""
    unfinished = conflict(doc)
    if unfinished:
        return [unfinished]
    try:
        found = blocks(doc)
    except ListingError as e:
        return [str(e)]
    bad = []

    def block(heading: str) -> str | None:
        if heading not in found:
            bad.append(f'the heading "## {heading}" is missing')
            return None
        if not (found[heading] or "").strip():
            bad.append(f'"## {heading}" has no text in a fenced block below it')
            return None
        return found[heading]

    for heading, (name, most) in TEXTS.items():
        text = block(heading)
        if text is None:
            continue
        if length(text) > most:
            bad.append(f'"## {heading}" has {length(text)} characters, {most} is the limit')
        listing.texts[name] = text

    for heading, (name, entries, most) in LISTS.items():
        text = block(heading)
        if text is None:
            continue
        items = [line.strip() for line in text.splitlines() if line.strip()]
        if len(items) > entries:
            bad.append(f'"## {heading}" has {len(items)} lines, {entries} is the limit')
        for item in items:
            if length(item) > most:
                bad.append(f'"## {heading}": {item!r} has {length(item)} characters, '
                           f"{most} is the limit")
        if len({i.casefold() for i in items}) != len(items):
            bad.append(f'"## {heading}" has the same line twice')
        listing.lists[name] = items
    words = " ".join(listing.lists.get("keywords", [])).split()
    if len(words) > MAX_KEYWORD_WORDS:
        bad.append(f'"## Keywords" uses {len(words)} words, '
                   f"{MAX_KEYWORD_WORDS} is the limit")

    first_two = listing.texts.get("description", "").split("\n")[:2]
    if "description" in listing.texts and not any(RUNTIME.search(l) for l in first_two):
        bad.append("the first two lines of the description do not say that the Visual C++ "
                   "runtime is included (Store policy 10.2.4.1 failed us on this)")

    for heading, name in ADDRESSES.items():
        # Not refused when missing: the API ignores these, so nothing depends
        # on them. A block that is there must be right.
        if heading not in found:
            listing.notes.append(f'"## {heading}" is not in the file')
            continue
        text = block(heading)
        if text is None:
            continue
        if not re.fullmatch(r"https://[^\s/]+\.[^\s/]+(/\S*)?", text.strip()):
            bad.append(f'"## {heading}" is not one https:// address: {text!r}')
        elif length(text.strip()) > MAX_ADDRESS:
            bad.append(f'"## {heading}" is longer than {MAX_ADDRESS} characters')
        listing.addresses[name] = text.strip()
    return bad


def png_size(data: bytes) -> tuple[int, int] | None:
    if len(data) < 24 or data[:8] != b"\x89PNG\r\n\x1a\n" or data[12:16] != b"IHDR":
        return None
    return struct.unpack(">II", data[16:24])


def read_captions(path: str) -> dict[str, str]:
    out = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            if line.strip() and not line.startswith("#"):
                name, _, caption = line.partition("|")
                out[name.strip()] = caption.strip()
    return out


def read_pictures(folder: str, captions_file: str, listing: Listing) -> list[str]:
    if not os.path.isdir(folder):
        return [f"the folder {folder} is missing"]
    if not os.path.isfile(captions_file):
        return [f"the file {captions_file} is missing"]
    with open(captions_file, encoding="utf-8") as f:
        unfinished = conflict(f.read())
    if unfinished:
        return [f"{captions_file}: {unfinished}"]
    captions = read_captions(captions_file)
    names = sorted(n for n in os.listdir(folder)
                   if os.path.isfile(os.path.join(folder, n)) and not n.startswith("."))
    bad = [f"{n}: the Store takes only .png screenshots" for n in names
           if re.search(r"\.(jpe?g|gif|webp|bmp|tiff?)$", n, re.I)]
    names = [n for n in names if n.lower().endswith(".png")]
    if not names:
        bad.append(f"no .png in {folder}: the Store needs at least one screenshot")
    if len(names) > MAX_SCREENSHOTS:
        bad.append(f"{len(names)} screenshots in {folder}, {MAX_SCREENSHOTS} is the limit")
    for name in names:
        path = os.path.join(folder, name)
        with open(path, "rb") as f:
            data = f.read()
        size = png_size(data)
        if not re.fullmatch(r"[A-Za-z0-9._-]+", name):
            bad.append(f"{name}: use only letters, digits, dot, - and _ in the name")
        if size is None:
            bad.append(f"{name}: not a PNG picture")
        elif not (MIN_SIZE[0] <= max(size) <= MAX_SIZE[0]
                  and MIN_SIZE[1] <= min(size) <= MAX_SIZE[1]):
            bad.append(f"{name}: {size[0]}x{size[1]} pixels, the Store takes "
                       f"{MIN_SIZE[0]}x{MIN_SIZE[1]} to {MAX_SIZE[0]}x{MAX_SIZE[1]}")
        if len(data) > MAX_IMAGE_BYTES:
            bad.append(f"{name}: larger than 50 MB")
        caption = captions.get(name, "")
        if not caption:
            bad.append(f"{name}: no caption in {captions_file}")
        elif length(caption) > MAX_CAPTION:
            bad.append(f"{name}: the caption has {length(caption)} characters, "
                       f"{MAX_CAPTION} is the limit")
        # Part of the content's hash in the name: a changed picture is always a
        # new file for the Store, and an unchanged one can be recognised.
        stem, ext = os.path.splitext(name)
        digest = hashlib.sha256(data).hexdigest()[:10]
        listing.pictures.append(
            Picture(path, f"{LANGUAGE}-{stem}-{digest}{ext.lower()}", caption))
    return bad


def load(listing_file: str = LISTING, folder: str = SCREENSHOTS,
         captions_file: str = CAPTIONS) -> Listing:
    """Read and check everything. Raises ListingError with every problem found."""
    listing = Listing()
    if os.path.isfile(listing_file):
        with open(listing_file, encoding="utf-8") as f:
            bad = [f"{listing_file}: {b}" for b in read_texts(f.read(), listing)]
    else:
        bad = [f"{listing_file} is missing"]
    bad += read_pictures(folder, captions_file, listing)
    if bad:
        raise ListingError("the Store listing cannot be sent:\n  - " + "\n  - ".join(bad))
    return listing


# -- Putting it into a submission ---------------------------------------------


def find_language(listings: dict | None) -> str | None:
    """The key of the English (United States) listing, however it is written."""
    return next((k for k in listings or {} if k.lower() == LANGUAGE), None)


def screenshots(base: dict) -> list[dict]:
    """The desktop screenshots that are (or will be) on the listing."""
    return [i for i in base.get("images") or []
            if i.get("imageType") == SCREENSHOT and i.get("fileStatus") != "PendingDelete"]


def same_pictures(base: dict, listing: Listing) -> bool:
    return ([(i.get("fileName"), plain(i.get("description"))) for i in screenshots(base)]
            == [(p.name, plain(p.caption)) for p in listing.pictures])


def apply(base: dict, listing: Listing) -> list[Picture]:
    """Change one baseListing in place. Returns the pictures the ZIP must hold.

    Fields that are not ours (title, hardware, logos, other screenshot types)
    stay as they are. An old screenshot has to stay in the list, marked
    PendingDelete: one that is merely left out remains in the Store.
    """
    base.update(listing.texts)
    base.update({k: list(v) for k, v in listing.lists.items()})
    base.update(listing.addresses)
    if same_pictures(base, listing):
        return []
    old = base.get("images") or []
    for image in old:
        if image.get("imageType") == SCREENSHOT:
            image["fileStatus"] = "PendingDelete"
    base["images"] = [
        {"fileName": p.name, "fileStatus": "PendingUpload",
         "description": p.caption, "imageType": SCREENSHOT}
        for p in listing.pictures
    ] + old
    return list(listing.pictures)


def pictures_by_type(base: dict) -> dict[str, list[tuple]]:
    """{image type: its pictures, in order}, without those marked for deletion."""
    out: dict[str, list[tuple]] = {}
    for i in base.get("images") or []:
        if i.get("fileStatus") != "PendingDelete":
            out.setdefault(str(i.get("imageType")), []).append(
                (i.get("fileName"), plain(i.get("description"))))
    return out


def differences(sent: dict, now: dict) -> list[str]:
    """What one baseListing lost or changed between our request and the
    read-back. Empty means all is well.

    Every text and list that was sent must be there, not only the ones we set,
    so this holds for the other languages too. Left out: the addresses (the API
    ignores them) and fields that were sent empty (nothing to lose).
    """
    out = []
    for name, value in sent.items():
        if name in ADDRESSES.values() or not value:
            continue
        have = now.get(name)
        if isinstance(value, str):
            if not isinstance(have, str) or plain(have) != plain(value):
                out.append(f"{name} is not the text that was sent")
        elif isinstance(value, list) and all(isinstance(v, str) for v in value):
            if [plain(str(v)) for v in have or []] != [plain(v) for v in value]:
                out.append(f"{name} are {have}, not the {len(value)} that were sent")
    want_pictures, have_pictures = pictures_by_type(sent), pictures_by_type(now)
    for kind in sorted(want_pictures.keys() | have_pictures.keys()):
        want, have = want_pictures.get(kind, []), have_pictures.get(kind, [])
        if want != have:
            out.append(f"the {kind} pictures are {[n for n, _ in have]}, sent were "
                       f"{[n for n, _ in want]} (names, order and captions must match)")
    return out


def compare(name: str, old: str | None, new: str) -> list[str]:
    """Lines for a person: one text, live against new."""
    if plain(old) == plain(new):
        return [f"  {name}: no change"]
    diff = difflib.unified_diff(plain(old).split("\n"), plain(new).split("\n"),
                                lineterm="", n=0)
    return [f"  {name}: CHANGES ({length(plain(old))} -> {length(plain(new))} characters)"] + [
        f"    {line}" for line in list(diff)[2:] if not line.startswith("@@")]


def describe(live: dict, listing: Listing) -> list[str]:
    """Lines for a person: the whole listing, live against new."""
    out = []
    for name, new in listing.texts.items():
        out += compare(name, live.get(name), new)
    for name, items in listing.lists.items():
        out += compare(name, "\n".join(live.get(name) or []), "\n".join(items))
    if same_pictures(live, listing):
        out.append(f"  screenshots: no change ({len(listing.pictures)})")
    else:
        out.append("  screenshots: ALL REPLACED")
        out += [f"    -{i.get('fileName')} | {i.get('description')}" for i in screenshots(live)]
        out += [f"    +{p.name} | {p.caption}" for p in listing.pictures]
    return out + address_lines(listing)


def address_lines(listing: Listing) -> list[str]:
    if not listing.addresses:
        return []
    return ["  BY HAND, if not done yet: Partner Center -> Properties. Microsoft ignores these "
            "in the API:"] + [f"    {name}: {url}" for name, url in listing.addresses.items()]


def main() -> int:
    for stream in (sys.stdout, sys.stderr):  # AGENT.md rule 12
        try:
            stream.reconfigure(encoding="utf-8", errors="replace")
        except (AttributeError, ValueError):
            pass
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--listing", default=LISTING)
    ap.add_argument("--screenshots", default=SCREENSHOTS)
    ap.add_argument("--captions", default=CAPTIONS)
    args = ap.parse_args()
    try:
        listing = load(args.listing, args.screenshots, args.captions)
    except ListingError as e:
        print(f"::error::{e}", file=sys.stderr)
        return 1
    for name, value in listing.texts.items():
        print(f"{name}: {length(value)} characters")
    for name, items in listing.lists.items():
        print(f"{name}: {len(items)}")
    for name, url in listing.addresses.items():
        print(f"{name}: {url} (by hand in Partner Center -> Properties)")
    for p in listing.pictures:
        print(f"{os.path.basename(p.path)} | {p.caption}")
    for note in listing.notes:
        print(f"note: {note}")
    print("the Microsoft Store listing can be sent")
    return 0


if __name__ == "__main__":
    sys.exit(main())
