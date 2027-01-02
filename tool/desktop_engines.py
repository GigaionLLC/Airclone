#!/usr/bin/env python3
"""The rclone engines that come with a computer build, per release channel.

Every computer build carries the current engine beside the app (the program
rclone[.exe] and the library librclone) and, in `engines/`, the older pinned
version's in-process library, both licences and `engines.json`:

    engines/
      librclone-v1.75.2(.dll|.so|.dylib)
      licenses/rclone-v1.76.1.txt  licenses/rclone-v1.75.2.txt
      engines.json

Direct downloads (Windows installer/zip, macOS dmg/zip, Linux tar/AppImage and
the GitHub-release Flatpak) leave the older PROGRAM out: Airclone downloads
that program from rclone when it is chosen in program mode. Packages and copies
that may not download programs (Microsoft Store MSIX, the marked Flathub build)
and the no-download Docker/Web UI image also carry
`engines/rclone-v1.75.2[.exe]` and list it in `engines.json`.

The current program stays beside the app (rclone / rclone.exe), the current
library where it always was (beside the app; Contents/Frameworks on a Mac) and
is listed in engines.json without a `file` so that it is hash-checked too.
On a Mac the engines folder is Airclone.app/Contents/Resources/engines (code
belongs in MacOS/Frameworks; Resources is sealed by hash, and the Mach-O files
there are signed first). Formats in app/lib/src/rclone/bundled_engine_source.dart.

    desktop_engines.py programs --triple linux-amd64 --dest DIR [--part current|older|both]
        Download the official archive(s) from downloads.rclone.org, check the
        archive SHA-256 AND the program SHA-256 against dev/rclone-versions.json,
        and put the current program at DIR/rclone[.exe] and/or the older one in
        DIR/engines/. Default: current only (the direct downloads). For a Mac
        pass `--triple osx-universal`: both osx builds are joined with lipo.
    desktop_engines.py write-list --platform windows|linux|macos --root DIR [--older-program]
        Check every expected engine file is there, write licenses and
        engines.json with the SHA-256 of the files as they are now. Without
        --older-program the manifest lists only the two libraries; with it the
        older program too.
    desktop_engines.py verify --platform ... --root DIR [--older-program] [--store] [--run]
        Check a built tree (release folder, extracted zip/tar or app) against
        the exact channel: every expected file and no other file in engines/,
        every hash in engines.json matches the file, licenses are there.
        --older-program expects the older program in the package; --store
        implies it and refuses a beta note. --run also starts every expected
        program and library and asks its version.
    desktop_engines.py licenses --dest DIR

For a Mac `--root` is Airclone.app/Contents/MacOS; the current library is
../Frameworks/librclone.dylib and the engines folder is
../Resources/engines. Standard library only, ASCII output only.
"""
from __future__ import annotations

import argparse
import ctypes
import hashlib
import io
import json
import os
import subprocess
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import engine_versions  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
PIN = ROOT / "dev/rclone-versions.json"
BASE = "https://downloads.rclone.org"
LIST = "engines.json"
LICENSE_DIR = "licenses"
# The libraries are 80 MB or more and the programs about the same. Anything
# far smaller is not one (tests patch this).
SMALLEST = 20 * 1024 * 1024
MAX_ZIP = 200 * 1024 * 1024
MIN_LICENSE = 200
NOTE = "rclone-beta.json"

MIT = """\
The MIT License (MIT)

Copyright (C) 2012 by Nick Craig-Wood http://www.craig-wood.com/nick/

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
"""

PLATFORMS = ("windows", "linux", "macos")
TRIPLES = ("windows-amd64", "windows-arm64", "linux-amd64", "linux-arm64",
           "osx-amd64", "osx-arm64")
EXTENSIONS = {"windows": ".dll", "linux": ".so", "macos": ".dylib"}


