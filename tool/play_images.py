#!/usr/bin/env python3
"""Upload Play Store listing images - including the Android TV set.

The repo already holds the screenshots and graphics under docs/store/play/, and
they were being retyped into the Console by hand. The API takes them directly,
so the documents stay the source of truth.

    # What is up there now?
    python tool/play_images.py --package com.example.app --report

    # Send the TV set (replacing whatever is there - Play APPENDS otherwise)
    python tool/play_images.py --package com.example.app \
        --type tvScreenshots --dir docs/store/play/tv --replace --apply

Image types Play accepts: phoneScreenshots, sevenInchScreenshots,
tenInchScreenshots, tvScreenshots, wearScreenshots, tvBanner, icon,
featureGraphic.

--replace matters. Play ADDS an uploaded image to the set rather than
overwriting it, so running this twice without --replace leaves duplicates in the
listing - the same trap the App Store screenshot tool has.

To send the texts and the four screenshot sets together, use tool/play_listing.py.

--apply SENDS the change to Google's review, it doesn't leave a draft. While
something else of the app is in review it refuses (tool/play_edit.py says why).

Credentials come from GOOGLE_APPLICATION_CREDENTIALS (a service-account JSON
with access to the app), same as tool/play_tracks.py.
"""

from __future__ import annotations

import argparse
import pathlib
import sys
# Windows runners default stdout to cp1252, and a character outside it kills the
# script mid-run - store_submit.py died that way once and left a half-created
# Store submission behind. Every other script in tool/ carries this.
for _s in (sys.stdout, sys.stderr):
    try:
        _s.reconfigure(encoding="utf-8", errors="replace")
    except (AttributeError, ValueError):
        pass

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import picture_alpha  # noqa: E402
import play_edit  # noqa: E402

TYPES = (
    "phoneScreenshots",
    "sevenInchScreenshots",
    "tenInchScreenshots",
    "tvScreenshots",
    "wearScreenshots",
    "tvBanner",
    "icon",
    "featureGraphic",
)

# Checked here so the failure names the file rather than arriving as an opaque 400
# halfway through a batch. The shapes are what Google's help asks for on each device.
# The same page allows up to 2.3 times as long as wide in general, but only 16:9 and
# 9:16 can be used where Google recommends apps. So a raw phone screenshot (1080x2400)
# is refused here on purpose:
# shape, then the shortest and the longest a side may be, width and height apart.
LANDSCAPE, EITHER = "16:9", "16:9 or 9:16"
RULES = {
    "phoneScreenshots": (EITHER, 320, 320, 3840, 3840),
    "sevenInchScreenshots": (EITHER, 320, 320, 3840, 3840),
    "tenInchScreenshots": (EITHER, 1080, 1080, 3840, 3840),
    "tvScreenshots": (LANDSCAPE, 1280, 720, 3840, 2160),
    "tvBanner": (LANDSCAPE, 1280, 720, 1280, 720),
}

# How many pictures a slot takes, least and most. From "Add preview assets to
# showcase your app" in Play Console Help (read 2026-12-23): 2 to 8 for phones, at
# least 4 for tablets, at least 1 for TV, at most 8 for each kind of device.
COUNTS = {
    "phoneScreenshots": (2, 8),
    "sevenInchScreenshots": (4, 8),
    "tenInchScreenshots": (4, 8),
    "tvScreenshots": (1, 8),
    "wearScreenshots": (1, 8),
    "tvBanner": (1, 1),
    "icon": (1, 1),
    "featureGraphic": (1, 1),
}

# 8 MB for a screenshot, in the same help page.
MAX_BYTES = 8 * 1000 * 1000


def fail(msg: str) -> None:
    print(f"error: {msg}", file=sys.stderr)
    raise SystemExit(1)


def image_size(path: pathlib.Path) -> tuple[int, int]:
    """Width/height of a PNG or JPEG, without a Pillow dependency in CI."""
    data = path.read_bytes()
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return int.from_bytes(data[16:20], "big"), int.from_bytes(data[20:24], "big")
    if data[:2] == b"\xff\xd8":  # JPEG: walk the segments to SOFn
        i = 2
        while i < len(data) - 9:
            if data[i] != 0xFF:
                i += 1
                continue
            marker = data[i + 1]
            if marker in (0xC0, 0xC1, 0xC2, 0xC3):
                return (
                    int.from_bytes(data[i + 7 : i + 9], "big"),
                    int.from_bytes(data[i + 5 : i + 7], "big"),
                )
            i += 2 + int.from_bytes(data[i + 2 : i + 4], "big")
    fail(f"{path.name}: not a PNG or JPEG Play will accept")
    raise AssertionError("unreachable")


