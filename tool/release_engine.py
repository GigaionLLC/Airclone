#!/usr/bin/env python3
"""Look into release files: is the rclone engine in them?

    python tool/release_engine.py airclone-windows-x64.zip airclone-macos.zip ...

Every desktop file must carry the current program beside the app, both pinned
libraries (current and older, the older in engines/ or
Contents/Resources/engines inside a Mac app), both licences and engines.json
listing the SHA-256 of the bytes as shipped. Direct downloads (the Windows zip,
macOS zip and Linux tarballs) carry no older program: Airclone downloads it when
the person chooses 1.75.2 in program mode. The Microsoft Store MSIX is the one
desktop file that also carries the older program, because a Store copy may not
download it. The hashes in engines.json are checked against the files inside
the archive; a missing, extra or changed engine is a failure. A store file may
not carry a beta of rclone.

The Android files also carry the older engine (dev/rclone-versions.json): the
APKs inside, the Play bundle each as a module of its own.

A build without its engine finishes, starts, and is as good as useless. It has
gone out more than once behind a green run (v0.5.0 to v0.5.2, AGENT.md rule 9),
and until 1.2.1 a release whose Mac library had not been built still made an
Airclone for macOS, with a warning in the log. So the finished files are asked,
by release.yml when it makes them and by promote-release.yml before a release
becomes Latest.

Only files that can be listed anywhere are here. The installer, the AppImage, the
Flatpak and the DMG are made in the same job, from the same folder as the file
that is; release.yml asks those with tool/desktop_engines.py after extracting
or mounting them. The iPhone app has its engine inside the program; release.yml
asks that with nm.

Exit code: 0 = every file is as it should be, 1 = one is not, 2 = bad usage or a
file that is not known. ASCII output only (AGENT.md rule 12).
"""
from __future__ import annotations

import hashlib
import json
import os
import sys
import tarfile
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_android_engines  # noqa: E402
import desktop_engines  # noqa: E402
import engine_versions  # noqa: E402

# Every engine is 70 MB or more. What is far smaller is not one.
SMALLEST = 20 * 1024 * 1024
MIN_LICENSE = 200
BETA_NOTE = "rclone-beta.json"

WINDOWS = ("rclone.exe", "librclone.dll")
LINUX = ("rclone", "librclone.so")
MAC_CURRENT = ("Airclone.app/Contents/MacOS/rclone",
               "Airclone.app/Contents/Frameworks/librclone.dylib")
ABIS = ("arm64-v8a", "armeabi-v7a", "x86_64")


def pin_versions() -> tuple[str, list[str]]:
    data = engine_versions.read()
    return data["current"]["version"], [data["older"]["version"]]


CURRENT, OLDER = pin_versions()

ANDROID_OLDER = (build_android_engines.series_digits(
    engine_versions.read()["older"]["version"]),)


def apk_engines(abi: str) -> tuple[str, ...]:
    return (f"lib/{abi}/librclone.so",
            *(f"lib/{abi}/librclone_{d}.so" for d in ANDROID_OLDER))


def desktop_files(platform: str, older_program: bool = False
                  ) -> tuple[tuple[str, ...], dict[str, str], str]:
    """(engine binary paths, engine key->path, engines/ prefix) per platform.

    [older_program] is true only for a copy that carries the older program too
    (the Microsoft Store MSIX). A direct download keeps only its library.
    """
    if platform == "windows":
        files = list(WINDOWS)
        for v in OLDER:
            if older_program:
                files.append(f"engines/rclone-{v}.exe")
            files.append(f"engines/librclone-{v}.dll")
        return tuple(files), {"current_library": "librclone.dll"}, "engines"
    if platform == "linux":
        files = list(LINUX)
        for v in OLDER:
            if older_program:
                files.append(f"engines/rclone-{v}")
            files.append(f"engines/librclone-{v}.so")
        return tuple(files), {"current_library": "librclone.so"}, "engines"
    if platform == "macos":
        files = list(MAC_CURRENT)
        for v in OLDER:
            if older_program:
                files.append(f"Airclone.app/Contents/Resources/engines/rclone-{v}")
            files.append(f"Airclone.app/Contents/Resources/engines/librclone-{v}.dylib")
        return (tuple(files),
                {"current_library": "Airclone.app/Contents/Frameworks/librclone.dylib"},
                "Airclone.app/Contents/Resources/engines")
    raise ValueError(platform)


WINDOWS_FILES, WINDOWS_CURRENT, _ = desktop_files("windows", older_program=False)
WINDOWS_STORE_FILES, _, _ = desktop_files("windows", older_program=True)
LINUX_FILES, LINUX_CURRENT, _ = desktop_files("linux", older_program=False)
MAC_FILES, MAC_CURRENT_MAP, _ = desktop_files("macos", older_program=False)

