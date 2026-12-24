#!/usr/bin/env python3
"""Upload App Store screenshots - Mac, iPhone or iPad - from docs/store/apple/.

Apple's screenshot upload is a three-step dance, not a POST:
  1. reserve  - POST /v1/appScreenshots with the file name and size; Apple replies
                with uploadOperations telling you exactly how to send the bytes
  2. upload   - PUT the bytes to each operation's URL with its headers
  3. commit   - PATCH uploaded=true with an MD5 of the file, which Apple verifies

Skipping step 3 leaves a screenshot that exists and never appears. The MD5 is a
transport checksum Apple requires, not a security claim.

Usage:
  python tool/asc_screenshots.py <key.p8> <keyid> <issuerid> <appid> [options]
  python tool/asc_screenshots.py --offline [--device ipad]     only check the files

Options:
  --device mac|iphone|ipad   which screenshot SET to fill (default mac)
  --replace                  delete the set's existing screenshots first. Apple
                             does not overwrite by filename, so without this a
                             set that already holds other pictures is refused.
  --version X.Y.Z            pin the target version (default: the one Apple lets us
                             edit)
  --dir <path>               override the directory for that device
  --apply                    actually upload

Every .png of the folder is sent, in the order of the names, so 01-, 02- ... is the
order in the store. Sizes and number are checked before anything is deleted. A set
that holds exactly these pictures already is left alone, so a second run is free and
a run that broke off is repaired by running it again. At the end the order is set and
read back, and the run waits until Apple has processed every picture.

Apple wants one set per display type, and iPhone and iPad are SEPARATE sets on
the same iOS version - not one set holding both sizes. Without --apply it says
what it would do and changes nothing.

Apple calls these calls deprecated since version 4.5.1 of its API and points to the
"App Asset Library". They still work; no end date is given (read 2026-12-23).
"""
from __future__ import annotations

import hashlib
import os
import sys
import time
import urllib.request

for _s in (sys.stdout, sys.stderr):
    try:
        _s.reconfigure(encoding="utf-8", errors="replace")
    except (AttributeError, ValueError):
        pass

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import asc_api  # noqa: E402
import picture_alpha  # noqa: E402
from asc_api import AscError  # noqa: E402

# Apple wants one screenshot SET per display type, and iPhone and iPad are
# separate sets on the same iOS version - not one set with mixed sizes. Mac has
# exactly one. `--device` picks which; the directory follows from it, so the
# shots for each device live somewhere obvious rather than in one soup.
DEVICES = {
    "mac": ("MAC_OS", "APP_DESKTOP", "docs/store/apple/mac/store-ready"),
    "iphone": ("IOS", "APP_IPHONE_67", "docs/store/apple/ios/iphone"),
    "ipad": ("IOS", "APP_IPAD_PRO_3GEN_129", "docs/store/apple/ios/ipad"),
}
# App Store Connect Help, "Screenshot specifications" (read 2026-12-23). Upright;
# a phone or tablet picture may also lie on its side.
SIZES = {
    "mac": ((1280, 800), (1440, 900), (2560, 1600), (2880, 1800)),
    "iphone": ((1260, 2736), (1290, 2796), (1320, 2868)),
    "ipad": ((2064, 2752), (2048, 2732)),
}
MOST = 10
# How long Apple may take to process a picture. Usually it is seconds.
PATIENCE = 300


def png_size(path: str) -> tuple[int, int]:
    with open(path, "rb") as f:
        head = f.read(24)
    if head[:8] != b"\x89PNG\r\n\x1a\n":
        raise AscError("%s is not a PNG picture" % os.path.basename(path))
    return int.from_bytes(head[16:20], "big"), int.from_bytes(head[20:24], "big")


