#!/usr/bin/env python3
"""Tests for tool/beta_pin.py: a beta of rclone gets into a test release only.

Its worst failure is silent: a final tag with a beta that goes to the stores.

Run from the repo root: python tool/test_beta_pin.py
"""
from __future__ import annotations

import base64
import hashlib
import io
import json
import os
import re
import sys
import tempfile
import unittest
import zipfile
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import beta_pin as bp  # noqa: E402

VERSION = "v1.77.0-beta.10947.8c7410122"
RELEASE = "env:\n  RCLONE_VERSION: v1.76.1\n"


def zip_of(platform: str, body: bytes = b"beta") -> bytes:
    out = io.BytesIO()
    name = "rclone.exe" if platform.startswith("windows") else "rclone"
    with zipfile.ZipFile(out, "w") as z:
        z.writestr(f"rclone-{VERSION}-{platform}/{name}", body)
    return out.getvalue()


def pin(**changes) -> dict:
    data = {"version": VERSION, "built": "2026-12-21",
            "sha256": {p: hashlib.sha256(zip_of(p)).hexdigest() for p in bp.PLATFORMS}}
    data.update(changes)
    return data


EMPTY = {"version": "", "built": "", "sha256": dict.fromkeys(bp.PLATFORMS, "")}


class ReadTest(unittest.TestCase):
    def test_the_one_in_the_repo_is_empty_or_right(self) -> None:
        bp.read_pin(bp._read(bp.PIN))

    def test_empty_and_full(self) -> None:
        self.assertIsNone(bp.read_pin(json.dumps(EMPTY)))
        self.assertEqual(bp.read_pin(json.dumps(pin())), pin())

    def test_anything_between_is_refused(self) -> None:
        one_missing = dict(pin()["sha256"], **{"linux-arm64": ""})
        for bad in [
            pin(version=""), pin(version="v1.76.1"), pin(version=VERSION[1:]),
            pin(version=VERSION + "/.."), pin(version=VERSION + "\n"), pin(version=7),
            pin(built=""), pin(built="December 21"), pin(sha256=one_missing), pin(sha256={}),
            dict(EMPTY, version=VERSION), dict(EMPTY, sha256=pin()["sha256"]),
            dict(pin(), more=1), [], {},
        ]:
            with self.subTest(bad), self.assertRaises(bp.Refused):
                bp.read_pin(json.dumps(bad))
        with self.assertRaises(bp.Refused):
            bp.read_pin("")


class CheckTest(unittest.TestCase):
    def test_an_empty_pin_is_fine_everywhere(self) -> None:
        for where in [{}, {"tag": "v1.2.0"}, {"branch": "main"}]:
            bp.check(None, "", **where)

    def test_only_test_tags(self) -> None:
        for tag in ["v1.2.0-rc1", "v1.2.0-rc.1", "v1.2.0-beta1", "v1.2.0-beta.12", "v1.2.0-rc"]:
            bp.check(pin(), RELEASE, tag=tag)
        for tag in ["v1.2.0", "1.2.0", "v1.2.0-final", "v1.2.0-rc1-x", "v1.2.0-alpha.1",
                    "v1.2.0\n", "v1.2.0-rc1\n", "latest"]:
            with self.subTest(tag), self.assertRaises(bp.Refused):
                bp.check(pin(), RELEASE, tag=tag)

    def test_not_on_main(self) -> None:
        bp.check(pin(), RELEASE, branch="test/rclone-beta")
        with self.assertRaisesRegex(bp.Refused, "final releases are made from main"):
            bp.check(pin(), RELEASE, branch="main")

    def test_not_older_than_the_stable_pin(self) -> None:
        for stable in ["v1.77.0", "v1.77.1", "v2.0.0"]:
            with self.subTest(stable), self.assertRaises(bp.Refused):
                bp.check(pin(), f"  RCLONE_VERSION: {stable}\n")
        with self.assertRaises(bp.Refused):
            bp.check(pin(), "")
        self.assertRegex(bp._read(bp.RELEASE_YML), bp.STABLE)

    def test_the_commands(self) -> None:
        """What the workflows call, with the pin set."""

        def read(path: str) -> str:
            return json.dumps(pin()) if path == bp.PIN else RELEASE

        with tempfile.TemporaryDirectory() as d, mock.patch("sys.stdout", io.StringIO()):
            bundle = ["bundle", "--platform", "linux-amd64", "--dest", d]
            for ref, args, code in [
                ("refs/tags/v1.2.0", ["check"], 1),
                ("refs/tags/v1.2.0-rc1", ["check"], 0),
                ("refs/tags/v1.2.0", bundle, 1),
                ("refs/pull/7/merge", ["check", "--branch", "main"], 1),
                ("refs/pull/7/merge", ["check", "--branch", "other"], 0),
            ]:
                env = {"GITHUB_REF": ref}
                with self.subTest((ref, args)), mock.patch.dict(os.environ, env), \
                        mock.patch.object(bp, "_read", read), \
                        mock.patch.object(bp, "download", side_effect=AssertionError):
                    self.assertEqual(bp.main(args), code)