ENGINES: dict[str, tuple[str, ...]] = {
    "airclone-windows-x64.zip": WINDOWS_FILES,
    "airclone.msix": WINDOWS_STORE_FILES,
    "airclone-macos.zip": MAC_FILES,
    "airclone-linux-x64.tar.gz": LINUX_FILES,
    "airclone-linux-arm64.tar.gz": LINUX_FILES,
    "airclone-android-universal.apk": tuple(e for a in ABIS for e in apk_engines(a)),
    "airclone-playstore.aab": tuple(
        [f"base/lib/{a}/librclone.so" for a in ABIS]
        + [f"engine{d}/lib/{a}/librclone_{d}.so" for d in ANDROID_OLDER for a in ABIS]),
    **{f"airclone-android-{a}.apk": apk_engines(a) for a in ABIS},
}

# Which layout (and so which engines.json) each desktop archive has.
DESKTOP = {
    "airclone-windows-x64.zip": "windows",
    "airclone.msix": "windows",
    "airclone-macos.zip": "macos",
    "airclone-linux-x64.tar.gz": "linux",
    "airclone-linux-arm64.tar.gz": "linux",
}
STORE = {"airclone.msix"}
# The one desktop release file that also carries the older program.
OLDER_PROGRAM = {"airclone.msix"}


def contents(path: str) -> dict[str, tuple[int, str]]:
    """Every file in the archive at [path]: size and SHA-256 of its bytes."""
    found: dict[str, tuple[int, str]] = {}
    if path.endswith(".tar.gz"):
        with tarfile.open(path) as t:
            for member in t:
                if not member.isfile():
                    continue
                stream = t.extractfile(member)
                digest = hashlib.sha256()
                size = 0
                while True:
                    chunk = stream.read(1024 * 1024)
                    if not chunk:
                        break
                    size += len(chunk)
                    digest.update(chunk)
                found[member.name.removeprefix("./")] = (size, digest.hexdigest())
        return found
    with zipfile.ZipFile(path) as z:
        for info in z.infolist():
            if info.is_dir():
                continue
            digest = hashlib.sha256()
            size = 0
            with z.open(info) as stream:
                while True:
                    chunk = stream.read(1024 * 1024)
                    if not chunk:
                        break
                    size += len(chunk)
                    digest.update(chunk)
            found[info.filename] = (size, digest.hexdigest())
    return found


def not_allowed(name: str, inside: dict[str, tuple[int, str]]) -> list[str]:
    """What must not be in the file called [name]."""
    found = []
    if name.endswith(".apk"):
        # Google Play's library is not free software; only the bundle has it.
        found += [f"{f} is Google Play's library, which only the Play bundle has"
                  for f in inside if f.endswith("feature-delivery.properties")]
    if name.endswith(".aab"):
        found += [f"{f} is in the base, not in a module of its own" for f in inside
                  if f.startswith("base/lib/") and "librclone_" in f]
    if name in STORE:
        found += [f"{f} is a beta of rclone, which never goes to a store"
                  for f in inside if f.split("/")[-1] == BETA_NOTE]
    return found


def read_small(path: str, member: str) -> bytes:
    if path.endswith(".tar.gz"):
        with tarfile.open(path) as t:
            for m in t.getmembers():
                if m.isfile() and m.name.removeprefix("./") == member:
                    return t.extractfile(m).read()
        raise KeyError(member)
    with zipfile.ZipFile(path) as z:
        for name in z.namelist():
            if name == member:
                return z.read(name)
    raise KeyError(member)


