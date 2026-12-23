#!/usr/bin/env python3
"""Tests for tool/check_names.py. The names that must be found are put together
here, so that this file does not fail the check itself.

Run from the repo root: python tool/test_check_names.py
"""
from __future__ import annotations

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_names as cn  # noqa: E402

WHO = "k4" + "rla"


class Names(unittest.TestCase):
    def assertFound(self, text: str, what: str):
        self.assertEqual([w for _, w in cn.findings(text)], ["the " + what], text)

    def assertFine(self, text: str):
        self.assertEqual(cn.findings(text), [], text)

    def test_home_folders(self):
        for path in (r"C:\Users\%s\AppData", r"C:\\Users\\%s\\x", "D:/Users/%s/x", "c:/users/%s",
                     "`/home/%s/.config`", "'/Users/%s/Library'", "file:///home/%s/x"):
            self.assertFound(path % WHO, "home folder of a real person")

    def test_invented_people(self):
        for path in (r"C:\Users\me\AppData", "/home/someone/.config", "/Users/<you>/x", "C:/Users/ME",
                     "/home/$USER/x", r"C:\Users\%USERNAME%\x", "see /home/me."):
            self.assertFine(path)

    def test_what_is_no_home_folder(self):
        for text in ("https://example.com/home/news", "lib/home/page.dart", "docs/users/guide.md", "/homes/x"):
            self.assertFine(text)

    def test_computers(self):
        for start in ("DESKTOP", "LAPTOP", "WIN"):
            self.assertFound("on " + start + "-" + "7QK2M9B", "name of a real computer")
        for text in ("WIN-WINDOWS", "DESKTOP-EXAMPLE", "WIN-1234567", "LAPTOP-SIZED"):
            self.assertFine(text)

    def test_remotes_in_a_log(self):
        self.assertFound("2026/01/02 03:04:05 NOTICE: ZZ99" + "-ARCHIVE: No host key", "name of a real remote")
        self.assertFound("ERROR : x: Encrypted drive 'NAS" + "-7:' doesn't", "name of a real remote")
        for text in ("NOTICE: AB1234-EXAMPLE: No host key", "drive 'S3-HOME:' doesn't", "drive 'X:'",
                     "ERROR : rc: failed", "INFO  : big.iso: Copied", "NOTICE: 5etumoc8orqj4ia1: Skipped"):
            self.assertFine(text)

    def test_the_line_is_right(self):
        self.assertEqual(cn.findings("a\nb\n/home/" + WHO)[0][0], 3)

    def test_this_repository(self):
        os.chdir(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
        self.assertEqual(cn.main([]), 0)


if __name__ == "__main__":
    unittest.main()
