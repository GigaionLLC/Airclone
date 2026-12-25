#!/usr/bin/env python3
"""Tests for tool/store_submit.py against an in-memory fake of the Store API.

The commit path sets the price customers pay. Its worst failure is silent: a
submission committed with the wrong pricing block publishes at the wrong price
(it published at $0 once, on 2026-08-17). So every path that decides whether a
commit happens is covered here.

Run from the repo root: python tool/test_store_submit.py
"""
from __future__ import annotations

import contextlib
import copy
import io
import os
import struct
import sys
import tempfile
import unittest
import zipfile
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import msstore_listing  # noqa: E402
import store_submit  # noqa: E402

APP = "9TEST"
API = store_submit.API
LIVE = {
    "priceId": "Base",
    "isAdvancedPricingModel": True,
    "trialPeriod": "NoFreeTrial",
    "marketSpecificPricings": {"LB": "NotAvailable"},
    "sales": [],
}
LISTINGS = {
    "en-us": {
        "baseListing": {
            "title": "Airclone",
            "description": "old text",
            "releaseNotes": "old",
            "features": ["old feature"],
            "keywords": ["old"],
            "websiteUrl": "https://old.example/",
            "images": [
                {"fileName": "old1.png", "fileStatus": "Uploaded", "id": "1",
                 "description": "Old one", "imageType": "Screenshot"},
                {"fileName": "poster.png", "fileStatus": "Uploaded", "id": "2",
                 "description": "", "imageType": "StoreLogo9x16"},
            ],
        },
        "platformOverrides": {},
    },
    "de-de": {
        "baseListing": {
            "title": "Airclone",
            "description": "alter Text",
            "releaseNotes": "alt",
            "images": [{"fileName": "de1.png", "fileStatus": "Uploaded", "id": "3",
                        "description": "", "imageType": "Screenshot"}],
        },
    },
}
LISTING_DOC = """# Listing

## Description

```
Airclone is a file manager.
The Microsoft Visual C++ runtime files are included.

More text \u2014 with a dash.
```

## Short description (<= 270 chars)

```
Short.
```

## Product features (one per line)

```
First feature
Second feature
```

## Keywords (up to 7)

```
rclone
cloud storage
```

## Website address

```
https://airclone.app/
```

## Copyright and trademark info

```
(c) Example
```

## Applicable license terms (required)

```
AGPLv3
```
"""


def png(width: int = 1920, height: int = 1080, rest: bytes = b"") -> bytes:
    return b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR" + struct.pack(">II", width, height) + rest


class Resp:
    def __init__(self, status: int = 200, body: dict | None = None):
        self.status_code = status
        self.ok = 200 <= status < 300
        self._body = body
        self.content = b"x" if body is not None else b""
        self.text = str(body)

    def json(self) -> dict:
        return self._body or {}


