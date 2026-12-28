#!/usr/bin/env python3
"""Tests for tool/fdroid_hooks.py: the patches stop loudly when an upstream line
changed, and the service logos are never left half removed.

Run from the repo root: python tool/test_fdroid_hooks.py
"""
from __future__ import annotations

import contextlib
import io
import os
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fdroid_hooks as fh  # noqa: E402

PUBSPEC = """flutter:
  assets:
    - assets/service_logos/png/
    - path: assets/service_logos/svg/
      transformers:
        - package: vector_graphics_compiler
    - assets/other/
"""

BUNDLE = """# ----

./download.sh
if [ ! -f "deps" ]; then
  sudo rm -r deps
fi
if [ ! -f "prefix" ]; then
  sudo rm -r prefix
fi
if [ ! -f "scripts/ffmpeg" ]; then
  rm scripts/ffmpeg.sh
fi
""" + "".join(
    f"./sdk/android-sdk-linux/ndk/1/llvm-strip --strip-all prefix/{a}/libmpv.so\n"
    for a in ("arm64-v8a", "armeabi-v7a", "x86", "x86_64")
) + """sudo chmod +x gradlew
./gradlew assembleRelease
""" + "".join(
    f"cp ../../prefix/{a}/usr/local/lib/libmpv.so lib/{a}\n"
    for a in ("arm64-v8a", "armeabi-v7a", "x86", "x86_64")
) + "".join(
    f"zip -r default-{a}.jar lib/{a}/*.so\n"
    for a in ("arm64-v8a", "armeabi-v7a", "x86", "x86_64")
)


class Base(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)

    def put(self, name: str, text: str) -> Path:
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        return path

    def quiet(self, call, *args):
        with contextlib.redirect_stdout(io.StringIO()):
            return call(*args)

    def files(self) -> dict:
        return {
            str(p.relative_to(self.root)): p.read_text(encoding="utf-8")
            for p in sorted(self.root.rglob("*"))
            if p.is_file()
        }


class Libmpv(Base):
    def tree(self, **changed):
        base = {
            "build.sh": "archs=(armv7l arm64 x86 x86_64)\n\tsudo chmod +x $BUILDSCRIPT\n",
            "bundle_default.sh": BUNDLE,
            "download.sh": "./include/download-sdk.sh\n./include/download-deps.sh\n",
            "include/download-deps.sh": "git clone something\n",
            "include/depinfo.sh": "".join(
                f"v_{n}\n"
                for n in (
                    "mbedtls=3.4.0", "dav1d=1.2.0", "libxml2=2.10.3", "ffmpeg=6.0",
                    "freetype=2-13-0", "fribidi=1.0.12", "harfbuzz=7.2.0",
                    "libass=0.17.1", f"mpv={fh.MPV_COMMIT}",
                )
            ),
            "scripts/mpv.sh": "meson setup -Dgpl=false\n",
        }
        base.update(changed)
        for name, text in base.items():
            self.put(f"buildscripts/{name}", text)

    def test_patches_and_runs_twice(self):
        self.tree()
        self.quiet(fh.patch_libmpv_scripts, self.root, "arm64")
        first = self.files()
        bundle = first["buildscripts/bundle_default.sh"]
        self.assertNotIn("armeabi-v7a", bundle)
        self.assertNotIn("sudo", bundle)
        self.assertNotIn("download-sdk", first["buildscripts/download.sh"])
        self.quiet(fh.patch_libmpv_scripts, self.root, "arm64")
        self.assertEqual(first, self.files())

    def test_a_changed_upstream_line_stops_and_writes_nothing(self):
        for name, text in (
            ("download.sh", "  ./include/download-sdk.sh --all\n"),
            ("build.sh", "archs=(arm64)\n\tsudo chmod 755 $BUILDSCRIPT\n"),
            ("bundle_default.sh", BUNDLE.replace("./gradlew ", "bash gradlew ")),
        ):
            with self.subTest(name):
                self.tree(**{name: text})
                before = self.files()
                with self.assertRaises(SystemExit):
                    self.quiet(fh.patch_libmpv_scripts, self.root, "arm64")
                self.assertEqual(before, self.files())


class ServiceLogos(Base):
    def tree(self, pubspec=PUBSPEC, folders=("png", "svg")):
        self.put("pubspec.yaml", pubspec)
        for sub in folders:
            self.put(f"assets/service_logos/{sub}/a", "x")

    def test_removes_both_and_runs_twice(self):
        self.tree()
        self.quiet(fh.strip_service_logos, self.root)
        self.assertNotIn("service_logos", (self.root / "pubspec.yaml").read_text())
        self.assertIn("assets/other/", (self.root / "pubspec.yaml").read_text())
        self.assertFalse((self.root / "assets/service_logos/png").exists())
        self.quiet(fh.strip_service_logos, self.root)

    def test_half_done_or_changed_stops_and_deletes_nothing(self):
        cases = {
            "changed svg entry": {"pubspec": PUBSPEC.replace("vector_graphics_compiler", "other")},
            "png entry gone": {"pubspec": PUBSPEC.replace("    - assets/service_logos/png/\n", "")},
            "folder gone": {"folders": ("png",)},
        }
        for name, change in cases.items():
            with self.subTest(name):
                self.tree(**change)
                before = self.files()
                with self.assertRaises(SystemExit):
                    self.quiet(fh.strip_service_logos, self.root)
                self.assertEqual(before, self.files())
                for path in self.root.rglob("a"):
                    path.unlink()
                    path.parent.rmdir()


if __name__ == "__main__":
    unittest.main()