def sha256_of(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def program_name(version: str | None, windows: bool) -> str:
    """`rclone.exe` for the current one (version None), else rclone-vX.EXE."""
    ext = ".exe" if windows else ""
    return "rclone" + ext if version is None else f"rclone-{version}{ext}"


def library_name(platform: str, version: str | None) -> str:
    ext = EXTENSIONS[platform]
    return "librclone" + ext if version is None else f"librclone-{version}{ext}"


def current_paths(platform: str, root: Path) -> tuple[Path, Path]:
    """(current program, current library) for a build root."""
    if platform == "macos":
        return root / "rclone", root.parent / "Frameworks" / "librclone.dylib"
    ext = ".exe" if platform == "windows" else ""
    lib = EXTENSIONS[platform]
    return root / f"rclone{ext}", root / f"librclone{lib}"


def engines_dir(platform: str, root: Path) -> Path:
    """The engines folder for a build root (root is Contents/MacOS on a Mac)."""
    if platform == "macos":
        return root.parent / "Resources" / "engines"
    return root / "engines"


def mac_engines_for_program_dir(program_dir: Path) -> Path:
    """../Resources/engines from Contents/MacOS, where scripts put the program."""
    return program_dir.parent / "Resources" / "engines"


def fetch(url: str, limit: int = MAX_ZIP) -> bytes:
    last: Exception | None = None
    for _ in range(3):
        try:
            request = urllib.request.Request(url, headers={"User-Agent": "airclone-build"})
            with urllib.request.urlopen(request, timeout=600) as r:
                data = r.read(limit + 1)
            if len(data) > limit:
                raise ValueError(f"{url} is far bigger than rclone is")
            return data
        except Exception as e:  # noqa: BLE001 - retries on any fetch error
            last = e
    raise ValueError(f"{url}: {last}")


def program_from_zip(version: str, triple: str, data: bytes) -> bytes:
    name = "rclone.exe" if triple.startswith("windows") else "rclone"
    member = f"rclone-{version}-{triple}/{name}"
    try:
        with zipfile.ZipFile(io.BytesIO(data)) as z:
            return z.read(member)
    except (KeyError, zipfile.BadZipFile) as e:
        raise ValueError(f"{member} is not in the download: {e}") from None


def checked_program(version: str, triple: str, item: dict,
                    fetch_one=fetch) -> bytes:
    """The program bytes of [version] for [triple], checked against the pin."""
    if triple not in item["sha256"]:
        raise ValueError(f"{triple} is not a pinned platform")
    url = f"{BASE}/{version}/rclone-{version}-{triple}.zip"
    data = fetch_one(url)
    actual = sha256_of(data)
    if actual != item["sha256"][triple]:
        raise ValueError(f"rclone-{version}-{triple}.zip: SHA-256 {actual}, "
                         f"the pin says {item['sha256'][triple]}")
    program = program_from_zip(version, triple, data)
    actual = sha256_of(program)
    if actual != item["program_sha256"][triple]:
        raise ValueError(f"rclone {version} {triple} program: SHA-256 {actual}, "
                         f"the pin says {item['program_sha256'][triple]}")
    return program


def versions(data: dict) -> list[dict]:
    return [data["current"], data["older"]]


def write_executable(path: Path, data: bytes, mode: int = 0o755) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    os.chmod(path, mode)


def lipo_create(inputs: list[str], output: Path) -> None:
    subprocess.run(["lipo", "-create", *inputs, "-output", str(output)], check=True)


def fetch_programs(triple: str, dest: Path, data: dict | None = None,
                   fetch_one=fetch, lipo=lipo_create,
                   part: str = "current") -> None:
    if part not in ("current", "older", "both"):
        raise ValueError(f"unknown program part {part!r}")
    data = data or engine_versions.read()
    # CI passes a relative folder; joining a path made from it would repeat it.
    dest = dest.resolve()
    windows = triple.startswith("windows")
    current_version = data["current"]["version"]
    selected = [item for item in versions(data)
                if part == "both"
                or (part == "current" and item["version"] == current_version)
                or (part == "older" and item["version"] != current_version)]
    if triple == "osx-universal":
        for item in selected:
            version = item["version"]
            arm = checked_program(version, "osx-arm64", item, fetch_one)
            amd = checked_program(version, "osx-amd64", item, fetch_one)
            with tempfile.TemporaryDirectory() as temp:
                a, b = Path(temp) / "arm64", Path(temp) / "amd64"
                a.write_bytes(arm)
                b.write_bytes(amd)
                out = Path(temp) / "universal"
                lipo([str(a), str(b)], out)
                program = out.read_bytes()
            path = dest / ("rclone" if version == current_version
                           else mac_engines_for_program_dir(dest) /
                           program_name(version, False))
            write_executable(path, program)
            print(f"  program {version} (universal) -> {path}")
        return
    if triple not in TRIPLES:
        raise ValueError(f"unknown triple {triple}")
    for item in selected:
        version = item["version"]
        program = checked_program(version, triple, item, fetch_one)
        path = dest / ("rclone.exe" if windows and version == current_version
                       else "rclone" if version == current_version
                       else f"engines/{program_name(version, windows)}")
        write_executable(path, program)
        print(f"  program {version} ({triple}) -> {path}")


def license_text(version: str) -> str:
    return f"rclone {version} - The MIT License (MIT)\n\n{MIT}"


def write_licenses(engines: Path, data: dict) -> None:
    folder = engines / LICENSE_DIR
    folder.mkdir(parents=True, exist_ok=True)
    for item in versions(data):
        path = folder / f"rclone-{item['version']}.txt"
        text = license_text(item["version"])
        path.write_bytes(text.encode("ascii"))
        print(f"  license {item['version']} -> {path}")


def expected_files(platform: str, root: Path, data: dict,
                   older_program: bool = False) -> list[tuple[str, str, str, Path]]:
    """(version, kind, file name in engines.json, path) for every entry."""
    engines = engines_dir(platform, root)
    _, current_library = current_paths(platform, root)
    found = [(data["current"]["version"], "library", "", current_library)]
    for item in [data["older"]]:
        version = item["version"]
        if older_program:
            found.append((version, "program",
                          program_name(version, platform == "windows"),
                          engines / program_name(version, platform == "windows")))
        found.append((version, "library", library_name(platform, version),
                      engines / library_name(platform, version)))
    return found


def write_list(platform: str, root: Path, data: dict | None = None,
               older_program: bool = False) -> None:
    if platform not in PLATFORMS:
        raise ValueError(f"unknown platform {platform}")
    data = data or engine_versions.read()
    engines = engines_dir(platform, root)
    engines.mkdir(parents=True, exist_ok=True)
    write_licenses(engines, data)
    entries = []
    for version, kind, name, path in expected_files(platform, root, data,
                                                    older_program=older_program):
        if not path.is_file():
            raise ValueError(f"{path} is missing")
        size = path.stat().st_size
        if size < SMALLEST:
            raise ValueError(f"{path} is only {size} bytes")
        entry = {"version": version, "kind": kind}
        if name:
            entry["file"] = name
        entry["sha256"] = sha256_file(path)
        entries.append(entry)
    target = engines / LIST
    target.write_bytes((json.dumps({"engines": entries}, indent=2) + "\n").encode("utf-8"))
    print(f"wrote {target} ({len(entries)} entries)")


def read_list(path: Path) -> list[dict]:
    try:
        doc = json.loads(path.read_text(encoding="utf-8"))
        entries = doc["engines"]
        if not isinstance(entries, list):
            raise ValueError("engines is not a list")
    except (OSError, ValueError, KeyError, TypeError) as e:
        raise ValueError(f"{path} cannot be read: {e}") from None
    for entry in entries:
        if not isinstance(entry, dict):
            raise ValueError(f"{path}: an entry is not an object")
        if not {"version", "kind", "sha256"} <= set(entry):
            raise ValueError(f"{path}: an entry misses version, kind or sha256")
        if entry["kind"] not in ("program", "library"):
            raise ValueError(f"{path}: kind {entry['kind']!r}")
        if not (isinstance(entry["sha256"], str) and len(entry["sha256"]) == 64):
            raise ValueError(f"{path}: bad sha256 for {entry['version']}")
        name = entry.get("file")
        if name is not None:
            if (not isinstance(name, str) or not name or name in (".", "..")
                    or any(c in name for c in "/\\:")):
                raise ValueError(f"{path}: file {name!r} is not a plain name")
        elif entry["kind"] != "library":
            raise ValueError(f"{path}: only a library may omit file")
    return entries


class RcloneRpcResult(ctypes.Structure):
    """The C `struct RcloneRPCResult { char* Output; int Status; }` by value.

    RcloneRPC returns the struct by value, not a pointer. On Windows x64 a
    16-byte struct is returned through a hidden first argument, so declaring
    `restype = c_void_p` shifted every argument by one and produced
    `couldn't find method "{}"`. Field names mirror librclone.h.
    """
    _fields_ = [("Output", ctypes.c_void_p), ("Status", ctypes.c_int)]


def library_version(path: Path) -> str:
    """Start a librclone in this process, ask core/version, stop it.

    Called only in a short-lived child process (one Go runtime per process).
    """
    lib = ctypes.CDLL(str(path))
    lib.RcloneInitialize.argtypes = [ctypes.c_char_p]
    lib.RcloneInitialize.restype = None
    lib.RcloneRPC.argtypes = [ctypes.c_char_p, ctypes.c_char_p]
    lib.RcloneRPC.restype = RcloneRpcResult
    lib.RcloneFreeString.argtypes = [ctypes.c_void_p]
    lib.RcloneFinalize.argtypes = []
    lib.RcloneInitialize(b"{}")
    try:
        result = lib.RcloneRPC(b"core/version", b"{}")
        raw = result.Output
        try:
            text = ctypes.string_at(raw).decode("utf-8") if raw else ""
        finally:
            if raw:
                lib.RcloneFreeString(raw)
        if result.Status != 200:
            raise RuntimeError(
                f"core/version returned status {result.Status}: {text}")
        return str(json.loads(text).get("version", ""))
    finally:
        lib.RcloneFinalize()


def check_library(path: Path, expected: str) -> int:
    try:
        said = library_version(path)
    except Exception as e:  # noqa: BLE001 - report any load failure cleanly
        print(f"::error::{path}: did not start: {e}")
        return 1
    if said.lstrip("v") != expected.lstrip("v"):
        print(f"::error::{path}: core/version says {said!r}, expected {expected}")
        return 1
    print(f"  library says {said}   {path}")
    return 0


def check_libraries(platform: str, out: Path, data: dict | None = None) -> int:
    """Check every built library under [out] says its pinned version."""
    if platform not in PLATFORMS:
        print(f"::error::unknown platform {platform}")
        return 1
    data = data or engine_versions.read()
    ext = EXTENSIONS[platform]
    current = data["current"]["version"]
    paths = [(current, out / f"librclone{ext}")]
    for item in [data["older"]]:
        v = item["version"]
        paths.append((v, out / "engines" / f"librclone-{v}{ext}"))
    bad = 0
    for version, path in paths:
        if not path.is_file():
            print(f"::error::{path} is missing")
            bad += 1
            continue
        if check_library(path, version) != 0:
            bad += 1
    return 1 if bad else 0


def verify(root: Path, platform: str, store: bool = False, run: bool = False,
           data: dict | None = None, older_program: bool = False) -> list[str]:
    data = data or engine_versions.read()
    include_older_program = older_program or store
    problems: list[str] = []
    engines = engines_dir(platform, root)
    list_path = engines / LIST
    if not list_path.is_file():
        return [f"{list_path} is missing"]
    try:
        entries = read_list(list_path)
    except ValueError as e:
        return [str(e)]

    wanted = expected_files(platform, root, data,
                            older_program=include_older_program)
    by_key = {(v, k): (name, path) for v, k, name, path in wanted}
    seen: dict[tuple[str, str], dict] = {}
    for entry in entries:
        key = (entry["version"], entry["kind"])
        if key in seen:
            problems.append(f"{list_path}: {key} is listed twice")
        seen[key] = entry
    for key in sorted(set(by_key) - set(seen)):
        problems.append(f"{list_path}: no entry for {key[0]} {key[1]}")
    for key in sorted(set(seen) - set(by_key)):
        problems.append(f"{list_path}: unexpected entry for {key[0]} {key[1]}")

    for (version, kind), entry in seen.items():
        if (version, kind) not in by_key:
            continue
        name, path = by_key[(version, kind)]
        if entry.get("file") != (name or None):
            problems.append(f"{list_path}: {version} {kind} names "
                            f"{entry.get('file')!r}, expected {name or None!r}")
            continue
        if not path.is_file():
            problems.append(f"{path} is missing")
            continue
        size = path.stat().st_size
        if size < SMALLEST:
            problems.append(f"{path} is only {size} bytes")
            continue
        digest = sha256_file(path)
        if digest != entry["sha256"]:
            problems.append(f"{path}: SHA-256 {digest}, the list says "
                            f"{entry['sha256']}")
    # Exact contents of engines/: a stray file (Go's generated .h is the one
    # that reached a trial package) is not part of this release.
    expected_inside = {LIST}
    expected_inside.update(
        f"licenses/rclone-{item['version']}.txt" for item in versions(data))
    for _, _, name, path in wanted:
        if name and path.parent == engines:
            expected_inside.add(f"{name}")
    if engines.is_dir():
        actual_inside = {
            path.relative_to(engines).as_posix()
            for path in engines.rglob("*")
            if path.is_file() or path.is_symlink()
        }
        for extra in sorted(actual_inside - expected_inside):
            problems.append(f"{engines / extra} is not part of this release")
    for item in versions(data):
        version = item["version"]
        lic = engines / LICENSE_DIR / f"rclone-{version}.txt"
        if not lic.is_file() or lic.stat().st_size < MIN_LICENSE:
            problems.append(f"{lic} (license of rclone {version}) is missing or empty")

    if store:
        for folder in (root, engines):
            note = folder / NOTE
            if note.exists():
                problems.append(f"{note}: a store build may not carry a beta of rclone")

    if run:
        current_program = current_paths(platform, root)[0]
        current_version = data["current"]["version"]
        # A test release may carry a pinned beta as its current program, with
        # rclone-beta.json beside it (dev/beta-engine.md); its in-process
        # library stays the pinned stable one.
        beta = None
        note = root / NOTE
        if not store and note.is_file():
            try:
                beta = json.loads(note.read_text(encoding="utf-8")).get("version")
            except (OSError, ValueError):
                beta = None
        programs = [(current_version, current_program)]
        if include_older_program:
            programs += [(data["older"]["version"],
                          by_key[(data["older"]["version"], "program")][1])]
        programs_say: dict[str, str] = {}
        for version, path in programs:
            if not path.is_file():
                problems.append(f"{path} is missing, cannot run it")
                continue
            if os.name != "nt":
                if not os.access(path, os.X_OK):
                    problems.append(f"{path} is not executable")
                    continue
            env = {k: v for k, v in os.environ.items()
                   if k not in ("RCLONE_VERSION", "RCLONE_CONFIG")}
            # rclone's own word for "no config file". os.devnull is "nul" on
            # Windows and rclone only knows "NUL": it then fails to start.
            env["RCLONE_CONFIG"] = "notfound"
            try:
                done = subprocess.run([str(path), "version"], capture_output=True,
                                      text=True, env=env, timeout=120)
            except (OSError, subprocess.TimeoutExpired) as e:
                problems.append(f"{path} did not run: {e}")
                continue
            first = done.stdout.split("\n", 1)[0].strip()
            expected = (f"rclone {beta}"
                        if version == current_version and beta else
                        f"rclone {version}")
            if first != expected:
                complaint = done.stderr.strip()[-400:]
                problems.append(
                    f"{path} says {first!r}, expected {expected!r}"
                    f" (exit {done.returncode})"
                    + (f": {complaint}" if complaint else ""))
            else:
                print(f"  says {first}   {path}")
                programs_say[version] = first
        libraries = [(current_version, by_key[(current_version, "library")][1])]
        libraries += [(v, by_key[(v, "library")][1])
                      for v in [data["older"]["version"]]]
        for version, path in libraries:
            if not path.is_file():
                problems.append(f"{path} is missing, cannot start it")
                continue
            try:
                done = subprocess.run(
                    [sys.executable, str(Path(__file__).resolve()),
                     "check-library", "--path", str(path),
                     "--expected", version],
                    capture_output=True, text=True, timeout=180)
            except (OSError, subprocess.TimeoutExpired) as e:
                problems.append(f"{path} did not start: {e}")
                continue
            if done.returncode != 0:
                problems.append((done.stdout + done.stderr).strip() or
                                f"{path} did not start")
            else:
                print(done.stdout.strip())
        # The packaged current library and current program must be the same
        # version (coordinator point 4), except a test release carrying a beta
        # program whose library is the pinned stable one.
        current_library = by_key[(current_version, "library")][1]
        if (current_library.is_file() and programs_say.get(current_version)
                and not (beta and programs_say[current_version] != f"rclone {current_version}")):
            try:
                said = library_version(current_library)
            except Exception:  # noqa: BLE001 - reported by the child above
                said = ""
            said = ("rclone " + said
                    if said and not said.startswith("rclone ") else said)
            if said and said != programs_say[current_version]:
                problems.append(
                    f"current library says {said!r} but the current program "
                    f"says {programs_say[current_version]!r}")
    return problems


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("programs")
    p.add_argument("--triple", required=True)
    p.add_argument("--dest", required=True)
    p.add_argument("--part", default="current",
                   choices=("current", "older", "both"))
    p = sub.add_parser("write-list")
    p.add_argument("--platform", required=True, choices=PLATFORMS)
    p.add_argument("--root", required=True)
    p.add_argument("--older-program", action="store_true")
    for name in ("verify",):
        p = sub.add_parser(name)
        p.add_argument("--platform", required=True, choices=PLATFORMS)
        p.add_argument("--root", required=True)
        p.add_argument("--older-program", action="store_true",
                       help="the package also carries the older program")
        p.add_argument("--store", action="store_true")
        p.add_argument("--run", action="store_true")
    p = sub.add_parser("licenses")
    p.add_argument("--dest", required=True)
    p = sub.add_parser("check-library")
    p.add_argument("--path", required=True)
    p.add_argument("--expected", required=True)
    p = sub.add_parser("check-libraries")
    p.add_argument("--platform", required=True, choices=PLATFORMS)
    p.add_argument("--out", required=True)
    args = parser.parse_args(argv)
    try:
        if args.command == "programs":
            fetch_programs(args.triple, Path(args.dest), part=args.part)
        elif args.command == "write-list":
            write_list(args.platform, Path(args.root),
                       older_program=args.older_program)
        elif args.command == "verify":
            problems = verify(Path(args.root), args.platform,
                              store=args.store, run=args.run,
                              older_program=args.older_program)
            for problem in problems:
                print(f"::error::{problem}")
            if not problems:
                print(f"engines ok: {args.root} ({args.platform})")
            return 1 if problems else 0
        elif args.command == "licenses":
            write_licenses(Path(args.dest), engine_versions.read())
        elif args.command == "check-library":
            return check_library(Path(args.path), args.expected)
        elif args.command == "check-libraries":
            return check_libraries(args.platform, Path(args.out))
    except (ValueError, OSError, subprocess.CalledProcessError) as e:
        print(f"::error::{e}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