def local_shots(folder: str, device: str) -> list[str]:
    """The names of the pictures in the order of the store, all checked."""
    if not os.path.isdir(folder):
        raise AscError("there is no folder %s" % folder)
    names = sorted(f for f in os.listdir(folder) if f.lower().endswith(".png"))
    if not 1 <= len(names) <= MOST:
        raise AscError("%s has %d pictures; Apple takes 1 to %d" % (folder, len(names), MOST))
    for name in names:
        w, h = png_size(os.path.join(folder, name))
        if (w, h) not in SIZES[device] and (device == "mac" or (h, w) not in SIZES[device]):
            raise AscError("%s is %dx%d; for %s Apple takes %s" % (
                name, w, h, device, ", ".join("%dx%d" % s for s in SIZES[device])))
        with open(os.path.join(folder, name), "rb") as f:
            data = f.read()
        try:
            if picture_alpha.see_through(data):
                raise AscError("%s is see-through somewhere; Apple takes no transparency" % name)
        except ValueError as e:
            raise AscError("%s: %s" % (name, e)) from None
    return names


def md5(path: str) -> str:
    with open(path, "rb") as f:
        return hashlib.md5(f.read()).hexdigest()


def state_of(shot: dict) -> str:
    return (shot["attributes"].get("assetDeliveryState") or {}).get("state") or "?"


def in_set(api, set_id: str) -> list[dict]:
    """The pictures of a set in the order they are shown."""
    shots = {s["id"]: s for s in
             api.call("GET", "/v1/appScreenshotSets/%s/appScreenshots?limit=200" % set_id)["data"]}
    order = api.call(
        "GET", "/v1/appScreenshotSets/%s/relationships/appScreenshots?limit=200" % set_id)["data"]
    return [shots[o["id"]] for o in order if o["id"] in shots]


def is_same(live: list[dict], folder: str, names: list[str]) -> bool:
    """Does the set hold exactly these files, in this order, all fully uploaded?"""
    return ([s["attributes"].get("sourceFileChecksum") for s in live]
            == [md5(os.path.join(folder, n)) for n in names]
            and all(state_of(s) in ("COMPLETE", "UPLOAD_COMPLETE") for s in live))


def put_bytes(op: dict, blob: bytes) -> None:
    """One part of a picture, sent to where Apple said."""
    req = urllib.request.Request(op["url"], data=blob[op["offset"]:op["offset"] + op["length"]],
                                 method=op["method"])
    for h in op["requestHeaders"]:
        req.add_header(h["name"], h["value"])
    try:
        urllib.request.urlopen(req, timeout=180).close()
    except OSError as e:  # HTTPError is one too
        raise AscError("the upload of a picture failed: %s" % e) from None


def upload(api, set_id: str, folder: str, name: str, put=put_bytes) -> str:
    """Send one picture. The id Apple gave it."""
    path = os.path.join(folder, name)
    with open(path, "rb") as f:
        blob = f.read()
    shot = api.call("POST", "/v1/appScreenshots", {"data": {
        "type": "appScreenshots",
        "attributes": {"fileName": name, "fileSize": len(blob)},
        "relationships": {"appScreenshotSet": {"data": {
            "type": "appScreenshotSets", "id": set_id}}}}})["data"]
    for op in shot["attributes"]["uploadOperations"]:
        put(op, blob)
    api.call("PATCH", "/v1/appScreenshots/%s" % shot["id"], {"data": {
        "id": shot["id"], "type": "appScreenshots",
        "attributes": {"uploaded": True, "sourceFileChecksum": md5(path)}}})
    print("  sent %s" % name)
    return shot["id"]


