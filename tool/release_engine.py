#!/usr/bin/env python3
"""Look into release files: is the rclone engine in them?

    python tool/release_engine.py airclone-windows-x64.zip airclone-macos.zip ...

The Android files carry the older engines too (dev/rclone-versions.json): the
APKs inside, the Play bundle each as a module of its own.

A build without its engine finishes, starts, and is as good as useless. It has
gone out more than once behind a green run (v0.5.0 to v0.5.2, AGENT.md rule 9),
and until 1.2.1 a release whose Mac library had not been built still made an
Airclone for macOS, with a warning in the log. So the finished files are asked,
by release.yml when it makes them and by promote-release.yml before a release
becomes Latest.

Only files that can be listed anywhere are here. The installer, the AppImage, the
Flatpak and the DMG are made in the same job, from the same folder as the file
that is. The iPhone app has its engine inside the program; release.yml asks that
with nm.

Exit code: 0 = every file has its engine, 1 = one has not, 2 = bad usage or a
file that is not known. ASCII output only (AGENT.md rule 12).
"""
from __future__ import annotations

import os
import sys
import tarfile
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_android_engines  # noqa: E402
import engine_versions  # noqa: E402

# Every engine is 70 MB or more. What is far smaller is not one.
SMALLEST = 20 * 1024 * 1024

WINDOWS = ("rclone.exe", "librclone.dll")
LINUX = ("rclone", "librclone.so")
ABIS = ("arm64-v8a", "armeabi-v7a", "x86_64")

OLDER = tuple(build_android_engines.series_digits(v["version"])
              for v in engine_versions.read()["older"])


def apk_engines(abi: str) -> tuple[str, ...]:
    return (f"lib/{abi}/librclone.so",
            *(f"lib/{abi}/librclone_{d}.so" for d in OLDER))


ENGINES: dict[str, tuple[str, ...]] = {
    "airclone-windows-x64.zip": WINDOWS,
    "airclone.msix": WINDOWS,
    "airclone-macos.zip": ("Airclone.app/Contents/MacOS/rclone",
                           "Airclone.app/Contents/Frameworks/librclone.dylib"),
    "airclone-linux-x64.tar.gz": LINUX,
    "airclone-linux-arm64.tar.gz": LINUX,
    "airclone-android-universal.apk": tuple(e for a in ABIS for e in apk_engines(a)),
    "airclone-playstore.aab": tuple(
        [f"base/lib/{a}/librclone.so" for a in ABIS]
        + [f"engine{d}/lib/{a}/librclone_{d}.so" for d in OLDER for a in ABIS]),
    **{f"airclone-android-{a}.apk": apk_engines(a) for a in ABIS},
}


def contents(path: str) -> dict[str, int]:
    """Every file in the archive at [path], and its size."""
    if path.endswith(".tar.gz"):
        with tarfile.open(path) as t:
            return {m.name.removeprefix("./"): m.size for m in t if m.isfile()}
    with zipfile.ZipFile(path) as z:
        return {i.filename: i.file_size for i in z.infolist()}


def not_allowed(name: str, inside: dict[str, int]) -> list[str]:
    """What must not be in the Android file called [name]."""
    found = []
    if name.endswith(".apk"):
        # Google Play's library is not free software; only the bundle has it.
        found += [f"{f} is Google Play's library, which only the Play bundle has"
                  for f in inside if f.endswith("feature-delivery.properties")]
    if name.endswith(".aab"):
        found += [f"{f} is in the base, not in a module of its own" for f in inside
                  if f.startswith("base/lib/") and "librclone_" in f]
    return found


def missing(path: str) -> list[str]:
    """What is wrong with the file at [path]."""
    inside = contents(path)
    return [f"{name} is " + ("not in it" if name not in inside
                             else f"only {inside[name]} bytes")
            for name in ENGINES[os.path.basename(path)]
            if inside.get(name, 0) < SMALLEST]


def main(paths: list[str]) -> int:
    unknown = [p for p in paths if os.path.basename(p) not in ENGINES]
    if not paths or unknown:
        print(f"::error::release_engine.py does not know {unknown or 'what to look at'}")
        return 2
    bad = 0
    for path in paths:
        name = os.path.basename(path)
        try:
            wrong = missing(path) + not_allowed(name, contents(path))
        except (OSError, EOFError, zipfile.BadZipFile, tarfile.TarError) as e:
            wrong = [f"cannot be read: {e}"]
        for w in wrong:
            print(f"::error::{name} is not as a release has to be: {w}")
        if not wrong:
            print(f"  engine   {name}")
        bad += bool(wrong)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
