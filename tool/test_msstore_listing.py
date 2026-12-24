#!/usr/bin/env python3
"""Tests for tool/msstore_listing.py: what it refuses, and the real files.

The last class reads the listing and screenshots in this repo, so a text that
is too long, or a new screenshot without a caption, fails here and not half
way through a release.

Run from anywhere: python tool/test_msstore_listing.py
"""
from __future__ import annotations

import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import msstore_listing as ml  # noqa: E402
from test_store_submit import LISTING_DOC, png  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def replace_block(heading: str, text: str) -> str:
    """LISTING_DOC with another text in one block."""
    start = LISTING_DOC.index("```\n", LISTING_DOC.index(f"## {heading}")) + 4
    return LISTING_DOC[:start] + text + LISTING_DOC[LISTING_DOC.index("\n```", start):]


class Texts(unittest.TestCase):
    def problems(self, doc: str) -> str:
        return "\n".join(ml.read_texts(doc, ml.Listing()))

    def test_good(self) -> None:
        listing = ml.Listing()
        self.assertEqual(ml.read_texts(LISTING_DOC, listing), [])
        self.assertEqual(listing.addresses, {"websiteUrl": "https://airclone.app/"})
        self.assertEqual(len(listing.notes), 2)  # the two addresses that are not there

    def test_first_block_counts_and_text_between_is_skipped(self) -> None:
        doc = LISTING_DOC.replace("## Short description (<= 270 chars)\n",
                                  "## Short description (<= 270 chars)\n\nA note.\n")
        doc = doc.replace("Short.\n```", "Short.\n```\n\n```\nsecond\n```")
        listing = ml.Listing()
        self.assertEqual(ml.read_texts(doc, listing), [])
        self.assertEqual(listing.texts["shortDescription"], "Short.")

    def test_missing_heading_and_missing_block(self) -> None:
        for heading in (*ml.TEXTS, *ml.LISTS):
            with self.subTest(heading):
                self.assertIn(f'"## {heading}" is missing',
                              self.problems(LISTING_DOC.replace(f"## {heading}", "## Other")))
                # Without a block of its own it must not take the next one.
                self.assertIn(f'"## {heading}" has no text',
                              self.problems(LISTING_DOC.replace(
                                  f"## {heading}", f"## {heading}\n\n## Other {heading}")))
                self.assertIn(f'"## {heading}" has no text',
                              self.problems(replace_block(heading, " ")))

    def test_open_block_and_double_heading(self) -> None:
        self.assertIn("no closing", self.problems(LISTING_DOC.rstrip().removesuffix("```")))
        self.assertIn("twice", self.problems(LISTING_DOC + "\n## Keywords\n\n```\nx\n```\n"))

    def test_a_badly_merged_file_is_refused(self) -> None:
        """Conflict markers and swallowed sections must never reach customers."""
        for marker in ("<<<<<<< HEAD", "=======", ">>>>>>> feat/x", "||||||| base"):
            with self.subTest(marker):
                self.assertIn("merge conflict",
                              self.problems(LISTING_DOC.replace("More text", f"{marker}\nMore text")))
                # Between two blocks as well: the file was not merged to the end.
                self.assertIn("merge conflict",
                              self.problems(LISTING_DOC.replace(
                                  "## Keywords", f"{marker}\n\n## Keywords")))
        self.assertEqual(self.problems(LISTING_DOC.replace("More text", "== More text")), "")

    def test_a_block_that_swallowed_the_next_section_is_refused(self) -> None:
        for heading, following in (("Description", "Short description"),
                                   ("Keywords", "Website address")):
            with self.subTest(heading):
                # The end of one block and the start of the next one are lost.
                start = LISTING_DOC.index("\n```\n", LISTING_DOC.index(f"## {heading}") + len(
                    heading) + 30)
                following_at = LISTING_DOC.index(f"## {following}")
                opening = LISTING_DOC.index("```\n", following_at)
                doc = (LISTING_DOC[:start] + "\n\n" + LISTING_DOC[following_at:opening]
                       + LISTING_DOC[opening + 4:])
                self.assertIn(f'the block under "## {heading}" runs into', self.problems(doc))
        # Only the end is lost, and the next block opens with a language name.
        doc = LISTING_DOC.replace("with a dash.\n```\n\n## Short description (<= 270 chars)\n\n```",
                                  "with a dash.\n\n```text")
        self.assertIn('the block under "## Description" runs into', self.problems(doc))

    def test_limits(self) -> None:
        two = "Airclone.\nThe Visual C++ runtime is included.\n"
        for heading, good, bad in (
            ("Description", two + "x" * (10000 - len(two)), two + "x" * (10001 - len(two))),
            ("Short description", "x" * 270, "x" * 271),
            ("Short description", "\U0001f600" * 135, "\U0001f600" * 136),  # counts as two
            ("Copyright and trademark info", "x" * 200, "x" * 201),
            ("Applicable license terms", "x" * 10000, "x" * 10001),
            ("Product features", "\n".join(f"f{i}" for i in range(20)),
             "\n".join(f"f{i}" for i in range(21))),
            ("Product features", "x" * 200, "x" * 201),
            ("Keywords", "\n".join("abcdefg"), "\n".join("abcdefgh")),
            ("Keywords", "x" * 40, "x" * 41),
            ("Keywords", "\n".join(f"a b {i}" for i in range(7)),
             "\n".join(f"a b {i}" for i in range(6)) + "\na b c d"),
        ):
            with self.subTest(heading, bad=bad[:30]):
                self.assertEqual(self.problems(replace_block(heading, good)), "")
                self.assertIn("is the limit", self.problems(replace_block(heading, bad)))

    def test_runtime_sentence_must_be_in_the_first_two_lines(self) -> None:
        for text in ("Airclone.\nNothing else to install.\nVisual C++ runtime included.",
                     "Airclone.\n\nThe Visual C++ runtime is included.",
                     "Airclone.\nVisual C++ is nice."):
            with self.subTest(text):
                self.assertIn("10.2.4.1", self.problems(replace_block("Description", text)))

    def test_addresses(self) -> None:
        for text in ("http://airclone.app/", "airclone.app", "https://a.app/\nhttps://b.app/",
                     "https://a.app/ x"):
            with self.subTest(text):
                self.assertIn("not one https:// address",
                              self.problems(replace_block("Website address", text)))
        self.assertIn('"## Website address" has no text',
                      self.problems(replace_block("Website address", "")))