def verify(path: pathlib.Path, image_type: str) -> str:
    rule = RULES.get(image_type)
    w, h = image_size(path)
    note = f"{w}x{h}"
    if rule is None:
        return note
    ratio, min_w, min_h, max_w, max_h = rule
    # 16:9 to within a pixel of rounding.
    if abs(w * 9 - h * 16) > 16 and (ratio == LANDSCAPE or abs(h * 9 - w * 16) > 16):
        fail(f"{path.name} is {w}x{h}; {image_type} must be {ratio}, "
             "the shape Google's help asks for on this device")
    if w < min_w or h < min_h:
        fail(f"{path.name} is {w}x{h}; {image_type} minimum is {min_w}x{min_h}")
    if w > max_w or h > max_h:
        fail(f"{path.name} is {w}x{h}; {image_type} maximum is {max_w}x{max_h}")
    return note


def pictures(folder: pathlib.Path, image_type: str, whole: bool = True) -> list[pathlib.Path]:
    """The pictures of one slot in the order they are shown, all checked.

    `whole`: they are the whole set. Otherwise they are added to one, and one is enough.
    """
    if not folder.is_dir():
        fail(f"{image_type}: there is no folder {folder}")
    files = sorted((p for p in folder.iterdir() if p.suffix.lower() in (".png", ".jpg", ".jpeg")),
                   key=lambda p: p.name)
    least, most = COUNTS[image_type]
    if not whole:
        least = 1
    if not least <= len(files) <= most:
        fail(f"{folder} has {len(files)} picture(s); {image_type} needs "
             + (f"exactly {least}" if least == most else f"{least} to {most}"))
    for p in files:
        verify(p, image_type)
        if image_type.endswith("Screenshots") and p.stat().st_size > MAX_BYTES:
            fail(f"{p.name} has {p.stat().st_size} bytes; Google takes at most {MAX_BYTES}")
        if image_type != "icon" and p.read_bytes()[:4] == b"\x89PNG":  # an icon may be round
            try:
                if picture_alpha.see_through(p.read_bytes()):
                    fail(f"{p.name} is see-through somewhere; Google takes no transparency here")
            except ValueError as e:
                fail(f"{p.name}: {e}")
    return files


def replace_set(edit: play_edit.Edit, language: str, image_type: str,
                files: list[pathlib.Path], clear: bool = True) -> bool:
    """Put `files` into the slot, in order. `clear` empties it first.

    False when Google then lists them in another order.
    """
    path = f"/listings/{language}/{image_type}"
    if clear:
        edit.delete(path, "images.deleteall")
        print("  cleared the existing set")
    sent = []
    for p in files:
        mime = "image/png" if p.suffix.lower() == ".png" else "image/jpeg"
        sent.append(edit.upload(path, p.read_bytes(), mime, f"images.upload {p.name}")
                    .get("image", {}).get("id"))
        print(f"  uploaded {p.name}")
    if clear:
        # Ask what is really in the slot now, instead of trusting the answers.
        there = [i.get("id") for i in edit.get(path, "images.list").get("images", [])]
        if sorted(map(str, there)) != sorted(map(str, sent)):
            raise play_edit.PlayError(
                f"{image_type}: sent {len(sent)} picture(s), but the slot holds {len(there)}")
        return there == sent
    return True


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--package", required=True, help="applicationId")
    ap.add_argument("--language", default="en-US")
    ap.add_argument("--type", dest="image_type", choices=TYPES)
    ap.add_argument("--dir", help="directory of images, uploaded in sorted order")
    ap.add_argument("--replace", action="store_true", help="clear the set first")
    ap.add_argument("--apply", action="store_true", help="without this, dry run")
    ap.add_argument("--report", action="store_true", help="list what is live")
    ap.add_argument("--in-review", choices=sorted(play_edit.IN_REVIEW), default="refuse",
                    help="what to do when other changes are in review now")
    args = ap.parse_args()

    if not args.report and not (args.image_type and args.dir):
        fail("need --type and --dir (or --report)")

    # Everything that can be wrong on this side is found before Google is asked.
    files = [] if args.report else pictures(pathlib.Path(args.dir), args.image_type,
                                             whole=args.replace)
    if files:
        print(f"{args.image_type} <- {args.dir}")
        for p in files:
            print(f"  {p.name:34} {verify(p, args.image_type)}")
        if not args.apply:
            print(f"\ndry run - {len(files)} image(s) would be uploaded"
                  f"{' after clearing the set' if args.replace else ''}."
                  " Pass --apply to send.")
            return 0

    try:
        with play_edit.opened(play_edit.session(), args.package) as edit:
            if args.report:
                for t in TYPES:
                    found = edit.get(f"/listings/{args.language}/{t}", "images.list")
                    print(f"  {t:22} {len(found.get('images', []))}")
                return 0
            if not replace_set(edit, args.language, args.image_type, files, clear=args.replace):
                print(f"::warning::Google lists the {args.image_type} in another order than they"
                      " were sent. Look at the order in Play Console.")
            edit.commit(args.in_review)
            print("committed: Google has it for review")
    except play_edit.PlayError as e:
        fail(str(e) + ("" if e.unsure else "\n\nNothing was sent."))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
