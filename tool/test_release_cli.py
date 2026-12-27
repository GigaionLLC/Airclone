#!/usr/bin/env python3
"""Tests for tool/release_cli.py, and that the workflows use it.

Its worst failure is silent: a package without airclone-cli that is called
complete.

Run from the repo root: python tool/test_release_cli.py
"""
from __future__ import annotations

import contextlib
import fnmatch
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
import release_cli as r  # noqa: E402


def workflow(name: str) -> str:
    return read(os.path.join(HERE, "..", ".github", "workflows", name))


def read(path: str) -> str:
    with open(path, encoding="utf-8") as f:
        return f.read()


class Files(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = tmp.name
        patch = mock.patch.object(r, "SMALLEST", 3)
        patch.start()
        self.addCleanup(patch.stop)

    def make(
        self,
        name: str,
        inside: dict[str, bytes],
        modes: dict[str, int] | None = None,
    ) -> str:
        path = os.path.join(self.dir, name)
        if name.endswith(".tar.gz"):
            with tarfile.open(path, "w:gz") as t:
                for n, body in inside.items():
                    info = tarfile.TarInfo(f"./{n}")
                    info.size = len(body)
                    info.mode = (modes or {}).get(n, 0o755)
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

    def test_every_file_has_the_program_beside_the_app(self):
        for name, programs in r.CLIS.items():
            with self.subTest(name):
                full = {exe: b"cli" for exe in programs}
                self.assertEqual(self.run_on(self.make(name, full))[0], 0)
                self.assertEqual(
                    self.run_on(self.make(name, {"other": b"cli"}))[0], 1
                )

    def test_tarball_accepts_root_or_bundle_folder(self):
        for name in ("airclone-linux-x64.tar.gz", "airclone-linux-arm64.tar.gz"):
            for where in ("airclone-cli", "bundle/airclone-cli"):
                with self.subTest(name, where=where):
                    path = self.make(name, {where: b"cli"})
                    self.assertEqual(self.run_on(path)[0], 0)

    def test_missing_empty_or_not_executable(self):
        for name, exe in ((n, e) for n, all_ in r.CLIS.items() for e in all_):
            full = {e: b"cli" for e in r.CLIS[name]}
            rest = {e: body for e, body in full.items() if e != exe}
            for left in ({}, {exe: b""}, {exe + ".txt": b"cli"}):
                inside = {**rest, **left}
                with self.subTest(name, inside=inside):
                    code, out = self.run_on(self.make(name, inside))
                    self.assertEqual(code, 1)
                    self.assertIn(exe.rsplit("/", 1)[-1], out)
            if name.endswith(".tar.gz"):
                path = self.make(name, full, modes={exe: 0o644})
                code, out = self.run_on(path)
                self.assertEqual(code, 1)
                self.assertIn("not executable", out)

    def test_one_bad_file_among_good_ones(self):
        good = self.make("airclone.msix", {e: b"cli" for e in r.CLIS["airclone.msix"]})
        bad = self.make("airclone-macos.zip", {"Airclone.app/x": b"cli"})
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
    def test_every_archive_is_asked_when_it_is_made(self):
        text = workflow("release.yml")
        for name in (
            "airclone-windows-x64.zip",
            "airclone.msix",
            "airclone-macos.zip",
        ):
            self.assertRegex(text, rf"release_cli\.py {re.escape(name)}")
        self.assertRegex(text, r"release_cli\.py \$\{\{ matrix\.tarball \}\}")
        self.assertIn("release_cli.py", workflow("linux-runner.yml"))

    def test_each_desktop_job_builds_the_console_program(self):
        release = workflow("release.yml")
        runner = workflow("linux-runner.yml")
        self.assertGreaterEqual(release.count("tool/build_cli.dart"), 3)
        self.assertGreaterEqual(runner.count("tool/build_cli.dart"), 2)
        self.assertRegex(
            release,
            r"tool/build_cli\.dart --out build/windows/x64/runner/Release",
        )
        self.assertRegex(
            release,
            r"tool/build_cli\.dart --out \"\$BUNDLE\"",
        )
        self.assertRegex(
            release,
            r"tool/build_cli\.dart --out build/airclone-cli-macos-\$\{\{ matrix\.arch \}\}",
        )

    def test_macos_has_both_programs_and_signs_them_first(self):
        text = workflow("release.yml")
        macos_cli = text[text.index("  macos-cli:") : text.index("  macos:", text.index("  macos-cli:"))]
        self.assertIn("os: macos-latest, arch: arm64", macos_cli)
        self.assertIn("os: macos-15-intel, arch: x64", macos_cli)
        # A Dart program joined with lipo starts and finds no code to run.
        self.assertNotRegex(text, r"lipo -create[^\n]*(cli|ARM|X64)")
        self.assertIn("dev/macos/airclone-cli-launcher.c", text)
        self.assertIn("name: airclone-cli-macos-arm64", text)
        self.assertIn("name: airclone-cli-macos-x64", text)
        helper_sign = text.index(
            '--entitlements "$GITHUB_WORKSPACE/dev/macos/airclone-cli.entitlements"'
        )
        app_sign = text.index("--entitlements macos/Runner/Release.entitlements")
        self.assertLess(helper_sign, app_sign)
        ent = read(
            os.path.join(HERE, "..", "dev", "macos", "airclone-cli.entitlements")
        )
        self.assertIn(
            "<key>com.apple.security.cs.allow-unsigned-executable-memory</key>", ent
        )

    def test_no_unnamed_download_can_pick_up_the_macos_cli_slices(self):
        text = workflow("release.yml")
        steps = re.split(r"\n      - ", text)
        unnamed = 0
        for step in steps:
            if "actions/download-artifact" not in step:
                continue
            if re.search(r"(?m)^\s+name:\s", step):
                continue
            unnamed += 1
            match = re.search(r"(?m)^\s+pattern:\s*(\S+)", step)
            self.assertIsNotNone(match, step[:300])
            pattern = match.group(1)
            for artifact in (
                "airclone-cli-macos-arm64",
                "airclone-cli-macos-x64",
            ):
                self.assertFalse(
                    fnmatch.fnmatch(artifact, pattern),
                    f"{pattern} would download {artifact} into a list step",
                )
        self.assertEqual(unnamed, 1, "only the checksums job uses a pattern")
        self.assertIn("pattern: release-*", text)

    def test_linux_flatpak_manifest_keeps_the_dart_snapshot(self):
        manifest = read(
            os.path.join(
                HERE, "..", "app", "linux", "packaging", "com.gigaionllc.airclone.yml"
            )
        )
        self.assertIn("strip: false", manifest)
        self.assertIn("no-debuginfo: true", manifest)

    def test_linux_appimage_and_flatpak_checks_fail_on_a_missing_or_broken_helper(self):
        script = read(
            os.path.join(HERE, "..", "dev", "linux", "build-appimage.sh")
        )
        self.assertIn("usr/bin/airclone-cli is missing", script)
        self.assertIn("did not print its help", script)
        # linuxdeploy runs patchelf over the AppDir, which strips the appended
        # Dart AOT snapshot. The helper is kept outside AppDir during that pass.
        self.assertIn('CLI_STASH="$WORK/airclone-cli"', script)
        self.assertLess(
            script.index('CLI_STASH="$WORK/airclone-cli"'),
            script.index('--executable "$APPDIR/usr/bin/airclone"'),
        )
        self.assertGreater(
            script.index('mv "$CLI_STASH" "$APPDIR/usr/bin/airclone-cli"'),
            script.index('--executable "$APPDIR/usr/bin/airclone"'),
        )
        manifest = read(
            os.path.join(
                HERE, "..", "app", "linux", "packaging", "com.gigaionllc.airclone.yml"
            )
        )
        self.assertIn("airclone-cli-launcher /app/bin/airclone-cli", manifest)
        flatpak = read(
            os.path.join(HERE, "..", "dev", "linux", "build-flatpak.sh")
        )
        self.assertIn("airclone-cli-launcher", flatpak)
        # flatpak-spawn waits for its command: the launcher must return at once
        # and leave the hidden app alive in the new sandbox, or the caller's
        # sandbox (and any stdout pipe) stays open until the app ends.
        self.assertIn('if [ "${1:-}" = "--assistant-host" ]; then', flatpak)
        self.assertIn('/app/airclone/airclone "$@" </dev/null >/dev/null 2>&1 &', flatpak)


if __name__ == "__main__":
    unittest.main()
