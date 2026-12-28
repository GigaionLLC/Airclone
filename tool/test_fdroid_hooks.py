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

    def patched_then(self, name: str, change) -> None:
        """Patches a clean tree, changes one file, and runs again: must stop."""
        self.tree()
        self.quiet(fh.patch_libmpv_scripts, self.root, "arm64")
        path = self.root / "buildscripts" / name
        path.write_text(change(path.read_text(encoding="utf-8")), encoding="utf-8")
        before = self.files()
        with self.assertRaises(SystemExit):
            self.quiet(fh.patch_libmpv_scripts, self.root, "arm64")
        self.assertEqual(before, self.files())

    def test_a_download_restored_after_patching_stops_the_next_run(self):
        for name, change in (
            ("download.sh", lambda t: "./include/download-sdk.sh\n" + t),
            ("include/download-deps.sh", lambda t: t + "git clone other\n"),
            ("build.sh", lambda t: t + "sudo true\n"),
            ("scripts/mpv.sh", lambda t: t.replace("-Dbuild-date=false ", "")),
            ("bundle_default.sh", lambda t: t + "./include/download-sdk.sh\n"),
        ):
            with self.subTest(name):
                self.patched_then(name, change)

    def test_a_line_the_patch_does_not_touch_still_stops_it(self):
        # every replacement matches; only the result check sees the second sudo
        self.tree(
            **{
                "build.sh": "archs=(armv7l)\n\tsudo chmod +x $BUILDSCRIPT\nsudo apt-get x\n"
            }
        )
        before = self.files()
        with self.assertRaises(SystemExit):
            self.quiet(fh.patch_libmpv_scripts, self.root, "arm64")
        self.assertEqual(before, self.files())


class OtherHooks(Base):
    """A file patched earlier and changed since stops the next run."""

    def rerun_fails(self, path: Path, change, call, *args):
        self.quiet(call, *args)
        self.quiet(call, *args)
        path.write_text(change(path.read_text(encoding="utf-8")), encoding="utf-8")
        with self.assertRaises(SystemExit):
            self.quiet(call, *args)

    def test_pdfium_hook(self):
        path = self.put(
            f"hosted/pub.dev/{fh.PDFIUM_DART}/hook/build.dart",
            f"{fh.PDFIUM_MARK}\n  old();\n}}\n\n{fh.PDFIUM_NEXT}\n}}\n",
        )
        self.rerun_fails(
            path,
            lambda t: t.replace("if (await output.exists()) return;", "await fetch();"),
            fh.patch_pdfium_hook, self.root, "/tmp/libpdfium.so",
        )

    def test_media_kit_gradle(self):
        path = self.put(
            f"hosted/pub.dev/{fh.MEDIA_KIT_LIBS}/android/build.gradle",
            f"{fh.GRADLE_START}\n  fetch\n}}\n{fh.GRADLE_END}\n",
        )
        self.rerun_fails(
            path,
            lambda t: t + "new URL(u).openStream()\n",
            fh.patch_media_kit_gradle, self.root,
        )

    def test_pdfium_steps(self):
        self.put(
            "steps/01-install.sh",
            '  git clone "$DepotTools_URL" "$DepotTools_DIR"\n'
            '    ANDROID_NDK_VERSION="r25c"\n'
            '    echo "$PWD/x/prebuilt/linux-x86_64/bin" >> "$PATH_FILE"\n',
        )
        checkout = self.put(
            "steps/02-checkout.sh",
            '#!/bin/bash -eux\ngclient sync -r "origin/${PDFium_BRANCH:-main}" --no-history --shallow\n',
        )
        self.put("steps/04-install-extras.sh", "#!/bin/bash -eux\n")
        self.put("steps/09-test.sh", "test\n")
        self.rerun_fails(
            checkout,
            lambda t: t + "gclient sync -r origin/main\n",
            fh.patch_pdfium_steps, self.root,
        )

    def test_dependency_metadata(self):
        path = self.put("android/app/build.gradle.kts", "android {}\n")
        self.rerun_fails(
            path,
            lambda t: t + "android { dependenciesInfo { includeInApk = true } }\n",
            fh.disable_dependency_metadata, self.root,
        )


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
