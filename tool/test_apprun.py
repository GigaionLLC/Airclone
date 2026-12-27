#!/usr/bin/env python3
"""Tests for the start script of the AppImage (in dev/linux/build-appimage.sh).

v1.4.0-rc2 started the hidden app without choosing its libraries. It worked on
GitHub's machines, which have them all, and nowhere one was missing.

Run from the repo root: python tool/test_apprun.py
"""
from __future__ import annotations

import os
import re
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
BUILD = os.path.join(HERE, "..", "dev", "linux", "build-appimage.sh")
MISSING = "libairclone-nobody-has-this.so.9"


@unittest.skipUnless(sys.platform == "linux", "the AppImage is for Linux")
class AppRun(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = os.path.realpath(tmp.name)
        with open(BUILD, encoding="utf-8") as f:
            script = re.search(r"<<'APPRUN'\n(.*?)\nAPPRUN\n", f.read(), re.S)
        self.write("AppRun", script.group(1) + "\n")
        for name in ("airclone", "airclone-cli"):
            self.write(f"usr/bin/{name}",
                       f'#!/bin/sh\necho "{name} [$*] [$LD_LIBRARY_PATH]"\n')
        self.ours = f"{self.dir}/usr/lib/prefer-system/{MISSING}"
        os.makedirs(self.ours)
        self.write(f"usr/lib/prefer-system/{MISSING}/version", "1.0\n")

    def write(self, name: str, text: str):
        path = os.path.join(self.dir, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
        os.chmod(path, 0o755)

    def start(self, *args: str, image: str = "/x/Airclone.AppImage", by="AppRun") -> str:
        return subprocess.run(
            [os.path.join(self.dir, by), *args], check=True, text=True,
            stdout=subprocess.PIPE, env={"PATH": "/usr/bin:/bin", "APPIMAGE": image},
        ).stdout

    def test_the_window_and_the_hidden_app_get_the_same_libraries(self):
        window, hidden = self.start(), self.start("--assistant-host")
        self.assertIn(self.ours, window)
        self.assertTrue(hidden.startswith("airclone [--assistant-host] "))
        self.assertEqual(hidden.split(" [")[-1], window.split(" [")[-1])

    def test_the_hidden_app_is_the_app_under_any_name(self):
        os.symlink("AppRun", os.path.join(self.dir, "airclone-cli"))
        for start in ({"image": "/x/airclone-cli"}, {"by": "airclone-cli"}):
            hidden = self.start("--assistant-host", **start)
            self.assertTrue(hidden.startswith("airclone [--assistant-host] "), hidden)
            self.assertIn(self.ours, hidden)
            self.assertTrue(self.start("ls", **start).startswith("airclone-cli [ls] "))

    def test_the_console_program_by_its_word(self):
        self.assertTrue(self.start("airclone-cli", "ls", "a b").startswith("airclone-cli [ls a b] "))


if __name__ == "__main__":
    unittest.main()