def wait_until_done(api, set_id: str, ids: list[str], sleep=time.sleep) -> None:
    """Until Apple has processed all of them, or one failed."""
    deadline = time.monotonic() + PATIENCE
    while True:
        live = {s["id"]: s for s in in_set(api, set_id)}
        # A picture that was just sent may take a moment to be in the list.
        gone = [i for i in ids if i not in live]
        bad = [live[i] for i in ids if i in live and state_of(live[i]) == "FAILED"]
        if bad:
            why = "; ".join("%s: %s" % (
                s["attributes"].get("fileName"),
                ", ".join(str(e.get("code")) for e in
                          s["attributes"]["assetDeliveryState"].get("errors") or []) or "no reason")
                for s in bad)
            raise AscError("Apple refused a picture. %s" % why)
        if not gone and all(state_of(live[i]) == "COMPLETE" for i in ids):
            return
        if time.monotonic() > deadline:
            if gone:
                raise AscError("%d of the pictures just sent are not in the set after %d minutes. "
                               "Run it again." % (len(gone), PATIENCE // 60))
            raise AscError("Apple is still processing after %d minutes. Run it again later: "
                           "pictures that arrived are not sent twice." % (PATIENCE // 60))
        sleep(10)


def fill(api, app: str, device: str, folder: str, names: list[str], want: str | None,
         replace: bool, apply: bool, put=put_bytes, sleep=time.sleep) -> None:
    """Make the set of `device` hold exactly `names`, in this order."""
    platform, display, _ = DEVICES[device]
    version = asc_api.pick_version(api, app, platform, want, apply)
    loc = asc_api.english(
        api, "/v1/appStoreVersions/%s/appStoreVersionLocalizations" % version["id"])
    if loc is None:
        raise AscError("the version has no en-US texts, so there is no place for pictures")
    # Reuse the set if one exists; creating a second would silently split the shots.
    sets = api.call("GET", "/v1/appStoreVersionLocalizations/%s/appScreenshotSets?limit=200"
                    % loc["id"])["data"]
    sset = next((s for s in sets if s["attributes"]["screenshotDisplayType"] == display), None)
    live = in_set(api, sset["id"]) if sset else []
    print("%s holds %d now:" % (display, len(live)))
    for s in live:
        print("  %-36s %s" % (s["attributes"].get("fileName"), state_of(s)))

    if live and is_same(live, folder, names):
        print("These are the same pictures in the same order. Nothing to send.")
        if apply:
            wait_until_done(api, sset["id"], [s["id"] for s in live], sleep)
        return
    if not apply:
        print("dry run - %d would be deleted, %d uploaded. Pass --apply%s to do it."
              % (len(live), len(names), " and --replace" if live and not replace else ""))
        return
    if live and not replace:
        raise AscError("the set holds other pictures, and Apple would show the new ones beside "
                       "them. Use --replace.")

    if sset is None:
        sset = api.call("POST", "/v1/appScreenshotSets", {"data": {
            "type": "appScreenshotSets",
            "attributes": {"screenshotDisplayType": display},
            "relationships": {"appStoreVersionLocalization": {"data": {
                "type": "appStoreVersionLocalizations", "id": loc["id"]}}}}})["data"]
        print("created the %s set" % display)
    for s in live:
        api.call("DELETE", "/v1/appScreenshots/%s" % s["id"])
        print("  removed %s" % s["attributes"].get("fileName", s["id"]))
    ids = [upload(api, sset["id"], folder, name, put) for name in names]
    wait_until_done(api, sset["id"], ids, sleep)
    # Said, not assumed: the order they arrived in is usually the order they are
    # shown in, but only this call makes it so.
    api.call("PATCH", "/v1/appScreenshotSets/%s/relationships/appScreenshots" % sset["id"],
             {"data": [{"type": "appScreenshots", "id": i} for i in ids]})
    for _ in range(6):  # up to a minute, for the same reason as in wait_until_done
        final = in_set(api, sset["id"])
        if [s["id"] for s in final] == ids:
            break
        sleep(10)
    print("--- final set ---")
    for s in final:
        print("  %-36s %s" % (s["attributes"].get("fileName"), state_of(s)))
    if [s["id"] for s in final] != ids:
        raise AscError("the set does not hold exactly the pictures sent, in their order")


def main(argv: list[str]) -> int:
    offline = argv[:1] == ["--offline"]
    if len(argv) < 4 and not offline:
        sys.exit(__doc__)
    opts = argv[1:] if offline else argv[4:]
    try:
        device = asc_api.option(opts, "--device", "mac")
        if device not in DEVICES:
            sys.exit("--device must be one of: %s" % ", ".join(DEVICES))
        folder = asc_api.option(opts, "--dir", DEVICES[device][2])
        want = asc_api.option(opts, "--version")
        names = local_shots(folder, device)
        print("%s: %d pictures" % (folder, len(names)))
        for n in names:
            path = os.path.join(folder, n)
            print("  %-36s %dx%d, %d bytes" % ((n,) + png_size(path) + (os.path.getsize(path),)))
        if offline:
            return 0
        print()
        fill(asc_api.Api(*argv[:3]), argv[3], device, folder, names, want,
             "--replace" in opts, "--apply" in opts)
    except AscError as e:
        sys.exit("error: %s" % e)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
