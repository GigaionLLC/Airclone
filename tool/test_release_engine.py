#!/usr/bin/env python3
"""Tests for tool/release_engine.py, and that the workflows use it.

Its worst failure is silent: a release without its engine that is called good.

Run from the repo root: python tool/test_release_engine.py
"""
from __future__ import annotations

import contextlib
import hashlib
import io
import json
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
import desktop_engines as de  # noqa: E402
import engine_versions  # noqa: E402
import release_engine as r  # noqa: E402


def workflow(name: str) -> str:
    path = os.path.join(HERE, "..", ".github", "workflows", name)
    with open(path, encoding="utf-8") as f:
        return f.read()


def full_desktop(name: str) -> dict[str, bytes]:
    """A complete archive's contents for a desktop release file."""
    platform = r.DESKTOP[name]
    older_program = name in r.OLDER_PROGRAM
    files, current, prefix = r.desktop_files(platform, older_program=older_program)
    data = engine_versions.read()
    versions = [data["current"]["version"], data["older"]["version"]]
    inside: dict[str, bytes] = {"airclone": b"x"}
    for path in files:
        inside[path] = b"engine"
    entries = [{
        "version": versions[0], "kind": "library",
        "sha256": hashlib.sha256(b"engine").hexdigest(),
    }]
    for version in versions[1:]:
        if older_program:
            program = de.program_name(version, platform == "windows")
            entries.append({"version": version, "kind": "program",
                            "file": program,
                            "sha256": hashlib.sha256(b"engine").hexdigest()})
        library = de.library_name(platform, version)
        entries.append({"version": version, "kind": "library",
                        "file": library,
                        "sha256": hashlib.sha256(b"engine").hexdigest()})
    inside[f"{prefix}/engines.json"] = json.dumps({"engines": entries}).encode()
    for version in versions:
        inside[f"{prefix}/licenses/rclone-{version}.txt"] = de.license_text(
            version).encode("ascii")
    return inside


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

    def test_every_desktop_file_has_its_engines(self):
        for name in r.DESKTOP:
            full = full_desktop(name)
            with self.subTest(name, case="full"):
                self.assertEqual(self.run_on(self.make(name, full))[0], 0)
            for engine in r.ENGINES[name]:
                rest = {k: v for k, v in full.items() if k != engine}
                with self.subTest(name, without=engine):
                    code, out = self.run_on(self.make(name, rest))
                    self.assertEqual(code, 1)
                    self.assertIn(engine, out)
                with self.subTest(name, empty=engine):
                    inside = dict(full)
                    inside[engine] = b""
                    code, out = self.run_on(self.make(name, inside))
                    self.assertEqual(code, 1)
                    self.assertIn(engine, out)

    def test_engines_json_hash_extra_file_licence_and_beta(self):
        full = full_desktop("airclone-linux-x64.tar.gz")
        # One listed file changed after the list was written.
        inside = dict(full)
        inside["engines/librclone-v1.75.2.so"] = b"changed"
        code, out = self.run_on(self.make("airclone-linux-x64.tar.gz", inside))
        self.assertEqual(code, 1)
        self.assertIn("SHA-256", out)
        # A stale engine from an older pin is found.
        inside = dict(full)
        inside["engines/rclone-v1.70.0"] = b"engine"
        code, out = self.run_on(self.make("airclone-linux-x64.tar.gz", inside))
        self.assertEqual(code, 1)
        self.assertIn("not part of this release", out)
        # Licence missing.
        inside = dict(full)
        inside.pop("engines/licenses/rclone-v1.75.2.txt")
        code, out = self.run_on(self.make("airclone-linux-x64.tar.gz", inside))
        self.assertEqual(code, 1)
        # A beta note in the Store package is refused.
        inside = full_desktop("airclone.msix")
        inside["rclone-beta.json"] = b"{}"
        code, out = self.run_on(self.make("airclone.msix", inside))
        self.assertEqual(code, 1)
        self.assertIn("beta", out)

    def test_direct_downloads_carry_no_older_program_but_msix_does(self):
        for name in ("airclone-windows-x64.zip",
                     "airclone-linux-x64.tar.gz",
                     "airclone-linux-arm64.tar.gz",
                     "airclone-macos.zip"):
            full = full_desktop(name)
            platform = r.DESKTOP[name]
            _, _, prefix = r.desktop_files(platform, older_program=True)
            old_program = cmd = (f"{prefix}/rclone-v1.75.2.exe"
                                 if platform == "windows"
                                 else f"{prefix}/rclone-v1.75.2")
            with self.subTest(name):
                self.assertEqual(self.run_on(self.make(name, full))[0], 0)
                inside = dict(full)
                inside[old_program] = b"engine"
                code, out = self.run_on(self.make(name, inside))
                self.assertEqual(code, 1)
                self.assertIn("not part of this release", out)
        # MSIX must have the older program, with its manifest entry.
        store = full_desktop("airclone.msix")
        self.assertIn("engines/rclone-v1.75.2.exe", store)
        without = {k: v for k, v in store.items()
                   if k != "engines/rclone-v1.75.2.exe"}
        code, out = self.run_on(self.make("airclone.msix", without))
        self.assertEqual(code, 1)
        self.assertIn("engines/rclone-v1.75.2.exe", out)
        doc = json.loads(store["engines/engines.json"].decode())
        self.assertEqual({(e["version"], e["kind"]) for e in doc["engines"]},
                         {("v1.76.1", "library"),
                          ("v1.75.2", "library"),
                          ("v1.75.2", "program")})

    def test_a_c_header_in_engines_is_refused(self):
        full = full_desktop("airclone-linux-x64.tar.gz")
        inside = dict(full)
        inside["engines/librclone-v1.75.2.h"] = b"// header"
        code, out = self.run_on(self.make("airclone-linux-x64.tar.gz", inside))
        self.assertEqual(code, 1)
        self.assertIn("engines/librclone-v1.75.2.h is not part of this release",
                      out)

    def test_android_files_keep_their_places(self):
        for name, extra in (
            ("airclone-android-x86_64.apk", "feature-delivery.properties"),
            ("airclone-playstore.aab", "base/lib/x86_64/librclone_175.so"),
        ):
            full = {e: b"engine" for e in r.ENGINES[name]}
            with self.subTest(name):
                code, out = self.run_on(self.make(name, {**full, extra: b"x"}))
                self.assertEqual(code, 1)
                self.assertIn(extra, out)
            self.assertEqual(self.run_on(self.make(name, full))[0], 0)

    def test_one_bad_file_among_good_ones(self):
        good = self.make("airclone.msix", full_desktop("airclone.msix"))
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
        self.assertIn("desktop_engines.py verify", text)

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

    def test_our_mac_is_asked_for_only_by_what_it_takes(self):
        """Our Mac takes a push, a run by hand and a pull request of our own.

        A fork's code must not run on it, nor Dependabot's: its branch is in
        this repository, but what it brings is from others. And while a job of
        any other event waits for it, it takes no job at all."""
        ours = ("github.event.pull_request.head.repo.full_name == github.repository"
                " && github.event.pull_request.user.login != 'dependabot[bot]')"
                " && vars.MAC_RUNNER")
        unless_pull = "(github.event_name != 'pull_request' || " + ours
        only = ("(github.event_name == 'push' || github.event_name == "
                "'workflow_dispatch' || github.event_name == 'pull_request' && " + ours)
        folder = os.path.join(HERE, "..", ".github", "workflows")
        found = []
        for name in sorted(os.listdir(folder)):
            if not name.endswith((".yml", ".yaml")):
                continue
            text = workflow(name)
            uses = [line for line in text.split("\n")
                    if ("vars.MAC_RUNNER" in line or "vars.IOS_RUNNER" in line)
                    and not line.lstrip().startswith("#")]
            if not uses:
                continue
            block = re.search(r"(?m)^on:[ \t]*\n((?:(?:[ \t#].*)?\n)+)", text)
            self.assertIsNotNone(block, f"{name}: write `on:` as a block")
            events = set(re.findall(r"(?m)^  ([a-z_]+):", block.group(1)))
            self.assertTrue(events, name)
            other = events - {"push", "pull_request", "workflow_dispatch"}
            if "pull_request" in events or other:
                found.append(name)
            for line in uses:
                self.assertIn("runs-on:", line, name)
                if other:
                    # Named one by one: "not a pull request" lets these through.
                    self.assertIn(only, line, f"{name} can start on {other}")
                elif "pull_request" in events:
                    self.assertTrue(only in line or unless_pull in line, name)
                else:
                    self.assertIn("github.event_name != 'pull_request'", line, name)
        self.assertEqual(found, ["ci.yml", "macos-runner.yml"])


if __name__ == "__main__":
    unittest.main()