class BundleTest(unittest.TestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.dir = folder.name

    def put(self, name: str) -> str:
        path = os.path.join(self.dir, name)
        with open(path, "wb") as f:
            f.write(b"stable")
        return path

    def test_nothing_at_all_without_a_pin(self) -> None:
        path = self.put("rclone")
        fetch = mock.Mock(side_effect=AssertionError)
        self.assertEqual(bp.bundle(None, "linux-amd64", self.dir, fetch), "")
        with open(path, "rb") as f:
            self.assertEqual(f.read(), b"stable")
        self.assertEqual(os.listdir(self.dir), ["rclone"])

    def test_every_platform(self) -> None:
        for platform, name in [("windows-amd64", "rclone.exe"), ("linux-arm64", "rclone")]:
            path = self.put(name)
            got = bp.bundle(pin(), platform, self.dir, lambda v, p: (zip_of(p), ""),
                            lambda _: "rclone " + VERSION)
            self.assertEqual(got, VERSION)
            with open(path, "rb") as f:
                self.assertEqual(f.read(), b"beta")
            with open(os.path.join(self.dir, bp.NOTE), encoding="ascii") as f:
                self.assertEqual(json.load(f), {"version": VERSION, "built": "2026-12-21"})

    def test_another_file_than_the_one_we_looked_at(self) -> None:
        path = self.put("rclone")
        with self.assertRaisesRegex(bp.Refused, "the pin says"):
            bp.bundle(pin(), "linux-amd64", self.dir, lambda v, p: (zip_of(p, b"evil"), ""))
        with open(path, "rb") as f:
            self.assertEqual(f.read(), b"stable")

    def test_another_version_and_no_stable_one(self) -> None:
        fetch = lambda v, p: (zip_of(p), "")  # noqa: E731
        with self.assertRaisesRegex(bp.Refused, "no stable rclone"):
            bp.bundle(pin(), "linux-amd64", self.dir, fetch)
        self.put("rclone")
        with self.assertRaisesRegex(bp.Refused, "the program says"):
            bp.bundle(pin(), "linux-amd64", self.dir, fetch, lambda _: "rclone v1.76.1")


class StoreTest(unittest.TestCase):
    def gh(self, data: dict | None):
        def answer(path: str) -> str:
            if path == "contents/dev?ref=v1.2.0":
                names = ["README.md"] + (["rclone-beta-pin.json"] if data else [])
                return json.dumps([{"name": n} for n in names])
            self.assertEqual(path, f"contents/{bp.PIN}?ref=v1.2.0")
            return json.dumps({"content": base64.b64encode(json.dumps(data).encode()).decode()})
        return answer

    def test_the_tag(self) -> None:
        bp.refuse_in_store("v1.2.0", "", self.gh(None))
        bp.refuse_in_store("v1.2.0", "", self.gh(EMPTY))
        with self.assertRaisesRegex(bp.Refused, "never goes to a store"):
            bp.refuse_in_store("v1.2.0", "", self.gh(pin()))

    def test_when_it_cannot_be_read(self) -> None:
        def fails(path: str) -> str:
            raise bp.Refused("no answer")
        with self.assertRaises(bp.Refused):
            bp.refuse_in_store("v1.2.0", "", fails)
        for tag in ["", "v1.2.0?x=y", "v1.2.0&ref=main", "../x", "-x"]:
            with self.subTest(tag), self.assertRaises(bp.Refused):
                bp.refuse_in_store(tag, "", self.gh(None))

    def test_the_package(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, "a.msix")
            for name, bad in [("rclone.exe", False), (bp.NOTE, True), ("VFS/x/" + bp.NOTE, True)]:
                with zipfile.ZipFile(path, "w") as z:
                    z.writestr(name, "x")
                if bad:
                    with self.assertRaises(bp.Refused):
                        bp.refuse_in_store("v1.2.0", path, self.gh(EMPTY))
                else:
                    bp.refuse_in_store("v1.2.0", path, self.gh(EMPTY))


class WorkflowsTest(unittest.TestCase):
    """That the checks are where they have to be."""

    def text(self, name: str) -> str:
        return bp._read(".github/workflows/" + name)

    def test_release_refuses_before_it_creates_or_builds(self) -> None:
        text = self.text("release.yml")
        first = text.index("beta_pin.py check")
        self.assertLess(first, text.index("gh release create"))
        self.assertLess(first, text.index("  librclone:"))
        self.assertEqual(text.count("beta_pin.py bundle"), 2)
        # Every job waits for that one, or for one that does.
        jobs = re.split(r"^  ([a-z-]+):$", text[text.index("\njobs:"):], flags=re.M)[1:]
        for name, body in zip(jobs[::2], jobs[1::2]):
            if name != "release":
                self.assertRegex(body, r"(?m)^    needs: ", name)

    def test_no_store_package_with_a_beta(self) -> None:
        text = self.text("release.yml")
        step = text[text.index("- name: Build MSIX"):]
        self.assertTrue(step.split("\n")[1].strip() == "if: steps.beta.outputs.version == ''")
        self.assertLess(text.index("id: beta"), text.index("- name: Build MSIX"))
        self.assertLess(text.index("id: beta"), text.index("- name: Sign app binary"))

    def test_the_way_to_the_stores(self) -> None:
        ship = self.text("ship.yml")
        self.assertLess(ship.index("beta_pin.py store"), ship.index('echo "ship=true"'))
        store = self.text("submit-msstore.yml")
        self.assertLess(store.index("beta_pin.py store"), store.index("tool/store_submit.py"))
        # The other lanes build rclone from source, at the stable pin.
        for name in ["publish-play.yml", "mas-release.yml", "ios-release.yml"]:
            self.assertNotIn("beta_pin.py bundle", self.text(name))
        for script in ["dev/desktop/build-librclone.sh", "dev/desktop/build-librclone.ps1",
                       "dev/ios/build-librclone-ios.sh", "dev/android/build-rclone.ps1"]:
            self.assertNotIn("beta-pin", bp._read(script))

    def test_a_pull_request_hears_it_too(self) -> None:
        self.assertIn("beta_pin.py check --branch", self.text("ci.yml"))


if __name__ == "__main__":
    unittest.main()