class FakeStore:
    """Just enough of the submission API, with every write recorded."""

    def __init__(self, live_pricing: dict | None = LIVE, live_status: int = 200,
                 readback_price: str | None = None, live_listings: dict | None = None):
        self.live_pricing = live_pricing
        self.live_status = live_status
        # None = the Store keeps whatever priceId was PUT
        self.readback_price = readback_price
        self.live_listings = LISTINGS if live_listings is None else live_listings
        self.created = False
        self.put_payload: dict | None = None
        self.committed = False
        self.pending: dict | None = None
        self.deleted: list[str] = []
        self.delete_status = [204]     # one per try; the last one repeats
        self.reads = 0                 # read-backs of our submission so far
        # called with (submission, number of this read) before we see it
        self.tamper = lambda sub, n: None
        self.create_answer: Resp | None = None  # instead of the new submission
        self.put_status = 200
        self.commit_status = 200
        self.status = {"status": "PreProcessing"}
        self.upload: bytes | None = None
        self.upload_result: Resp | BaseException = Resp(201)

    def session(self) -> "FakeStore":
        self.headers: dict = {}
        return self

    def get(self, url: str, timeout: int = 0) -> Resp:
        if url == f"{API}/applications/{APP}":
            return Resp(body={"primaryName": "Airclone",
                              "pendingApplicationSubmission": self.pending,
                              "lastPublishedApplicationSubmission": {"id": "live"}})
        if url == f"{API}/applications/{APP}/submissions/live":
            if self.live_status != 200:
                return Resp(self.live_status, {"code": "x"})
            return Resp(body={"pricing": copy.deepcopy(self.live_pricing),
                              "listings": copy.deepcopy(self.live_listings)})
        if url == f"{API}/applications/{APP}/submissions/new":
            sub = copy.deepcopy(self.put_payload)
            if self.readback_price is not None:
                sub["pricing"]["priceId"] = self.readback_price
            self.reads += 1
            self.tamper(sub, self.reads)
            return Resp(body=sub)
        if url == f"{API}/applications/{APP}/submissions/new/status":
            return Resp(body=self.status)
        if url == f"{API}/applications/{APP}/submissions/old/status":
            return Resp(body={"status": "PendingCommit"})
        raise AssertionError(f"unexpected GET {url}")

    def post(self, url: str, timeout: int = 0) -> Resp:
        if url == f"{API}/applications/{APP}/submissions":
            self.created = True
            if self.create_answer is not None:
                return self.create_answer
            return Resp(body={"id": "new", "fileUploadUrl": "https://blob/sas",
                              "applicationPackages": [{"fileName": "old.msix"}],
                              "listings": copy.deepcopy(self.live_listings),
                              "pricing": copy.deepcopy(self.live_pricing)})
        if url == f"{API}/applications/{APP}/submissions/new/commit":
            if self.commit_status != 200:
                return Resp(self.commit_status, {"code": "x"})
            self.committed = True
            return Resp(body={"status": "CommitStarted"})
        raise AssertionError(f"unexpected POST {url}")

    def put(self, url: str, json: dict, timeout: int = 0) -> Resp:
        assert url == f"{API}/applications/{APP}/submissions/new", url
        self.put_payload = copy.deepcopy(json)
        return Resp(self.put_status, {})

    def delete(self, url: str, timeout: int = 0) -> Resp:
        self.deleted.append(url)
        status = self.delete_status[min(len(self.deleted), len(self.delete_status)) - 1]
        return Resp(status, {})

    def put_blob(self, url: str, data: bytes, headers: dict, timeout: int = 0) -> Resp:
        assert url == "https://blob/sas", url
        self.upload = data
        if isinstance(self.upload_result, BaseException):
            raise self.upload_result
        return self.upload_result


