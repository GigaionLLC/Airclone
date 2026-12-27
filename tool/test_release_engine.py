#!/usr/bin/env python3
"""Tests for tool/release_engine.py, and that the workflows use it.

Its worst failure is silent: a release without its engine that is called good.

Run from the repo root: python tool/test_release_engine.py
"""
from __future__ import annotations

import contextlib
import io
import os
import re
import sys
import tarfile
import tempfile
import unittest
import zipfile
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import release_engine as r  # noqa: E402


def workflow(name: str) -> str:
    path = os.path.join(HERE, "..", ".github", "workflows", name)
    with open(path, encoding="utf-8") as f:
        return f.read()


class Files(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = tmp.name
        patch = mock.patch.object(r, "SMALLEST", 4)
        patch.start()
        self.addCleanup(patch.stop)

    def make(self, name: str, inside: dict[str, bytes]) -> str:
        path = os.path.join(self.dir, name)
        if name.endswith(".tar.gz"):
            with tarfile.open(path, "w:gz") as t:
                for n, body in inside.items():
                    info = tarfile.TarInfo(f"./{n}")
                    info.size = len(body)
                    t.addfile(info, io.BytesIO(body))
        else:
            with zipfile.ZipFile(path, "w") as z:
                for n, body in inside.items():
                    z.writestr(n, body)
        return path

    def run_on(self, *paths: str) -> tuple[int, str]:
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = r.main(list(paths))
        return code, out.getvalue()

    def test_every_file_with_each_engine_gone_or_empty(self):
        for name, engines in r.ENGINES.items():
            full = {"airclone": b"x", **{e: b"engine" for e in engines}}
            with self.subTest(name):
                self.assertEqual(self.run_on(self.make(name, full))[0], 0)
            for e in engines:
                for left in ({}, {e: b""}, {e + ".txt": b"engine"}):
                    rest = {k: v for k, v in full.items() if k != e}
                    with self.subTest(name, without=e, left=left):
                        code, out = self.run_on(self.make(name, {**rest, **left}))
                        self.assertEqual(code, 1)
                        self.assertIn(e, out)

    def test_one_bad_file_among_good_ones(self):
        good = self.make("airclone.msix", {e: b"engine" for e in r.WINDOWS})
        bad = self.make("airclone-macos.zip", {"Airclone.app/x": b"engine"})
        for order in ((good, bad), (bad, good)):
            self.assertEqual(self.run_on(*order)[0], 1)

    def test_damaged_missing_and_unknown(self):
        for name in ("airclone-macos.zip", "airclone-linux-x64.tar.gz"):
            path = os.path.join(self.dir, name)
            self.assertEqual(self.run_on(path)[0], 1)
            with open(path, "wb") as f:
                f.write(b"not an archive")
            self.assertEqual(self.run_on(path)[0], 1)
        self.assertEqual(self.run_on(self.make("other.zip", {}))[0], 2)
        self.assertEqual(self.run_on()[0], 2)


class Workflows(unittest.TestCase):
    def test_no_leg_goes_on_without_the_library(self):
        steps = re.split(r"\n      - ", workflow("release.yml"))
        loads = [s for s in steps if "actions/download-artifact" in s
                 and re.search(r"name: (librclone-|\$\{\{ matrix\.librclone)", s)]
        self.assertEqual(len(loads), 3, "Windows, Linux and macOS")
        for s in loads:
            self.assertNotIn("continue-on-error", s)

    def test_every_file_is_asked_when_it_is_made(self):
        text = workflow("release.yml")
        asked = " ".join(re.findall(r"release_engine\.py ([^\n]+)", text))
        for name in ("airclone-windows-x64.zip", "airclone.msix", "airclone-macos.zip",
                     "${{ matrix.tarball }}", "airclone-android-*.apk", "airclone-playstore.aab"):
            self.assertIn(name, asked)

    def test_promotion_knows_every_file(self):
        text = workflow("promote-release.yml")
        self.assertIn("release_engine.py", text)
        for name in r.ENGINES:
            self.assertRegex(text, rf"(?m)^\s*(expected=\")?{re.escape(name)}\"?$")

    def test_the_real_engine_tests_of_the_app_run(self):
        text = workflow("ci.yml")
        self.assertIn('echo "AIRCLONE_RCLONE=$bin" >> "$GITHUB_ENV"', text)
        self.assertRegex(text, r"(?m)^ +flutter test test/engine_program_test\.dart$")
        self.assertIn("--dart-define=AIRCLONE_MAS=true", text)

    def test_a_pull_request_gets_our_mac_only_when_it_is_ours(self):
        """Every workflow that a pull request can start, and that wants a Mac.

        A branch of Dependabot is in this repository too, but what it brings is
        from others."""
        own = ("(github.event_name != 'pull_request' || github.event.pull_request"
               ".head.repo.full_name == github.repository && github.event"
               ".pull_request.user.login != 'dependabot[bot]') && vars.MAC_RUNNER")
        folder = os.path.join(HERE, "..", ".github", "workflows")
        found = []
        for name in sorted(os.listdir(folder)):
            if not name.endswith(".yml"):
                continue
            text = workflow(name)
            uses = [line for line in text.split("\n")
                    if ("vars.MAC_RUNNER" in line or "vars.IOS_RUNNER" in line)
                    and "runs-on:" in line]
            if uses and re.search(r"(?m)^  pull_request:", text):
                found.append(name)
                for line in uses:
                    self.assertIn(own, line, name)
            else:
                for line in uses:
                    self.assertRegex(line, r"github\.event_name != 'pull_request'")
        self.assertEqual(found, ["ci.yml", "macos-runner.yml"])


if __name__ == "__main__":
    unittest.main()