class Pictures(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = tmp.name
        self.captions = os.path.join(tmp.name, "captions.txt")

    def problems(self, files: dict[str, bytes], captions: str = "a.png | A\n") -> str:
        for name, data in files.items():
            with open(os.path.join(self.dir, name), "wb") as f:
                f.write(data)
        with open(self.captions, "w", encoding="utf-8") as f:
            f.write(captions)
        self.listing = ml.Listing()
        return "\n".join(ml.read_pictures(self.dir, self.captions, self.listing))

    def test_sizes(self) -> None:
        for size, ok in (((1366, 768), True), ((768, 1366), True), ((3840, 2160), True),
                         ((1365, 768), False), ((1920, 767), False), ((3841, 2160), False)):
            with self.subTest(size):
                self.assertEqual(self.problems({"a.png": png(*size)}) == "", ok)

    def test_refused(self) -> None:
        self.assertIn("no .png", self.problems({}))
        self.assertIn("no caption", self.problems({"a.png": png()}, "# nothing\n"))
        self.assertIn("caption has 201", self.problems({"a.png": png()}, "a.png|" + "x" * 201))
        self.assertIn("not a PNG", self.problems({"a.png": b"JFIF" * 20}))
        self.assertIn("only .png", self.problems({"a.png": png(), "b.jpg": b"x"}))

    def test_conflict_markers_in_the_captions(self) -> None:
        self.assertIn("merge conflict", self.problems(
            {"a.png": png()}, "<<<<<<< HEAD\na.png | A\n=======\na.png | B\n>>>>>>> feat/x\n"))

    def test_too_many(self) -> None:
        files = {f"{i:02}.png": png() for i in range(11)}
        self.assertIn("10 is the limit",
                      self.problems(files, "\n".join(f"{n} | x" for n in files)))

    def test_order_and_names(self) -> None:
        self.assertEqual(self.problems({"b.png": png(), "a.png": png(rest=b"1")},
                                       "b.png | B\na.png | A\nnot-there.png | X\n"), "")
        self.assertEqual([p.caption for p in self.listing.pictures], ["A", "B"])
        before = self.listing.pictures[0].name
        self.problems({"a.png": png(rest=b"2")}, "b.png | B\na.png | A\n")
        self.assertNotEqual(self.listing.pictures[0].name, before)  # changed: a new name


class OurFiles(unittest.TestCase):
    def test_the_listing_in_this_repo_can_be_sent(self) -> None:
        ml.load(*(os.path.join(ROOT, p) for p in (ml.LISTING, ml.SCREENSHOTS, ml.CAPTIONS)))


if __name__ == "__main__":
    unittest.main()