def desktop_problems(path: str, name: str,
                     inside: dict[str, tuple[int, str]]) -> list[str]:
    """The engines.json, hashes, licences and exact file set of a desktop file."""
    platform = DESKTOP[name]
    older_program = name in OLDER_PROGRAM
    wrong: list[str] = []
    files, current, prefix = desktop_files(platform, older_program=older_program)
    list_name = f"{prefix}/engines.json"
    data = engine_versions.read()
    versions = [data["current"]["version"], data["older"]["version"]]
    licenses = [f"{prefix}/licenses/rclone-{v}.txt" for v in versions]
    expected_small = [list_name, *licenses]
    # Exact contents of engines/: no stale file of an earlier pin may remain.
    expected_engine_set = {
        f[len(prefix) + 1:] for f in files if f.startswith(prefix + "/")
    }
    expected_engine_set.add("engines.json")
    expected_engine_set.update(f"licenses/rclone-{v}.txt" for v in versions)
    actual_engine_set = {f[len(prefix) + 1:] for f in inside
                         if f.startswith(prefix + "/")}
    for extra in sorted(actual_engine_set - expected_engine_set):
        wrong.append(f"{prefix}/{extra} is not part of this release")
    for miss in sorted(expected_engine_set - actual_engine_set):
        wrong.append(f"{prefix}/{miss} is not in it")

    if list_name not in inside:
        return wrong + [f"{list_name} is not in it"]
    try:
        doc = json.loads(read_small(path, list_name).decode("utf-8"))
        entries = doc["engines"]
        if not isinstance(entries, list):
            raise ValueError("engines is not a list")
    except (OSError, KeyError, ValueError, TypeError) as e:
        return wrong + [f"{list_name} cannot be read: {e}"]

    expected_keys = {(versions[0], "library")}
    expected_keys.update((v, "library") for v in versions[1:])
    if older_program:
        expected_keys.update((v, "program") for v in versions[1:])
    seen = {}
    for entry in entries:
        if not isinstance(entry, dict):
            wrong.append(f"{list_name}: an entry is not an object")
            continue
        key = (entry.get("version"), entry.get("kind"))
        if key in seen:
            wrong.append(f"{list_name}: {key} is listed twice")
        seen[key] = entry
        if key not in expected_keys:
            wrong.append(f"{list_name}: unexpected entry {key}")
            continue
        digest = entry.get("sha256")
        if not (isinstance(digest, str) and len(digest) == 64):
            wrong.append(f"{list_name}: bad sha256 for {key}")
            continue
        if key[1] == "library" and key[0] == versions[0]:
            if "file" in entry:
                wrong.append(f"{list_name}: the current library must have no file")
            target = current["current_library"]
        else:
            file_name = entry.get("file")
            if not isinstance(file_name, str):
                wrong.append(f"{list_name}: {key} has no file")
                continue
            if key[1] == "program":
                target = (f"{prefix}/rclone-{key[0]}.exe"
                          if platform == "windows"
                          else f"{prefix}/rclone-{key[0]}")
            elif platform == "windows":
                target = f"{prefix}/librclone-{key[0]}.dll"
            elif platform == "linux":
                target = f"{prefix}/librclone-{key[0]}.so"
            else:
                target = f"{prefix}/librclone-{key[0]}.dylib"
            expected_file = os.path.basename(target)
            if file_name != expected_file:
                wrong.append(f"{list_name}: {key} names {file_name!r}, "
                             f"expected {expected_file!r}")
                continue
        found = inside.get(target)
        if found is None:
            wrong.append(f"{target} named by {list_name} is not in it")
        elif found[1] != digest:
            wrong.append(f"{target}: SHA-256 is {found[1]}, "
                         f"{list_name} says {digest}")
    for key in sorted(expected_keys - set(seen)):
        wrong.append(f"{list_name}: no entry for {key[0]} {key[1]}")

    for lic in licenses:
        if inside.get(lic, (0, ""))[0] < MIN_LICENSE:
            wrong.append(f"{lic} is missing or empty")
    return wrong


def missing(path: str) -> list[str]:
    """What is wrong with the file at [path]."""
    inside = contents(path)
    name = os.path.basename(path)
    small = set()
    if name in DESKTOP:
        _, _, prefix = desktop_files(DESKTOP[name], older_program=name in OLDER_PROGRAM)
        small = {f"{prefix}/engines.json",
                 *(f"{prefix}/licenses/rclone-{v}.txt" for v in [CURRENT, *OLDER])}
    wrong = []
    for required in ENGINES[name]:
        if required in small:
            continue
        size = inside.get(required, (0, ""))[0]
        if size < SMALLEST:
            wrong.append(f"{required} is " + ("not in it" if required not in inside
                                               else f"only {size} bytes"))
    for required in small:
        if inside.get(required, (0, ""))[0] == 0:
            wrong.append(f"{required} is not in it")
    if name in DESKTOP:
        wrong += desktop_problems(path, name, inside)
    wrong += not_allowed(name, inside)
    return wrong


def main(paths: list[str]) -> int:
    unknown = [p for p in paths if os.path.basename(p) not in ENGINES]
    if not paths or unknown:
        print(f"::error::release_engine.py does not know {unknown or 'what to look at'}")
        return 2
    bad = 0
    for path in paths:
        name = os.path.basename(path)
        try:
            wrong = missing(path)
        except (OSError, EOFError, zipfile.BadZipFile, tarfile.TarError,
                KeyError, ValueError) as e:
            wrong = [f"cannot be read: {e}"]
        for w in wrong:
            print(f"::error::{name} is not as a release has to be: {w}")
        if not wrong:
            print(f"  engine   {name}")
        bad += bool(wrong)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
