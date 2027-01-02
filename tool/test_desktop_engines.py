#!/usr/bin/env python3
"""Tests for tool/desktop_engines.py and tool/build_desktop_libraries.py.

Run from the repo root: python tool/test_desktop_engines.py
"""
from __future__ import annotations

import ast
import contextlib
import ctypes
import hashlib
import io
import json
import os
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_desktop_libraries as builder  # noqa: E402
import desktop_engines as de  # noqa: E402

PIN = {
    "current": {"version": "v1.76.1"},
    "older": {"version": "v1.75.2"},
}


def make_zip(version: str, triple: str, body: bytes) -> bytes:
    name = "rclone.exe" if triple.startswith("windows") else "rclone"
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w") as z:
        z.writestr(f"rclone-{version}-{triple}/{name}", body)
    return out.getvalue()


class Files(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.small = mock.patch.object(de, "SMALLEST", 10)
        self.small.start()
        self.addCleanup(self.small.stop)

    def tree(self, platform: str) -> Path:
        root = self.root / "root"
        root.mkdir(parents=True, exist_ok=True)
        engines = de.engines_dir(platform, root)
        engines.mkdir(parents=True, exist_ok=True)
        if platform == "macos":
            (root.parent / "Frameworks").mkdir(parents=True, exist_ok=True)
            (root.parent / "Frameworks" / "librclone.dylib").write_bytes(
                b"current-library")
            (root / "rclone").write_bytes(b"current-program")
        else:
            ext = ".exe" if platform == "windows" else ""
            (root / f"rclone{ext}").write_bytes(b"current-program")
            (root / ("librclone.dll" if platform == "windows" else "librclone.so")
             ).write_bytes(b"current-library")
        for version in ("v1.75.2",):
            if platform == "windows":
                (engines / f"rclone-{version}.exe").write_bytes(
                    b"program-" + version.encode())
                (engines / f"librclone-{version}.dll").write_bytes(
                    b"library-" + version.encode())
            elif platform == "linux":
                (engines / f"rclone-{version}").write_bytes(
                    b"program-" + version.encode())
                (engines / f"librclone-{version}.so").write_bytes(
                    b"library-" + version.encode())
            else:
                (engines / f"rclone-{version}").write_bytes(
                    b"program-" + version.encode())
                (engines / f"librclone-{version}.dylib").write_bytes(
                    b"library-" + version.encode())
        return root

    def test_names_match_the_format(self):
        self.assertEqual(de.program_name(None, True), "rclone.exe")
        self.assertEqual(de.program_name("v1.75.2", False), "rclone-v1.75.2")
        self.assertEqual(de.library_name("linux", "v1.75.2"),
                         "librclone-v1.75.2.so")
        self.assertEqual(de.library_name("macos", None), "librclone.dylib")

    def test_rclone_rpc_returns_the_c_struct_by_value(self):
        # On Windows x64 this 16-byte struct is returned through a hidden
        # pointer; declaring c_void_p shifted every argument and produced
        # `couldn't find method "{}"`.
        self.assertEqual([f[0] for f in de.RcloneRpcResult._fields_],
                         ["Output", "Status"])
        self.assertGreaterEqual(ctypes.sizeof(de.RcloneRpcResult),
                                ctypes.sizeof(ctypes.c_void_p) + 4)

    def test_library_version_checks_status_and_frees_the_string(self):
        import ctypes
        buf = ctypes.create_string_buffer(b'{"version":"v1.75.2"}')
        freed = []
        calls = []

        class Fn:
            argtypes = None
            restype = None

            def __init__(self, fn):
                self.fn = fn

            def __call__(self, *args):
                calls.append(args)
                return self.fn(*args)

        class Lib:
            def __init__(self, status):
                self.RcloneInitialize = Fn(lambda *_: None)
                self.RcloneRPC = Fn(lambda *_: de.RcloneRpcResult(
                    Output=ctypes.addressof(buf), Status=status))
                self.RcloneFreeString = Fn(lambda p: freed.append(p))
                self.RcloneFinalize = Fn(lambda *_: None)

        with mock.patch.object(de.ctypes, "CDLL", return_value=Lib(200)):
            self.assertEqual(de.library_version(Path("/fake.so")), "v1.75.2")
        self.assertEqual(len(freed), 1)
        with mock.patch.object(de.ctypes, "CDLL", return_value=Lib(404)):
            with self.assertRaises(RuntimeError):
                de.library_version(Path("/fake.so"))

    def test_write_list_and_verify_on_every_platform(self):
        for platform in de.PLATFORMS:
            with self.subTest(platform):
                self.root = Path(tempfile.mkdtemp(dir=self.root.parent))
                root = self.tree(platform)
                de.write_list(platform, root, PIN)
                problems = de.verify(root, platform, data=PIN)
                self.assertEqual(problems, [])
                engines = de.engines_dir(platform, root)
                self.assertEqual(engines, root.parent / "Resources" / "engines"
                                 if platform == "macos" else root / "engines")
                doc = json.loads((engines / "engines.json").read_text())
                self.assertEqual(len(doc["engines"]), 3)
                self.assertNotIn("file", doc["engines"][0])
                self.assertEqual(doc["engines"][0]["version"], "v1.76.1")
                for item in (PIN["current"], PIN["older"]):
                    lic = (engines / "licenses" /
                           f"rclone-{item['version']}.txt")
                    self.assertTrue(lic.is_file())
                if platform == "macos":
                    self.assertFalse((root / "engines").exists())

    def test_a_changed_missing_or_extra_file_is_refused(self):
        root = self.tree("linux")
        de.write_list("linux", root, PIN)
        (root / "engines" / "rclone-v1.75.2").write_bytes(b"changed!!!!")
        problems = de.verify(root, "linux", data=PIN)
        self.assertTrue(any("SHA-256" in p for p in problems), problems)
        # Missing engine file.
        root2 = self.root / "root2"
        root2.mkdir()
        for name in ("rclone", "librclone.so"):
            (root2 / name).write_bytes(b"current-file")
        (root2 / "engines").mkdir()
        for version in ("v1.75.2",):
            (root2 / "engines" / f"rclone-{version}").write_bytes(
                b"program-" + version.encode())
            (root2 / "engines" / f"librclone-{version}.so").write_bytes(
                b"library-" + version.encode())
        de.write_list("linux", root2, PIN)
        (root2 / "engines" / "rclone-v1.75.2").unlink()
        problems = de.verify(root2, "linux", data=PIN)
        self.assertTrue(any("missing" in p for p in problems), problems)
        # A different file with the same size is not the one listed.
        (root2 / "engines" / "rclone-v1.75.2").write_bytes(b"not-it-at-all")
        problems = de.verify(root2, "linux", data=PIN)
        self.assertTrue(any("SHA-256" in p for p in problems), problems)
        # A dropped engine left behind is an extra file, not part of this release.
        de.write_list("linux", root2, PIN)
        (root2 / "engines" / "rclone-v1.74.4").write_bytes(b"stale")
        problems = de.verify(root2, "linux", data=PIN)
        self.assertTrue(any("rclone-v1.74.4" in p and "not part of this release" in p
                            for p in problems), problems)

    def test_a_c_header_in_engines_is_refused(self):
        root = self.tree("linux")
        de.write_list("linux", root, PIN)
        (root / "engines" / "librclone-v1.75.2.h").write_text("// header")
        problems = de.verify(root, "linux", data=PIN)
        self.assertTrue(any("librclone-v1.75.2.h" in p for p in problems),
                        problems)
        self.assertTrue(any("not part of this release" in p for p in problems),
                        problems)

    def test_build_removes_generated_c_headers(self):
        with tempfile.TemporaryDirectory() as d:
            out = Path(d) / "out"
            (out / "engines").mkdir(parents=True)
            (out / "librclone.h").write_text("stale")
            (out / "engines" / "librclone-v1.75.2.h").write_text("stale")

            def fake_build_one(version, dest, os_name, goarch, cc,
                               work_root=builder.WORK_ROOT, reuse=False):
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(b"lib")
                dest.with_suffix(".h").write_text("generated")

            with mock.patch.object(builder, "build_one", side_effect=fake_build_one):
                builder.build_platform("linux", out, data=PIN, uname="x86_64")
            self.assertEqual(list(out.rglob("*.h")), [])

    def test_missing_license_and_beta_in_a_store(self):
        root = self.tree("windows")
        de.write_list("windows", root, PIN)
        (root / "engines" / "licenses" / "rclone-v1.75.2.txt").unlink()
        self.assertTrue(de.verify(root, "windows", data=PIN))
        de.write_list("windows", root, PIN)
        (root / de.NOTE).write_text("{}")
        self.assertTrue(de.verify(root, "windows", store=True, data=PIN))
        self.assertEqual(de.verify(root, "windows", data=PIN), [])

    def test_fetch_programs_checks_both_hashes_and_universal_lipo(self):
        programs = {"v1.76.1": b"prog-176", "v1.75.2": b"prog-175"}
        zips = {}
        for version, body in programs.items():
            zips[("linux-amd64", version)] = make_zip(version, "linux-amd64", body)
            zips[("osx-arm64", version)] = make_zip(version, "osx-arm64",
                                                    body + b"-arm")
            zips[("osx-amd64", version)] = make_zip(version, "osx-amd64",
                                                    body + b"-amd")
        data = {"current": {"version": "v1.76.1", "sha256": {},
                            "program_sha256": {}},
                "older": {"version": "v1.75.2", "sha256": {},
                          "program_sha256": {}}}
        for item in [data["current"], data["older"]]:
            v = item["version"]
            body = programs[v]
            z = zips[("linux-amd64", v)]
            item["sha256"]["linux-amd64"] = hashlib.sha256(z).hexdigest()
            item["program_sha256"]["linux-amd64"] = hashlib.sha256(body).hexdigest()
            for t, tail in (("osx-arm64", b"-arm"), ("osx-amd64", b"-amd")):
                zz = zips[(t, v)]
                item["sha256"][t] = hashlib.sha256(zz).hexdigest()
                item["program_sha256"][t] = hashlib.sha256(body + tail).hexdigest()

        def fetch_one(url: str) -> bytes:
            triple = url.split("-")[-1].join(("", ""))  # never used
            for (t, v), z in zips.items():
                if f"/{v}/rclone-{v}-{t}.zip" in url:
                    return z
            raise AssertionError(url)

        dest = self.root / "linux"
        de.fetch_programs("linux-amd64", dest, data=data, fetch_one=fetch_one)
        self.assertEqual((dest / "rclone").read_bytes(), b"prog-176")
        self.assertEqual((dest / "engines" / "rclone-v1.75.2").read_bytes(),
                         b"prog-175")

        # One wrong program hash fails.
        bad = json.loads(json.dumps(data))
        bad["older"]["program_sha256"]["linux-amd64"] = "0" * 64
        with self.assertRaises(ValueError):
            de.fetch_programs("linux-amd64", self.root / "bad", data=bad,
                              fetch_one=fetch_one)

        def fake_lipo(inputs, output):
            output.write_bytes(Path(inputs[0]).read_bytes() + b"|" +
                               Path(inputs[1]).read_bytes())

        mac = self.root / "mac"
        de.fetch_programs("osx-universal", mac, data=data, fetch_one=fetch_one,
                          lipo=fake_lipo)
        self.assertIn(b"|", (mac / "rclone").read_bytes())
        self.assertIn(b"|", (mac.parent / "Resources" / "engines" /
                             "rclone-v1.75.2").read_bytes())
        self.assertFalse((mac / "engines").exists())
        # The release job passes a folder relative to app/, not a full path.
        here = os.getcwd()
        with tempfile.TemporaryDirectory() as d:
            os.chdir(d)
            try:
                de.fetch_programs("osx-universal", Path("b/A.app/Contents/MacOS"),
                                  data=data, fetch_one=fetch_one, lipo=fake_lipo)
                found = sorted(p.as_posix() for p in Path(".").rglob("rclone*"))
            finally:
                os.chdir(here)
        self.assertEqual(found, [
            "b/A.app/Contents/MacOS/rclone",
            f"b/A.app/Contents/Resources/engines/rclone-{data['older']['version']}",
        ])

    def test_fetch_removes_only_the_two_dropped_engines(self):
        programs = {"v1.76.1": b"prog-176", "v1.75.2": b"prog-175"}
        zips = {}
        for version, body in programs.items():
            zips[("linux-amd64", version)] = make_zip(version, "linux-amd64", body)
        data = {"current": {"version": "v1.76.1", "sha256": {},
                            "program_sha256": {}},
                "older": {"version": "v1.75.2", "sha256": {},
                          "program_sha256": {}}}
        for item in [data["current"], data["older"]]:
            v = item["version"]
            body = programs[v]
            z = zips[("linux-amd64", v)]
            item["sha256"]["linux-amd64"] = hashlib.sha256(z).hexdigest()
            item["program_sha256"]["linux-amd64"] = hashlib.sha256(body).hexdigest()

        def fetch_one(url: str) -> bytes:
            for (t, v), z in zips.items():
                if f"/{v}/rclone-{v}-{t}.zip" in url:
                    return z
            raise AssertionError(url)

        dest = self.root / "clean"
        engines = dest / "engines"
        (engines / "licenses").mkdir(parents=True)
        for version in ("v1.74.4", "v1.73.5"):
            (engines / f"rclone-{version}").write_bytes(b"old")
            (engines / f"librclone-{version}.so").write_bytes(b"old")
            (engines / "licenses" / f"rclone-{version}.txt").write_bytes(b"old")
        (engines / "mine.txt").write_bytes(b"keep")
        de.fetch_programs("linux-amd64", dest, data=data, fetch_one=fetch_one)
        for version in ("v1.74.4", "v1.73.5"):
            self.assertFalse((engines / f"rclone-{version}").exists())
            self.assertFalse((engines / f"librclone-{version}.so").exists())
            self.assertFalse((engines / "licenses" / f"rclone-{version}.txt").exists())
        self.assertEqual((engines / "mine.txt").read_bytes(), b"keep")
        self.assertTrue((engines / "rclone-v1.75.2").is_file())


class OldPython(unittest.TestCase):
    def test_no_newline_argument(self):
        """The Mac runs these tools with Python 3.9: write_text(newline=) is 3.10."""
        for name in ("desktop_engines", "release_engine", "release_cli",
                     "engine_versions", "build_desktop_libraries"):
            tree = ast.parse((Path(HERE) / f"{name}.py").read_text(encoding="utf-8"),
                             feature_version=(3, 9))
            for node in ast.walk(tree):
                if isinstance(node, ast.Call) and \
                        getattr(node.func, "attr", "") == "write_text":
                    self.assertNotIn("newline", [k.arg for k in node.keywords],
                                     f"{name}.py line {node.lineno}")


class BuilderLayout(unittest.TestCase):
    def test_names_and_reuse(self):
        with tempfile.TemporaryDirectory() as d:
            out = Path(d) / "out"
            built = []

            def fake_build_one(version, dest, os_name, goarch, cc,
                               work_root=builder.WORK_ROOT, reuse=False):
                built.append((version, os_name, goarch, cc))
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(b"lib")

            with mock.patch.object(builder, "build_one", side_effect=fake_build_one):
                builder.build_platform("windows", out, data=PIN)
            self.assertTrue((out / "librclone.dll").is_file())
            self.assertTrue((out / "engines" / "librclone-v1.75.2.dll").is_file())
            self.assertEqual(len(built), 2)

            built.clear()
            with mock.patch.object(builder, "build_one", side_effect=fake_build_one):
                builder.build_platform("windows", out, data=PIN, reuse=True)
            self.assertEqual(built, [])

            with mock.patch.object(builder, "build_one", side_effect=fake_build_one):
                builder.build_platform("linux", Path(d) / "l",
                                       data=PIN, uname="x86_64")
            self.assertTrue((Path(d) / "l" / "librclone.so").is_file())
            self.assertTrue((Path(d) / "l" / "engines" /
                             "librclone-v1.75.2.so").is_file())

            calls = []

            def fake_lipo(inputs, output):
                calls.append(inputs)
                output.parent.mkdir(parents=True, exist_ok=True)
                output.write_bytes(b"universal")

            with mock.patch.object(builder, "build_one", side_effect=fake_build_one):
                builder.build_platform("macos", Path(d) / "m", data=PIN,
                                       lipo=fake_lipo)
            self.assertTrue((Path(d) / "m" / "librclone.dylib").is_file())
            self.assertTrue((Path(d) / "m" / "engines" /
                             "librclone-v1.75.2.dylib").is_file())
            self.assertEqual(len(calls), 2)


if __name__ == "__main__":
    unittest.main()