class StoreSubmitTest(unittest.TestCase):
    def setUp(self) -> None:
        fd, self.pkg = tempfile.mkstemp(suffix=".msix")
        os.write(fd, b"package")
        os.close(fd)
        self.addCleanup(os.remove, self.pkg)
        fd, self.notes = tempfile.mkstemp(suffix=".txt")
        os.write(fd, "New in this release.\n".encode())
        os.close(fd)
        self.addCleanup(os.remove, self.notes)
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.shots = os.path.join(tmp.name, "screenshots")
        os.mkdir(self.shots)
        self.listing = os.path.join(tmp.name, "listing.md")
        self.captions = os.path.join(tmp.name, "captions.txt")
        self.write(self.listing, LISTING_DOC)
        self.write(self.captions, "01-one.png | One\n02-two.png | Two\n")
        for name in ("02-two.png", "01-one.png"):
            with open(os.path.join(self.shots, name), "wb") as f:
                f.write(png(rest=name.encode()))

    @staticmethod
    def write(path: str, text: str) -> None:
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)

    def run_tool(self, store: FakeStore, *flags: str) -> int | None:
        argv = ["store_submit.py", "--app-id", APP, "--package", self.pkg,
                "--poll-seconds", "1", "--release-notes", self.notes,
                "--listing", self.listing, "--screenshots", self.shots,
                "--captions", self.captions, *flags]
        self.out = io.StringIO()
        env = {"STORE_TENANT_ID": "t", "STORE_CLIENT_ID": "c", "STORE_CLIENT_SECRET": "s"}
        with mock.patch.object(sys, "argv", argv), \
             mock.patch.dict(os.environ, env), \
             mock.patch.object(store_submit, "get_token", return_value="tok"), \
             mock.patch.object(store_submit.requests, "Session", store.session), \
             mock.patch.object(store_submit.requests, "put", store.put_blob), \
             mock.patch.object(store_submit.time, "sleep"), \
             contextlib.redirect_stdout(self.out), contextlib.redirect_stderr(self.out):
            try:
                return store_submit.main()
            except SystemExit as e:
                return e.code

    def test_tier_is_the_listed_price(self) -> None:
        # $0.99 at Tier1012, +$0.10 per tier: $1.49 is the fifth step up.
        self.assertEqual(store_submit.BASE_PRICE_TIER, "Tier1017")
        self.assertIn(store_submit.BASE_PRICE_TIER, store_submit.ADVANCED_TIERS)

    def test_commit_sends_explicit_tier_and_commits(self) -> None:
        store = FakeStore()
        self.assertEqual(self.run_tool(store, "--commit"), 0)
        self.assertEqual(store.put_payload["pricing"]["priceId"], "Tier1017")
        self.assertEqual(store.put_payload["pricing"]["trialPeriod"], "NoFreeTrial")
        self.assertEqual(
            store.put_payload["listings"]["en-us"]["baseListing"]["releaseNotes"],
            "New in this release.")
        self.assertTrue(store.committed)

    def test_commit_refused_without_release_notes(self) -> None:
        store = FakeStore()
        os.truncate(self.notes, 0)
        self.assertEqual(self.run_tool(store, "--commit"), 1)
        self.assertFalse(store.committed)

    def test_commit_refused_when_readback_is_free(self) -> None:
        store = FakeStore(readback_price="Free")
        self.assertEqual(self.run_tool(store, "--commit"), 1)
        self.assertFalse(store.committed)

    def test_commit_refused_when_readback_tier_differs(self) -> None:
        store = FakeStore(readback_price="Tier1012")
        self.assertEqual(self.run_tool(store, "--commit"), 1)
        self.assertFalse(store.committed)

    def test_commit_refused_before_create_when_live_unreadable(self) -> None:
        store = FakeStore(live_status=500)
        self.assertEqual(self.run_tool(store, "--commit"), 1)
        self.assertFalse(store.created)

    def test_commit_refused_before_create_when_not_advanced(self) -> None:
        store = FakeStore(live_pricing={**LIVE, "priceId": "Tier5",
                                        "isAdvancedPricingModel": False})
        self.assertEqual(self.run_tool(store, "--commit"), 1)
        self.assertFalse(store.created)

    def test_commit_refused_when_markets_change(self) -> None:
        store = FakeStore()
        real_put = store.put

        def put(url: str, json: dict, timeout: int = 0) -> Resp:
            r = real_put(url, json, timeout)
            store.put_payload["pricing"]["marketSpecificPricings"] = {}
            return r

        store.put = put
        self.assertEqual(self.run_tool(store, "--commit"), 1)
        self.assertFalse(store.committed)

    def test_stage_never_commits(self) -> None:
        store = FakeStore(readback_price="Free")
        self.assertEqual(self.run_tool(store, "--stage"), 0)
        self.assertEqual(store.put_payload["pricing"]["priceId"], "Tier1017")
        self.assertFalse(store.committed)

    def test_dry_run_creates_nothing(self) -> None:
        store = FakeStore()
        self.assertEqual(self.run_tool(store), 0)
        self.assertFalse(store.created)
        self.assertEqual(store.deleted, [])

    # -- The listing --------------------------------------------------------

    def base(self, store: FakeStore, lang: str = "en-us") -> dict:
        return store.put_payload["listings"][lang]["baseListing"]

    def test_commit_sends_the_listing(self) -> None:
        store = FakeStore()
        self.assertEqual(self.run_tool(store, "--commit"), 0)
        base = self.base(store)
        self.assertTrue(base["description"].startswith("Airclone is a file manager.\nThe Micro"))
        self.assertEqual(base["shortDescription"], "Short.")
        self.assertEqual(base["features"], ["First feature", "Second feature"])
        self.assertEqual(base["keywords"], ["rclone", "cloud storage"])
        self.assertEqual(base["copyrightAndTrademarkInfo"], "(c) Example")
        self.assertEqual(base["licenseTerms"], "AGPLv3")
        self.assertEqual(base["websiteUrl"], "https://airclone.app/")
        self.assertEqual(base["title"], "Airclone")
        # Microsoft ignores the address in the API: never reported as done.
        self.assertIn("BY HAND", self.out.getvalue())

    def test_new_pictures_replace_the_old_ones_and_are_in_the_zip(self) -> None:
        store = FakeStore()
        self.assertEqual(self.run_tool(store, "--commit"), 0)
        images = self.base(store)["images"]
        new = [i for i in images if i["fileStatus"] == "PendingUpload"]
        self.assertEqual([i["description"] for i in new], ["One", "Two"])
        self.assertEqual({i["imageType"] for i in new}, {"Screenshot"})
        by_name = {i["fileName"]: i["fileStatus"] for i in images}
        self.assertEqual(by_name["old1.png"], "PendingDelete")
        self.assertEqual(by_name["poster.png"], "Uploaded")  # a logo is not ours to touch
        with zipfile.ZipFile(io.BytesIO(store.upload)) as z:
            self.assertEqual(set(z.namelist()),
                             {os.path.basename(self.pkg), *(i["fileName"] for i in new)})
            self.assertEqual(z.read(new[0]["fileName"]), png(rest=b"01-one.png"))

    def test_other_languages_and_everything_else_stay(self) -> None:
        store = FakeStore()
        self.assertEqual(self.run_tool(store, "--commit"), 0)
        self.assertEqual(store.put_payload["listings"]["de-de"], LISTINGS["de-de"])
        self.assertEqual({k: v for k, v in store.put_payload["pricing"].items()
                          if k != "priceId"},
                         {k: v for k, v in LIVE.items() if k != "priceId"})

    def test_same_pictures_are_not_sent_again(self) -> None:
        first = FakeStore()
        self.run_tool(first, "--commit")
        live = copy.deepcopy(first.put_payload["listings"])
        images = live["en-us"]["baseListing"]["images"]
        live["en-us"]["baseListing"]["images"] = [
            {**i, "fileStatus": "Uploaded"} for i in images if i["fileStatus"] != "PendingDelete"]
        store = FakeStore(live_listings=live)
        self.assertEqual(self.run_tool(store, "--commit"), 0)
        self.assertEqual(self.base(store)["images"], live["en-us"]["baseListing"]["images"])
        with zipfile.ZipFile(io.BytesIO(store.upload)) as z:
            self.assertEqual(z.namelist(), [os.path.basename(self.pkg)])

    def test_keep_listing_changes_only_the_notes(self) -> None:
        store = FakeStore()
        os.remove(self.listing)  # not even read
        self.assertEqual(self.run_tool(store, "--commit", "--keep-listing"), 0)
        want = copy.deepcopy(LISTINGS)
        want["en-us"]["baseListing"]["releaseNotes"] = "New in this release."
        self.assertEqual(store.put_payload["listings"], want)
        self.assertEqual(store.put_payload["pricing"]["priceId"], "Tier1017")
        self.assertTrue(store.committed)

    def test_a_bad_listing_stops_before_anything_is_created(self) -> None:
        for flag in ("--commit", "--stage"):
            store = FakeStore()
            self.write(self.listing, LISTING_DOC.replace("Visual C++ runtime", "needed"))
            self.assertEqual(self.run_tool(store, flag), 1)
            self.assertFalse(store.created)
            self.assertIn("10.2.4.1", self.out.getvalue())

    def test_a_bad_listing_does_not_block_the_clean_up(self) -> None:
        store = FakeStore()
        store.pending = {"id": "new"}
        os.remove(self.listing)
        self.assertEqual(self.run_tool(store, "--delete-pending"), 0)
        self.assertEqual(len(store.deleted), 1)
        self.assertFalse(store.created)
        self.assertEqual(self.run_tool(FakeStore()), 1)  # a plain dry run says so

    def test_missing_notes_stop_before_anything_is_created(self) -> None:
        store = FakeStore()
        os.truncate(self.notes, 0)
        self.assertEqual(self.run_tool(store, "--commit"), 1)
        self.assertFalse(store.created)

    def test_no_english_listing_stops_before_anything_is_created(self) -> None:
        store = FakeStore(live_listings={"de-de": LISTINGS["de-de"]})
        self.assertEqual(self.run_tool(store, "--commit"), 1)
        self.assertFalse(store.created)

    def package(self, version: str) -> None:
        with zipfile.ZipFile(self.pkg, "w") as z:
            z.writestr("AppxManifest.xml", "\ufeff" + '<?xml version="1.0"?>\n<Package '
                       'IgnorableNamespaces="uap3">\n  <Identity Name="A.B" '
                       f'Version="{version}"\n Publisher="CN=X" /></Package>')

    def test_notes_about_another_version_stop_before_anything_is_created(self) -> None:
        self.write(self.notes, "Airclone 1.2.1\n\nNew: Split.\n")
        for sent in ("1.2.0.0", "1.2.10.0", "1.3.0.0"):
            self.package(sent)
            for flags in ((), ("--commit",), ("--stage",), ("--commit", "--keep-listing")):
                with self.subTest(sent=sent, flags=flags):
                    store = FakeStore()
                    self.assertEqual(self.run_tool(store, *flags), 1)
                    self.assertFalse(store.created)
                    self.assertIn("is about Airclone 1.2.1 and this is %s" % sent[:-2],
                                  self.out.getvalue())
        self.package("1.2.1.0")
        store = FakeStore()
        self.assertEqual(self.run_tool(store, "--commit"), 0)
        self.assertTrue(store.committed)
        self.assertNotIn("does not say its version", self.out.getvalue())

    def test_old_notes_do_not_stop_the_removal_of_a_draft(self) -> None:
        self.write(self.notes, "Airclone 1.2.1\n\nNew: Split.\n")
        self.package("1.2.2.0")
        self.assertEqual(self.run_tool(FakeStore(), "--delete-pending"), 0)

    def test_the_windows_notes_are_used_when_they_are_there(self) -> None:
        for there, name in ((True, "store-release-notes-windows.txt"), (False, "store-release-notes.txt")):
            with self.subTest(name), mock.patch("os.path.exists", return_value=there):
                self.assertEqual(store_submit.store_notes.source("WINDOWS"), "docs/store/" + name)

    def test_conflict_markers_in_the_notes_stop_before_anything_is_created(self) -> None:
        for flags in ((), ("--commit",), ("--stage",), ("--commit", "--keep-listing")):
            store = FakeStore()
            self.write(self.notes, "<<<<<<< HEAD\nOne.\n=======\nTwo.\n>>>>>>> feat/x\n")
            with self.subTest(flags):
                self.assertEqual(self.run_tool(store, *flags), 1)
                self.assertFalse(store.created)
                self.assertIn("merge conflict", self.out.getvalue())

    def test_a_refusal_keeps_the_pending_submission(self) -> None:
        """--delete-pending must not remove anything when the run then refuses."""
        for name, store in {
            "no English listing": FakeStore(live_listings={"de-de": LISTINGS["de-de"]}),
            "no listing at all": FakeStore(live_listings={}),
            "live price unreadable": FakeStore(live_status=500),
            "not the advanced model": FakeStore(
                live_pricing={**LIVE, "isAdvancedPricingModel": False}),
        }.items():
            store.pending = {"id": "old"}
            with self.subTest(name):
                self.assertEqual(self.run_tool(store, "--commit", "--delete-pending"), 1)
                self.assertEqual(store.deleted, [])
                self.assertFalse(store.created)

    def test_delete_pending_supersedes_when_nothing_is_refused(self) -> None:
        store = FakeStore()
        store.pending = {"id": "old"}
        self.assertEqual(self.run_tool(store, "--commit"), 1)  # never without being told
        self.assertEqual((store.deleted, store.created), ([], False))
        self.assertEqual(self.run_tool(store, "--commit", "--delete-pending"), 0)
        self.assertEqual(store.deleted, [f"{API}/applications/{APP}/submissions/old"])
        self.assertTrue(store.committed)

    def test_the_clean_up_needs_no_live_submission(self) -> None:
        store = FakeStore(live_status=500)
        store.pending = {"id": "old"}
        self.assertEqual(self.run_tool(store, "--delete-pending"), 0)
        self.assertEqual(len(store.deleted), 1)

    def test_a_create_without_a_clear_answer_warns_of_a_draft(self) -> None:
        for name, answer, hint in (
            ("gateway timeout", Resp(504, {"code": "x"}), True),
            ("no id", Resp(200, {"fileUploadUrl": "https://blob/sas?sig=SECRET"}), True),
            ("empty", Resp(201), True),
            ("refused", Resp(409, {"code": "x"}), False),  # the Store said no: no draft
        ):
            store = FakeStore()
            store.create_answer = answer
            with self.subTest(name):
                self.assertEqual(self.run_tool(store, "--commit"), 1)
                self.assertEqual("A draft may exist" in self.out.getvalue(), hint)
                self.assertNotIn("SECRET", self.out.getvalue())
                self.assertEqual(store.deleted, [])  # no id, so nothing we may delete
                self.assertIsNone(store.put_payload)

    def test_dry_run_shows_live_against_new(self) -> None:
        store = FakeStore()
        self.assertEqual(self.run_tool(store), 0)
        out = self.out.getvalue()
        for line in ("-old text", "+Airclone is a file manager.", "-old feature",
                     "+cloud storage", "-old1.png | Old one", "+New in this release.",
                     "left as they are: de-de"):
            self.assertIn(line, out)
        self.assertRegex(out, r"\+en-us-01-one-[0-9a-f]{10}\.png \| One")
        self.assertFalse(store.created)
        self.assertIsNone(store.put_payload)
        self.assertIsNone(store.upload)
        self.assertEqual(store.deleted, [])

    # -- The price, with the listing in the same submission -------------------

    def refused(self, store: FakeStore, *flags: str) -> None:
        """Not committed, and nothing left behind that somebody could commit."""
        self.assertEqual(self.run_tool(store, *(flags or ("--commit",))), 1)
        self.assertTrue(store.created)
        self.assertFalse(store.committed)
        self.assertEqual(store.deleted, [f"{API}/applications/{APP}/submissions/new"])
        self.assertIn("deleted our own draft", self.out.getvalue())

    def test_price_is_read_back_after_the_listing_was_sent(self) -> None:
        """The read-back the price check sees is the one that has our texts."""
        seen = []
        store = FakeStore()
        store.tamper = lambda sub, n: seen.append(
            (sub["listings"]["en-us"]["baseListing"]["shortDescription"],
             sub["pricing"]["priceId"], store.upload is not None))
        self.assertEqual(self.run_tool(store, "--commit"), 0)
        # Once after the PUT, and once more after the upload, before the commit.
        self.assertEqual(seen, [("Short.", "Tier1017", False), ("Short.", "Tier1017", True)])

    def test_wrong_price_with_a_good_listing_is_refused(self) -> None:
        for price in ("Free", "Base", "Tier1012", None):
            for flags in (("--commit",), ("--commit", "--keep-listing")):
                store = FakeStore()
                store.tamper = lambda sub, n, p=price: sub["pricing"].update(priceId=p)
                with self.subTest(price=price, flags=flags):
                    self.refused(store, *flags)
                    self.assertIsNone(store.upload)

    def test_price_that_changes_during_the_upload_is_refused(self) -> None:
        def later(change):
            return lambda sub, n: change(sub["pricing"]) if n == 2 else None

        for name, change in {
            "price": lambda p: p.update(priceId="Free"),
            "trial": lambda p: p.update(trialPeriod="SevenDays"),
            "markets": lambda p: p.update(marketSpecificPricings={}),
            "sales": lambda p: p.update(sales=[{"name": "x"}]),
        }.items():
            store = FakeStore()
            store.tamper = later(change)
            with self.subTest(name):
                self.refused(store)
                self.assertIsNotNone(store.upload)

    def test_no_price_block_at_all_is_refused(self) -> None:
        store = FakeStore()
        store.tamper = lambda sub, n: sub.pop("pricing")
        self.refused(store)

    # -- A failure leaves no draft ------------------------------------------

    def test_listing_that_did_not_arrive_is_refused(self) -> None:
        def base(sub):
            return sub["listings"]["en-us"]["baseListing"]

        def other(sub):
            return sub["listings"]["de-de"]["baseListing"]

        def old_picture_is_back(sub):
            next(i for i in base(sub)["images"]
                 if i["fileName"] == "old1.png")["fileStatus"] = "Uploaded"

        for name, change in {
            "text": lambda s: base(s).update(description="cut"),
            "feature": lambda s: base(s)["features"].pop(),
            "keywords": lambda s: base(s).update(keywords=None),
            "picture": lambda s: base(s)["images"].pop(0),
            "caption": lambda s: base(s)["images"][0].update(description=""),
            "old picture": old_picture_is_back,
            "order of pictures": lambda s: base(s)["images"].insert(0, base(s)["images"].pop(1)),
            "logo": lambda s: base(s).update(images=[
                i for i in base(s)["images"] if i["imageType"] == "Screenshot"]),
            "title": lambda s: base(s).update(title=""),
            "notes": lambda s: base(s).update(releaseNotes=""),
            "language": lambda s: s["listings"].pop("de-de"),
            "text of another language": lambda s: other(s).update(description=""),
            "notes of another language": lambda s: other(s).pop("releaseNotes"),
            "picture of another language": lambda s: other(s).update(images=[]),
        }.items():
            for flag in ("--commit", "--stage"):
                store = FakeStore()
                store.tamper = lambda sub, n, c=change: c(sub)
                with self.subTest(name, flag=flag):
                    self.refused(store, flag)

    def test_lost_texts_are_refused_with_keep_listing_too(self) -> None:
        for lang in LISTINGS:
            store = FakeStore()
            store.tamper = lambda sub, n, l=lang: sub["listings"][l]["baseListing"].update(
                description="")
            with self.subTest(lang):
                self.refused(store, "--commit", "--keep-listing")

    def test_line_ends_and_ignored_addresses_are_no_difference(self) -> None:
        def change(sub: dict, n: int) -> None:
            b = sub["listings"]["en-us"]["baseListing"]
            b["description"] = b["description"].replace("\n", "\r\n") + "\r\n"
            b["websiteUrl"] = "https://old.example/"
            b["supportContact"] = None
            # Another way to say "nothing", and a field we never sent.
            sub["listings"]["de-de"]["baseListing"].update(features=[], recommendedHardware=None)
            b["images"] = [i for i in b["images"] if i["fileStatus"] != "PendingDelete"]

        store = FakeStore()
        store.tamper = change
        self.assertEqual(self.run_tool(store, "--commit"), 0)
        self.assertTrue(store.committed)

    def test_refused_update_leaves_no_draft(self) -> None:
        store = FakeStore()
        store.put_status = 400
        self.refused(store)

    def test_failed_upload_leaves_no_draft_and_hides_the_address(self) -> None:
        store = FakeStore()
        store.upload_result = store_submit.requests.ConnectionError("https://blob/sas?sig=SECRET")
        self.refused(store)
        self.assertNotIn("SECRET", self.out.getvalue())
        store = FakeStore()
        store.upload_result = Resp(403)
        self.refused(store, "--stage")

    def test_a_stopped_run_leaves_no_draft(self) -> None:
        store = FakeStore()
        store.upload_result = KeyboardInterrupt()  # what cancelling a job sends
        with self.assertRaises(KeyboardInterrupt):
            self.run_tool(store, "--commit")
        self.assertEqual(len(store.deleted), 1)

    def test_delete_is_tried_again_and_a_leftover_is_announced(self) -> None:
        store = FakeStore(readback_price="Free")
        store.delete_status = [500, 204]
        self.assertEqual(self.run_tool(store, "--commit"), 1)
        self.assertEqual(len(store.deleted), 2)
        self.assertNotIn("COULD NOT", self.out.getvalue())
        store = FakeStore(readback_price="Free")
        store.delete_status = [500]
        self.assertEqual(self.run_tool(store, "--commit"), 1)
        self.assertEqual(len(store.deleted), 3)
        self.assertIn("COULD NOT BE DELETED", self.out.getvalue())

    def test_commit_that_did_not_take_leaves_no_draft(self) -> None:
        store = FakeStore()
        store.commit_status = 500
        store.status = {"status": "PendingCommit"}
        self.refused(store)

    def test_commit_with_an_unknown_answer_is_left_alone(self) -> None:
        store = FakeStore()
        store.commit_status = 500
        store.status = {"status": "CommitStarted"}
        self.assertEqual(self.run_tool(store, "--commit"), 1)
        self.assertEqual(store.deleted, [])
        self.assertIn("NOT deleted", self.out.getvalue())

    def test_failed_commit_is_removed_and_certification_is_not(self) -> None:
        store = FakeStore()
        store.status = {"status": "CommitFailed", "statusDetails": {
            "errors": [{"code": "MissingFiles", "details": "x"}]}}
        self.assertEqual(self.run_tool(store, "--commit"), 1)
        self.assertEqual(len(store.deleted), 1)
        store = FakeStore()
        store.status = {"status": "PreProcessingFailed"}
        self.assertEqual(self.run_tool(store, "--commit"), 1)
        self.assertEqual(store.deleted, [])


if __name__ == "__main__":
    unittest.main()
