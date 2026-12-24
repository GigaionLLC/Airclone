#!/usr/bin/env python3
"""Tests for the tools that write the public pages in Google Play and the App Store:
tool/listing_fields.py, play_edit.py, play_images.py, play_listing.py, asc_api.py,
asc_listing.py and asc_screenshots.py.

Their worst failures are silent: a wrong block sent to a store page, a report that
changes something, half a set of pictures, a release thrown out of review. The
stores are small stand-ins here; nothing goes to the internet, and neither the
Google nor the cryptography package is needed.

Run from the repo root: python tool/test_store_pages.py
"""
from __future__ import annotations

import contextlib
import hashlib
import io
import json
import os
import pathlib
import re
import struct
import sys
import tempfile
import unittest
import zlib
from unittest import mock

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tool"))
import asc_api  # noqa: E402
import asc_listing  # noqa: E402
import asc_screenshots  # noqa: E402
import listing_fields as lf  # noqa: E402
import picture_alpha  # noqa: E402
import play_edit  # noqa: E402
import play_images  # noqa: E402
import play_listing  # noqa: E402
import store_notes  # noqa: E402

SITE, GUIDE, PRIVACY = ("https://airclone.app/", "https://airclone.app/guide/",
                        "https://airclone.app/privacy.html")
ADDRESSES = "".join("## %s\n\nWhy.\n\n```\n%s\n```\n\n" % p for p in (
    (lf.WEBSITE, SITE), (lf.SUPPORT, GUIDE), (lf.PRIVACY, PRIVACY)))


def png(w: int, h: int, tag: str = "") -> bytes:
    """The start of a PNG, which is all the checks read."""
    return (b"\x89PNG\r\n\x1a\n" + struct.pack(">I", 13) + b"IHDR"
            + struct.pack(">II", w, h) + b"\x08\x02\x00\x00\x00" + tag.encode())


def real_png(alpha=lambda x, y: 255, w: int = 7, h: int = 11, deep: int = 1, shape=None) -> bytes:
    """A whole PNG with colours and alpha, its lines stored with all five filters in turn.

    `shape` writes another size into the header than there are pixels.
    """
    def chunk(kind: bytes, body: bytes) -> bytes:
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))

    step, raw, above = 4 * deep, b"", bytes(w * 4 * deep)
    for y in range(h):
        line = b"".join(bytes([(x * 37 + y * 11 + c) % 256 for c in range(3 * deep)]
                              + [alpha(x, y)] * deep) for x in range(w))
        kind, stored = y % 5 if y < 5 else (y + 2) % 5, bytearray()
        for i, value in enumerate(line):
            a = line[i - step] if i >= step else 0
            b, c = above[i], above[i - step] if i >= step else 0
            p = a + b - c
            paeth = min((abs(p - a), 0, a), (abs(p - b), 1, b), (abs(p - c), 2, c))[2]
            stored.append((value - (0, a, b, (a + b) // 2, paeth)[kind]) % 256)
        raw, above = raw + bytes([kind]) + bytes(stored), line
    head = struct.pack(">IIBBBBB", *(shape or (w, h)), 8 * deep, 6, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", head) + chunk(b"IDAT", zlib.compress(raw))
            + chunk(b"IEND", b""))


@contextlib.contextmanager
def quiet():
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        yield out, err


class FieldsTest(unittest.TestCase):
    def test_first_block_after_the_heading(self) -> None:
        doc = "## App name  (max 30 chars)\n\nWords.\n\n```\nOne\n```\n\nOr:\n\n```\nTwo\n```\n"
        self.assertEqual(lf.line_field(doc, "App name", 30), "One")

    def test_a_heading_in_prose_or_in_a_block_is_not_a_heading(self) -> None:
        doc = "Never rename ## Description.\n\n```\n## Description\n```\n\n## Description\n```\nA\n```\n"
        self.assertEqual(lf.field(doc, "Description", 9), "A")

    def test_does_not_run_into_the_next_heading(self) -> None:
        with self.assertRaisesRegex(lf.ListingError, "no block"):
            lf.field("## Description\n\nsoon\n\n## Other\n```\nA\n```\n", "Description", 9)

    def test_missing_twice_misspelled_open_empty(self) -> None:
        for doc, why in (
                ("## Other\n", "no heading"),
                ("## Description\n```\nA\n```\n## Description\n```\nB\n```\n", "2 times"),
                ("## description\n```\nA\n```\n", "must be exactly"),
                ("### Description\n```\nA\n```\n", "must be exactly"),
                ("## Description\n```\nA\n", "never closed"),
                ("## Description\n```\n\n```\n", "empty")):
            with self.subTest(why), self.assertRaisesRegex(lf.ListingError, why):
                lf.field(doc, "Description", 9)

    def test_windows_line_ends(self) -> None:
        self.assertEqual(lf.field("## Description\r\n```\r\nA\r\nB\r\n```\r\n", "Description", 9),
                         "A\nB")

    def test_limit_counts_like_the_stores(self) -> None:
        doc = "## Description\n```\n%s\n```\n"
        self.assertEqual(lf.field(doc % "abcde", "Description", 5), "abcde")
        with self.assertRaisesRegex(lf.ListingError, "6 characters, the limit is 5"):
            lf.field(doc % "abcdef", "Description", 5)
        self.assertEqual(lf.length("\u2013\U0001F600"), 3)

    def test_address(self) -> None:
        self.assertIsNone(lf.address("## Other\n", lf.WEBSITE))
        self.assertEqual(lf.address(ADDRESSES, lf.SUPPORT), GUIDE)
        for bad in ("http://airclone.app/", "airclone.app", "https://a b.app/", SITE + "\nx"):
            with self.subTest(bad), self.assertRaises(lf.ListingError):
                lf.address("## Website address\n```\n%s\n```\n" % bad, lf.WEBSITE)
        with self.assertRaisesRegex(lf.ListingError, "must be exactly"):
            lf.address("## Website Address\n```\n%s\n```\n" % SITE, lf.WEBSITE)

    def test_addresses_are_all_there_or_none(self) -> None:
        needed = (lf.SUPPORT, lf.WEBSITE, lf.PRIVACY)
        self.assertEqual(lf.addresses("## Other\n", needed), dict.fromkeys(needed))
        self.assertEqual(lf.addresses(ADDRESSES, needed),
                         {lf.SUPPORT: GUIDE, lf.WEBSITE: SITE, lf.PRIVACY: PRIVACY})
        for name in needed:
            head = "## " + name
            for bad, why in (("Gone", 'no heading "%s"' % head), ("", "no heading"),
                             (" " + head, "must be exactly"), ("##" + name, "must be exactly"),
                             (head.replace("address", "adress"), "must be exactly")):
                with self.subTest(bad), self.assertRaisesRegex(lf.ListingError, why):
                    lf.addresses(ADDRESSES.replace(head, bad), (name,))

    def test_a_lone_misspelled_address_is_not_an_older_document(self) -> None:
        with self.assertRaisesRegex(lf.ListingError, "must be exactly"):
            lf.addresses("## Website adress\n```\n%s\n```\n" % SITE, (lf.WEBSITE,))

    def test_audit_of_the_addresses(self) -> None:
        def ok(doc: str, **live) -> list[bool]:
            return [good for _, good, _ in lf.audit_addresses(doc, live)]
        self.assertEqual(ok(ADDRESSES, supportUrl=GUIDE, marketingUrl=SITE), [True, True])
        self.assertEqual(ok(ADDRESSES, supportUrl="https://old.example/"), [False, False])
        self.assertEqual(ok(ADDRESSES.replace("## Support address", "## Gone")), [False])
        self.assertIn("NOT CHECKED", lf.audit_addresses("## Other\n", {})[0][2])

    def test_same_text(self) -> None:
        self.assertTrue(lf.same_text("One \r\n\r\nTwo\r\n", "One\n\nTwo"))
        for other in ("One Two", "One\nTwo", "One\n\n\nTwo", None):
            with self.subTest(other):
                self.assertFalse(lf.same_text(other, "One\n\nTwo"))

    def test_wrapped_lines(self) -> None:
        self.assertEqual(lf.wrapped_lines("x" * 60 + "\nand so on"), 1)
        self.assertEqual(lf.wrapped_lines("x" * 60 + "\n\nNext\n• one\n• two"), 0)


class SeeThroughTest(unittest.TestCase):
    def test_solid_pictures_with_an_alpha_channel(self) -> None:
        for deep in (1, 2):
            for w, h in ((7, 11), (1, 12), (9, 1)):
                with self.subTest(deep=deep, w=w, h=h):
                    self.assertFalse(picture_alpha.see_through(real_png(w=w, h=h, deep=deep)))

    def test_one_pixel_anywhere_is_found(self) -> None:
        for deep in (1, 2):
            for at in ((x, y) for x in range(7) for y in range(11)):
                with self.subTest(at, deep=deep):
                    self.assertTrue(picture_alpha.see_through(
                        real_png(lambda x, y: 254 if (x, y) == at else 255, deep=deep)))

    def test_no_alpha_channel_and_damaged(self) -> None:
        self.assertFalse(picture_alpha.see_through(png(5, 5)))
        whole = real_png()
        for bad in (whole[:60], real_png(shape=(7, 12))):
            with self.assertRaisesRegex(ValueError, "damaged"):
                picture_alpha.see_through(bad)

    def test_both_stores_refuse_it(self) -> None:
        see, solid = (real_png(lambda x, y: a, shape=None) for a in (0, 255))
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "01-x.png"
            # The size rules are other tests; here a tiny picture is fine.
            with mock.patch.object(play_images, "verify", return_value=""), \
                    mock.patch.dict(asc_screenshots.SIZES, mac=((7, 11),)):
                path.write_bytes(solid)
                asc_screenshots.local_shots(tmp, "mac")
                play_images.pictures(pathlib.Path(tmp), "tvScreenshots")
                path.write_bytes(see)
                with self.assertRaisesRegex(asc_api.AscError, "see-through"):
                    asc_screenshots.local_shots(tmp, "mac")
                with quiet() as (_, err), self.assertRaises(SystemExit):
                    play_images.pictures(pathlib.Path(tmp), "tvScreenshots")
                self.assertIn("see-through", err.getvalue())
                play_images.pictures(pathlib.Path(tmp), "icon")


class RepoDocumentsTest(unittest.TestCase):
    """What stands in the repo must be sendable, or the release finds out."""

    def test_play(self) -> None:
        doc = (ROOT / play_listing.DOC).read_text(encoding="utf-8")
        self.assertEqual(set(play_listing.read_texts(doc)),
                         {"title", "shortDescription", "fullDescription"})
        lf.addresses(doc, (lf.WEBSITE,))
        with quiet():
            play_listing.read_sets((ROOT / play_listing.DOC).parent)

    def test_apple(self) -> None:
        for platform, path in asc_listing.DOCS.items():
            with self.subTest(platform):
                fields = self.apple(platform)
                for word in ("dropbox", "rclone", "s3"):
                    self.assertNotIn(word, fields["keywords"])
                sent = " ".join(fields[k] for k in ("description", "promotionalText"))
                # The app costs money there, the console failed a review once, and a
                # link in the text leads to a page with downloads.
                self.assertNotRegex(sent, r"(?i)\bfree\b|\bconsole\b|https?://|\bFinder\b")
        self.assertNotIn("macOS", self.apple("IOS")["description"])

    def apple(self, platform: str) -> dict[str, str]:
        notes = self.notes(platform)
        return asc_listing.read_fields((ROOT / asc_listing.DOCS[platform]).read_text(encoding="utf-8"),
                                       (ROOT / notes).read_text(encoding="utf-8"), notes)[0]

    @staticmethod
    def notes(store: str) -> str:
        with mock.patch.object(os.path, "exists", lambda p: (ROOT / p).is_file()):
            return store_notes.source(store)

    def test_whats_new(self) -> None:
        common = (ROOT / store_notes.COMMON).read_bytes()
        self.assertLessEqual(len(common.replace(b"\r\n", b"\n")), 500, "Google Play cuts it off")
        texts = {s: (ROOT / self.notes(s)).read_text(encoding="utf-8") for s in store_notes.OWN}
        self.assertLessEqual(len(texts["WINDOWS"]), 1500)
        for store, text in {**texts, "all": common.decode("utf-8")}.items():
            with self.subTest(store):
                # Our own rule: a store page does not send people out of the store.
                self.assertNotRegex(text, r"(?i)https?://|github|\.app/|\bfree\b(?! space)")
        self.assertNotRegex(texts["IOS"],
                            r"(?i)computer|\bPC\b|\bMac\b|macOS|android|recycle|console")
        self.assertNotRegex(texts["MAC_OS"], r"(?i)\bPC\b|recycle|console|finder")

    def test_whats_new_is_not_older_than_the_app(self) -> None:
        """Raising the version in pubspec.yaml means: write these texts anew."""
        app = self.app_version()
        for path in {store_notes.COMMON, *map(self.notes, store_notes.OWN)}:
            with self.subTest(path):
                named = store_notes.named_version((ROOT / path).read_text(encoding="utf-8"))
                if path != store_notes.COMMON:
                    self.assertIsNotNone(named, 'begin with "Airclone X.Y.Z"')
                if named:
                    self.assertGreaterEqual(tuple(map(int, named.split("."))), app)

    @staticmethod
    def app_version() -> tuple[int, ...]:
        found = re.search(r"(?m)^version: (\d+)\.(\d+)\.(\d+)",
                          (ROOT / "app/pubspec.yaml").read_text(encoding="utf-8"))
        return tuple(map(int, found.groups()))

    def test_the_notes_for_apples_reviewers(self) -> None:
        """asc_build.py --notes sends them and does not count."""
        for platform, path in asc_listing.DOCS.items():
            with self.subTest(platform):
                doc = (ROOT / path).read_text(encoding="utf-8")
                # That tool looks for these words, wherever they come first.
                self.assertEqual(doc.count("Notes (4,000 max):"), 1)
                notes = lf.field(doc, "App Review Information", 4000)
                self.assertEqual(notes.count(lf.CONSOLE_NOTE), 1)
                self.assertNotRegex(notes.replace(lf.CONSOLE_NOTE, ""), r"(?i)console|\bfree\b")
                for named in re.findall(r"NEW IN (\d+(?:\.\d+)+)", notes):
                    self.assertGreaterEqual(tuple(map(int, named.split("."))), self.app_version())

    def test_apple_pictures(self) -> None:
        for device, (_, _, folder) in asc_screenshots.DEVICES.items():
            self.assertTrue(asc_screenshots.local_shots(str(ROOT / folder), device))


# ---------- Google Play ----------

class Answer:
    def __init__(self, body=None, status: int = 200) -> None:
        self.status_code, self.ok = status, status < 400
        self.text = json.dumps(body) if body is not None else ""

    def json(self):
        return json.loads(self.text)


class Play:
    """Google Play with one edit. `live` only changes by a commit."""

    def __init__(self, fail_at: dict[str, Answer] | None = None) -> None:
        self.fail_at = fail_at or {}
        self.fail_exactly: dict[str, Exception] = {}
        self.flatten = self.backwards = False
        self.live = {
            "listings": {
                "en-US": {"language": "en-US", "title": "Old", "shortDescription": "Old short",
                          "fullDescription": "Old\r\ntext", "video": "https://youtu.be/x"},
                "de-DE": {"language": "de-DE", "title": "Alt"}},
            "details": {"defaultLanguage": "en-US", "contactEmail": "me@example.com",
                        "contactPhone": "+1", "contactWebsite": "https://old.example/"},
            "images": {"phoneScreenshots": [{"id": "old", "sha256": "0"}]}}
        self.edit: dict | None = None
        self.calls: list[str] = []
        self.commit_params: dict | None = None
        self.count = 0

    def answer(self, method: str, url: str, data=None, params=None) -> Answer:
        path = url.split("/applications/com.example.app/edits", 1)[1].split("?")[0]
        path = path.replace("/e1", "", 1)
        self.calls.append("%s %s" % (method, path))
        for part, bad in self.fail_at.items():
            if part in self.calls[-1]:
                if isinstance(bad, Exception):
                    raise bad
                return bad
        if self.calls[-1] in self.fail_exactly:
            raise self.fail_exactly[self.calls[-1]]
        if method == "POST" and path == "":
            self.edit = json.loads(json.dumps(self.live))
            return Answer({"id": "e1"})
        assert self.edit is not None, "no edit is open"
        if path == ":validate":
            return Answer({"id": "e1"})
        if path == ":commit":
            self.live, self.edit, self.commit_params = self.edit, None, params
            return Answer({"id": "e1"})
        if method == "DELETE" and path == "":
            self.edit = None
            return Answer()
        if path == "/listings":
            return Answer({"listings": list(self.edit["listings"].values())})
        if path == "/details":
            if method == "PUT":
                self.edit["details"] = json.loads(data)
            return Answer(self.edit["details"])
        language, _, slot = path[len("/listings/"):].partition("/")
        if not slot:
            if method == "PUT":
                sent = json.loads(data)
                if self.flatten:
                    sent["fullDescription"] = " ".join(sent["fullDescription"].split())
                self.edit["listings"][language] = sent
            return Answer(self.edit["listings"][language])
        images = self.edit["images"].setdefault(slot, [])
        if method == "DELETE":
            self.edit["images"][slot] = []
            return Answer({"deleted": images})
        if method == "POST":
            self.count += 1
            image = {"id": "i%d" % self.count, "sha256": hashlib.sha256(data).hexdigest()}
            images.append(image)
            return Answer({"image": image})
        if self.backwards:
            images = images[::-1]
        return Answer({"images": images} if images else {})

    def get(self, url):
        return self.answer("GET", url)

    def put(self, url, data=None, headers=None):
        return self.answer("PUT", url, data.encode())

    def post(self, url, data=None, headers=None, params=None):
        return self.answer("POST", url, data, params)

    def delete(self, url):
        return self.answer("DELETE", url)


TEXTS = {"title": "New \u2013 name", "shortDescription": "New short", "fullDescription": "One\n\nTwo"}


class PlayTest(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = pathlib.Path(tmp.name)
        for slot, sub in play_listing.SETS:
            (self.folder / sub).mkdir(parents=True)
            for n in (3, 1, 2, 4):
                (self.folder / sub / ("0%d-x.png" % n)).write_bytes(png(1920, 1080, slot + str(n)))
        with quiet():
            self.sets = play_listing.read_sets(self.folder)

    def run_it(self, play: Play, mode: str, website: str | None = SITE, **kw) -> str:
        with quiet() as (out, _):
            self.sent = play_listing.run(play, "com.example.app", mode, TEXTS, website,
                                         self.sets, **kw)
        return out.getvalue()

    def test_report_writes_nothing_and_closes_the_edit(self) -> None:
        play = Play()
        out = self.run_it(play, "report")
        self.assertEqual([c for c in play.calls if not c.startswith("GET")], ["POST ", "DELETE "])
        self.assertIn("de-DE", out)
        self.assertIn("- Old short", out)
        self.assertIn("+ New short", out)
        self.assertNotIn("me@example.com", out)
        self.assertFalse(self.sent)

    def test_validate_changes_nothing_live(self) -> None:
        play = Play()
        before = json.dumps(play.live)
        self.run_it(play, "validate")
        self.assertEqual(json.dumps(play.live), before)
        self.assertIn("POST :validate", play.calls)
        self.assertNotIn("POST :commit", play.calls)
        self.assertEqual(play.calls[-1], "DELETE ")

    def test_apply_sends_everything_in_one_edit(self) -> None:
        play = Play()
        self.run_it(play, "apply")
        self.assertTrue(self.sent)
        self.assertEqual(play.calls.count("POST "), 1)
        self.assertEqual(play.live["listings"]["en-US"],
                         {"language": "en-US", "video": "https://youtu.be/x", **TEXTS})
        self.assertEqual(play.live["listings"]["de-DE"], {"language": "de-DE", "title": "Alt"})
        self.assertEqual(play.live["details"], {
            "defaultLanguage": "en-US", "contactEmail": "me@example.com", "contactPhone": "+1",
            "contactWebsite": SITE})
        for slot, _ in play_listing.SETS:
            self.assertEqual([i["sha256"] for i in play.live["images"][slot]],
                             [hashlib.sha256(png(1920, 1080, slot + str(n))).hexdigest()
                              for n in (1, 2, 3, 4)])
        self.assertEqual(play.commit_params, {"changesInReviewBehavior": "ERROR_IF_IN_REVIEW"})
        self.assertLess(play.calls.index("POST :validate"), play.calls.index("POST :commit"))

    def test_second_run_commits_nothing(self) -> None:
        play = Play()
        self.run_it(play, "apply")
        play.calls.clear()
        self.assertIn("Nothing was sent", self.run_it(play, "apply"))
        self.assertEqual([c for c in play.calls if not c.startswith("GET")], ["POST ", "DELETE "])

    def test_document_without_website_leaves_it(self) -> None:
        play = Play()
        self.run_it(play, "apply", website=None)
        self.assertEqual(play.live["details"]["contactWebsite"], "https://old.example/")

    def test_options_of_the_commit(self) -> None:
        play = Play()
        self.run_it(play, "apply", in_review="cancel-and-resubmit", not_sent_for_review=True)
        self.assertEqual(play.commit_params, {
            "changesInReviewBehavior": "CANCEL_IN_REVIEW_AND_SUBMIT",
            "changesNotSentForReview": "true"})

    def test_every_error_deletes_the_edit_and_keeps_the_page(self) -> None:
        steps = ("GET /listings", "PUT /listings", "PUT /details", "DELETE /listings",
                 "POST /listings", ":validate", ":commit")
        for step in steps:
            with self.subTest(step):
                play = Play({step: Answer({"error": "no"}, 400)})
                before = json.dumps(play.live)
                with self.assertRaises(play_edit.PlayError):
                    self.run_it(play, "apply")
                self.assertEqual(json.dumps(play.live), before)
                self.assertEqual(play.calls[-1], "DELETE ")

    def test_a_lost_commit_is_not_called_unsent(self) -> None:
        for lost in (ConnectionError("gone"), Answer({"error": "busy"}, 503)):
            with self.subTest(lost), self.assertRaises(play_edit.PlayError) as e:
                self.run_it(Play({":commit": lost}), "apply")
            self.assertTrue(e.exception.unsure)

    def test_a_broken_connection_is_a_plain_sentence(self) -> None:
        sign_in = type("RefreshError", (Exception,), {"__module__": "google.auth.exceptions"})
        whole = Play()
        self.run_it(whole, "apply")
        for step in sorted(set(whole.calls) - {"POST :commit"}):
            for lost in (ConnectionError("gone"), TimeoutError("slow"), sign_in("no")):
                with self.subTest(step, lost=lost):
                    play = Play()
                    play.fail_exactly = {step: lost}
                    before = json.dumps(play.live)
                    with self.assertRaisesRegex(play_edit.PlayError, "no answer from Google") as e:
                        self.run_it(play, "apply")
                    self.assertFalse(e.exception.unsure)
                    self.assertEqual(json.dumps(play.live), before)
        play = Play({":commit": sign_in("no")})
        with self.assertRaisesRegex(play_edit.PlayError, "was not sent") as e:
            self.run_it(play, "apply")
        self.assertFalse(e.exception.unsure)

    def test_our_own_mistakes_are_not_called_a_connection_error(self) -> None:
        with self.assertRaises(KeyError):
            self.run_it(Play({"GET /details": KeyError("x")}), "report")

    def test_lost_line_breaks_are_not_committed(self) -> None:
        for mode in ("validate", "apply"):
            play = Play()
            play.flatten = True
            before = json.dumps(play.live)
            with self.subTest(mode), self.assertRaisesRegex(
                    play_edit.PlayError, "Full description reads back differently"):
                self.run_it(play, mode)
            self.assertEqual(json.dumps(play.live), before)

    def test_another_picture_order_is_not_committed(self) -> None:
        for mode in ("validate", "apply"):
            play = Play()
            play.backwards = True
            before = json.dumps(play.live)
            with self.subTest(mode), self.assertRaisesRegex(play_edit.PlayError, "another order"):
                self.run_it(play, mode)
            self.assertEqual(json.dumps(play.live), before)

    def test_one_picture_can_be_added_but_is_no_set(self) -> None:
        phone = self.folder / "store-ready/phone"
        for name in ("02", "03", "04"):
            (phone / (name + "-x.png")).unlink()
        self.assertEqual(len(play_images.pictures(phone, "phoneScreenshots", whole=False)), 1)
        with quiet() as (_, err), self.assertRaises(SystemExit):
            play_images.pictures(phone, "phoneScreenshots")
        self.assertIn("2 to 8", err.getvalue())

    def test_no_english_page_is_refused(self) -> None:
        play = Play()
        del play.live["listings"]["en-US"]
        with self.assertRaisesRegex(play_edit.PlayError, "de-DE"):
            self.run_it(play, "apply")

    def test_too_few_pictures_or_wrong_ones(self) -> None:
        tablet = self.folder / "store-ready/tablet-7in"
        (tablet / "04-x.png").unlink()
        with quiet() as (_, err), self.assertRaises(SystemExit):
            play_listing.read_sets(self.folder)
        self.assertIn("4 to 8", err.getvalue())
        (tablet / "04-x.png").write_bytes(png(1000, 1000))
        with quiet() as (_, err), self.assertRaises(SystemExit):
            play_listing.read_sets(self.folder)
        self.assertIn("16:9 or 9:16", err.getvalue())

    def test_single_picture_slots_take_one(self) -> None:
        # store-ready/ holds the icon AND the feature graphic.
        with quiet() as (_, err), self.assertRaises(SystemExit):
            play_images.pictures(ROOT / "docs/store/play/store-ready", "icon")
        self.assertIn("exactly 1", err.getvalue())

    def test_explanations(self) -> None:
        for what, status, body, word in (
                ("edits.commit", 400, "Changes cannot be sent for review automatically. Please set "
                 "the query parameter changesNotSentForReview to true.", "again with --not-sent"),
                ("edits.commit", 400, "Changes are sent for review automatically. The query "
                 "parameter changesNotSentForReview must not be set.", "WITHOUT --not-sent"),
                ("edits.commit", 400, '{"reason": "CHANGES_ALREADY_IN_REVIEW"}', "Wait until"),
                ("edits.commit", 403, "The caller does not have permission", "Manage store presence"),
                ("listings.update", 400, "This Edit has been deleted.", "no longer valid"),
                ("edits.validate", 400, "Title is too long", "")):
            with self.subTest(body):
                got = play_edit.explain(what, status, body)
                self.assertIn(word, got)
                self.assertEqual(bool(got), bool(word))


# ---------- App Store Connect ----------

KEYWORDS = ("## Keywords (100 max)\n\n**Use this one**:\n\n```\na,b\n```\n\n"
            "Rejected:\n\n```\na,b,dropbox\n```\n\n")
APPLE_DOC = ("## Description (4,000 max)\n```\nText\n```\n" + KEYWORDS
             + "## Promotional text\n```\nPromo\n```\n" + ADDRESSES)


class Apple:
    """App Store Connect: one version, two app infos, one set of pictures."""

    def __init__(self, info_state: str = "PREPARE_FOR_SUBMISSION",
                 state: str = "PREPARE_FOR_SUBMISSION", processed: str = "COMPLETE") -> None:
        self.writes: list[str] = []
        self.versions = [("9.9.9", "READY_FOR_SALE"), ("1.2.3", state)]
        self.infos = {"live": "READY_FOR_DISTRIBUTION", "next": info_state}
        self.texts = {"locale": "en-US", "description": "Old", "keywords": "a,b",
                      "supportUrl": "https://old.example/"}
        self.privacy = {k: {"locale": "en-US", "privacyPolicyUrl": "https://old.example/p"}
                        for k in self.infos}
        self.shots: list[dict] = []
        self.has_set, self.processed, self.count = True, processed, 0
        # So many looks at the list, after this call, miss the newest picture.
        self.late, self.late_after = 0, "PATCH /v1/appScreenshots/"

    def add(self, name: str, checksum: str | None) -> dict:
        self.count += 1
        shot = {"id": "s%d" % self.count, "attributes": {
            "fileName": name, "sourceFileChecksum": checksum, "uploadOperations": [],
            "assetDeliveryState": {"state": "COMPLETE" if checksum else "AWAITING_UPLOAD"}}}
        # Apple lists the newest first here, so only the order call can make it right.
        self.shots.insert(0, shot)
        return shot

    def call(self, method: str, path: str, body: dict | None = None) -> dict:
        path = path.split("?")[0]
        if method != "GET":
            self.writes.append("%s %s" % (method, path))
        attrs = ((body or {}).get("data") or {}) if isinstance((body or {}).get("data"), dict) else {}
        attrs = attrs.get("attributes", {})
        if path.endswith("/appStoreVersions"):
            return {"data": [{"id": "v" + v, "attributes": {
                "platform": p, "versionString": v, "appStoreState": s}}
                for v, s in self.versions for p in ("MAC_OS", "IOS")]}
        if path.endswith("/appStoreVersionLocalizations"):
            return {"data": [{"id": "l1", "attributes": self.texts}]}
        if path == "/v1/appStoreVersionLocalizations/l1":
            self.texts.update(attrs)
            return {"data": {"attributes": self.texts}}
        if path.endswith("/appInfos"):
            return {"data": [{"id": k, "attributes": {"state": s}} for k, s in self.infos.items()]}
        if path.endswith("/appInfoLocalizations"):
            k = path.split("/")[3]
            return {"data": [{"id": "p-" + k, "attributes": self.privacy[k]}]}
        if path.startswith("/v1/appInfoLocalizations/"):
            self.privacy[path.split("p-")[1]].update(attrs)
            return {}
        if path.endswith("/appScreenshotSets") and method == "GET":
            return {"data": [{"id": "set", "attributes": {
                "screenshotDisplayType": "APP_DESKTOP"}}] if self.has_set else []}
        if path == "/v1/appScreenshotSets":
            self.has_set = True
            return {"data": {"id": "set"}}
        if path.endswith("/relationships/appScreenshots"):
            if method == "PATCH":
                order = [d["id"] for d in body["data"]]
                self.shots.sort(key=lambda s: order.index(s["id"]))
            if method == "GET" and self.late and any(self.late_after in w for w in self.writes):
                self.late -= 1
                return {"data": [{"id": s["id"]} for s in self.shots[1:]]}
            return {"data": [{"id": s["id"]} for s in self.shots]}
        if path.endswith("/appScreenshots") and method == "GET":
            return {"data": list(reversed(self.shots))}
        if path == "/v1/appScreenshots":
            return {"data": self.add(attrs["fileName"], None)}
        shot = next(s for s in self.shots if s["id"] == path.rsplit("/", 1)[1])
        if method == "DELETE":
            self.shots.remove(shot)
            return {}
        shot["attributes"]["sourceFileChecksum"] = attrs["sourceFileChecksum"]
        shot["attributes"]["assetDeliveryState"] = {"state": self.processed}
        return {"data": shot}


class AppleTextTest(unittest.TestCase):
    def setUp(self) -> None:
        self.fields, self.privacy, self.missing = asc_listing.read_fields(APPLE_DOC, "Notes\n")

    def test_reads_the_marked_keywords_and_the_addresses(self) -> None:
        self.assertEqual(self.fields, {
            "description": "Text", "keywords": "a,b", "promotionalText": "Promo",
            "whatsNew": "Notes", "supportUrl": GUIDE, "marketingUrl": SITE})
        self.assertEqual((self.privacy, self.missing), (PRIVACY, []))

    def test_two_keyword_blocks_without_the_marker_are_refused(self) -> None:
        with self.assertRaisesRegex(lf.ListingError, "more than one block"):
            asc_listing.read_fields(APPLE_DOC.replace("**Use this one**", "This"), "Notes")

    def test_notes_of_its_own_only_when_the_file_is_there(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            own, no = os.path.join(tmp, "ios.txt"), os.path.join(tmp, "mac.txt")
            with mock.patch.dict(store_notes.OWN, {"IOS": own, "MAC_OS": no}):
                self.assertEqual(store_notes.source("IOS"), store_notes.COMMON)
                pathlib.Path(own).write_text("For the phone\n", encoding="utf-8")
                self.assertEqual(store_notes.source("IOS"), own)
                self.assertEqual(store_notes.source("MAC_OS"), store_notes.COMMON)
                self.addCleanup(os.chdir, os.getcwd())
                os.chdir(ROOT)
                for platform, name in (("IOS", own), ("MAC_OS", store_notes.COMMON)):
                    with quiet() as (out, _):
                        self.assertEqual(asc_listing.main(["--offline", "--platform", platform]), 0)
                    self.assertIn("What's new comes from %s\n" % name, out.getvalue())
                # An empty file is a mistake, not a reason to send the common text.
                pathlib.Path(own).write_text("\n", encoding="utf-8")
                with quiet(), self.assertRaisesRegex(SystemExit, "ios.txt is empty"):
                    asc_listing.main(["--offline", "--platform", "IOS"])

    def test_notes_about_another_version(self) -> None:
        own = store_notes.OWN["IOS"]
        for text, path, version, refused in (
                ("Airclone 1.2.1 for iPhone and iPad\n\nNew.", own, "1.2.1", None),
                ("Airclone 1.2.1 for iPhone and iPad\n\nNew.", own, "1.2.2", "or delete it"),
                ("Airclone 1.2.1\n", store_notes.COMMON, "1.2.10", "Write it anew$"),
                ("Bug fixes and improvements.\n", store_notes.COMMON, "1.2.2", None),
                # Nothing would show that this one is old.
                ("Bug fixes and improvements.\n", own, "1.2.2", "begin with"),
                ("New: Split.\nAirclone 1.2.2", own, "1.2.2", "begin with")):
            with self.subTest(text=text, version=version):
                said = store_notes.problem(text, path, version)
                if refused:
                    self.assertRegex(said or "", refused)
                else:
                    self.assertIsNone(said)

    def test_a_run_with_old_notes_sends_nothing(self) -> None:
        """The stand-in store has 1.2.3 open for changes, and 9.9.9 is out."""
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(ROOT)
        with tempfile.TemporaryDirectory() as tmp:
            own = os.path.join(tmp, "ios.txt")
            pathlib.Path(own).write_text("Airclone 1.2.1\n", encoding="utf-8")
            for flags, stops in ((["--version", "1.2.3"], True), (["--apply"], True),
                                 (["--version", "1.2.3", "--apply"], True), ([], False)):
                api = Apple()
                with self.subTest(flags), mock.patch.dict(store_notes.OWN, {"IOS": own}), \
                        mock.patch.object(asc_api, "Api", lambda *a: api), quiet() as (out, _):
                    run = ["k", "i", "s", "1", "--platform", "IOS", *flags]
                    if stops:
                        with self.assertRaisesRegex(SystemExit, "about Airclone 1.2.1 and this is 1.2.3"):
                            asc_listing.main(run)
                    else:
                        self.assertEqual(asc_listing.main(run), 0)
                        self.assertIn("::warning::", out.getvalue())
                    self.assertEqual(api.writes, [])
            pathlib.Path(own).write_text("Airclone 1.2.3\n", encoding="utf-8")
            api = Apple()
            with mock.patch.dict(store_notes.OWN, {"IOS": own}), \
                    mock.patch.object(asc_api, "Api", lambda *a: api), quiet():
                self.assertEqual(asc_listing.main(["k", "i", "s", "1", "--platform", "IOS", "--apply"]), 0)
            self.assertTrue(api.writes)

    def test_older_document_without_addresses(self) -> None:
        fields, privacy, missing = asc_listing.read_fields(
            APPLE_DOC.replace(ADDRESSES, ""), "Notes")
        self.assertNotIn("supportUrl", fields)
        self.assertIsNone(privacy)
        self.assertEqual(len(missing), 3)

    def test_a_lost_address_heading_is_refused(self) -> None:
        for name in lf.ADDRESSES:
            with self.subTest(name), self.assertRaisesRegex(lf.ListingError, name):
                asc_listing.read_fields(APPLE_DOC.replace("## " + name, "Gone"), "Notes")

    def test_keywords_are_counted_in_bytes(self) -> None:
        def read(words: str) -> str:
            return asc_listing.read_fields(APPLE_DOC.replace("\na,b\n", "\n%s\n" % words),
                                           "Notes")[0]["keywords"]
        self.assertEqual(len(read("\u00e9" * 50)), 50)
        with self.assertRaisesRegex(lf.ListingError, "102 bytes, the limit is 100"):
            read("\u00e9" * 51)

    def send(self, api: Apple, apply: bool, want: str | None = None) -> str:
        with quiet() as (out, _):
            v = asc_api.pick_version(api, "1", "IOS", want, apply)
            asc_listing.send_version(api, v, self.fields, apply)
            asc_listing.send_privacy(api, "1", self.privacy, apply)
        return out.getvalue()

    def test_dry_run_shows_old_and_new_and_writes_nothing(self) -> None:
        api = Apple()
        out = self.send(api, False)
        self.assertEqual(api.writes, [])
        self.assertIn("- https://old.example/", out)
        self.assertIn("+ " + GUIDE, out)
        self.assertIn("+ " + PRIVACY, out)

    def test_apply_writes_the_editable_ones_only(self) -> None:
        api = Apple()
        self.send(api, True)
        self.assertEqual(api.writes, ["PATCH /v1/appStoreVersionLocalizations/l1",
                                      "PATCH /v1/appInfoLocalizations/p-next"])
        self.assertEqual(api.texts["supportUrl"], GUIDE)
        self.assertEqual(api.texts["marketingUrl"], SITE)
        self.assertEqual(api.privacy["next"]["privacyPolicyUrl"], PRIVACY)
        api.writes.clear()
        self.send(api, True)
        self.assertEqual(api.writes, [])

    def test_no_open_app_info_goes_on(self) -> None:
        api = Apple(info_state="WAITING_FOR_REVIEW")
        self.assertIn("no app info is open", self.send(api, True))
        self.assertEqual(api.writes, ["PATCH /v1/appStoreVersionLocalizations/l1"])

    def test_version_choice(self) -> None:
        api = Apple()
        self.assertIn("IOS 1.2.3", self.send(api, False))
        with self.assertRaisesRegex(asc_api.AscError, "not|READY_FOR_SALE"):
            self.send(api, True, "9.9.9")
        with self.assertRaisesRegex(asc_api.AscError, "no IOS version 5.0"):
            self.send(api, True, "5.0")
        self.assertEqual(api.writes, [])

    def test_option_without_value(self) -> None:
        with self.assertRaises(asc_api.AscError):
            asc_api.option(["--version", "--apply"], "--version")


class ApplePicturesTest(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = tmp.name
        for n in (2, 10, 1):
            self.put("%02d-x-2560x1600.png" % n, 2560, 1600)

    def put(self, name: str, w: int, h: int) -> None:
        with open(os.path.join(self.folder, name), "wb") as f:
            f.write(png(w, h, name))

    def fill(self, api: Apple, replace: bool = True, apply: bool = True) -> str:
        names = asc_screenshots.local_shots(self.folder, "mac")
        with quiet() as (out, _):
            asc_screenshots.fill(api, "1", "mac", self.folder, names, None, replace, apply,
                                 put=lambda op, blob: None, sleep=lambda s: None)
        return out.getvalue()

    def names(self, api: Apple) -> list[str]:
        return [s["attributes"]["fileName"][:2] for s in api.shots]

    def test_replaces_the_whole_set_in_the_order_of_the_names(self) -> None:
        api = Apple()
        api.add("old.png", "x")
        self.fill(api)
        self.assertEqual(self.names(api), ["01", "02", "10"])
        api.writes.clear()
        self.assertIn("Nothing to send", self.fill(api))
        self.assertEqual(api.writes, [])

    def test_makes_a_missing_set(self) -> None:
        api = Apple()
        api.has_set = False
        self.fill(api, replace=False)
        self.assertEqual(self.names(api), ["01", "02", "10"])

    def test_dry_run_and_missing_replace_write_nothing(self) -> None:
        api = Apple()
        api.add("old.png", "x")
        self.assertIn("1 would be deleted, 3 uploaded", self.fill(api, apply=False))
        with self.assertRaisesRegex(asc_api.AscError, "--replace"):
            self.fill(api, replace=False)
        self.assertEqual(api.writes, [])

    def test_a_list_that_is_late_is_looked_at_again(self) -> None:
        for call in ("PATCH /v1/appScreenshots/", "PATCH /v1/appScreenshotSets/"):
            with self.subTest(call):
                api = Apple()
                api.late, api.late_after = 3, call
                self.fill(api)
                self.assertEqual((self.names(api), api.late), (["01", "02", "10"], 0))

    def test_a_picture_that_never_shows_up_is_an_error(self) -> None:
        api = Apple()
        api.late = 10 ** 9
        clock = iter(range(0, 10 ** 6, 100))
        with mock.patch.object(asc_screenshots.time, "monotonic", lambda: next(clock)), \
                self.assertRaisesRegex(asc_api.AscError, "not in the set after 5 minutes"):
            self.fill(api)

    def test_a_refused_picture_is_an_error(self) -> None:
        with self.assertRaisesRegex(asc_api.AscError, "refused a picture"):
            self.fill(Apple(processed="FAILED"))

    def test_checks_before_anything_is_touched(self) -> None:
        self.put("03-x.png", 2560, 1601)
        with self.assertRaisesRegex(asc_api.AscError, "2560x1601"):
            asc_screenshots.local_shots(self.folder, "mac")
        self.put("03-x.png", 1600, 2560)  # a Mac picture can't stand upright
        with self.assertRaises(asc_api.AscError):
            asc_screenshots.local_shots(self.folder, "mac")
        self.put("03-x.png", 2560, 1600)
        for n in range(20, 27):
            self.put("%d-x.png" % n, 2560, 1600)
        with self.assertRaisesRegex(asc_api.AscError, "11 pictures"):
            asc_screenshots.local_shots(self.folder, "mac")


class WorkflowTest(unittest.TestCase):
    """A submit must do all of this before it sends the version to Apple."""

    def test_submit_refreshes_texts_and_pictures_first(self) -> None:
        text = (ROOT / ".github/workflows/asc-submit-review.yml").read_text(encoding="utf-8")
        steps = [text.index("- name: " + n) for n in (
            "Refresh the listing from the repo", "Refresh the pictures from the repo", "Submit\n")]
        self.assertEqual(steps, sorted(steps))
        for name in ("refresh_listing", "refresh_pictures"):
            self.assertRegex(text, r"%s:\n(?: {8}.*\n)*? {8}default: true" % re.escape(name))


if __name__ == "__main__":
    unittest.main()
