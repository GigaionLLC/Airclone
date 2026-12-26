#!/usr/bin/env python3
"""Look into release files: is the console program airclone-cli in them?

    python tool/release_cli.py airclone-windows-x64.zip airclone.msix ...

The console program must sit beside the app in every desktop package
(DECISIONS.md D3). A build that silently leaves it out looks complete and is
useless from a terminal, so the finished archives are asked here when they are
made.

Only archives that can be listed here are checked. AppImage, Flatpak, DMG and
the Inno installer carry the same folder as the zip or the app; release.yml runs
airclone-cli --help from inside those packages too.

Exit code: 0 = every file has airclone-cli, 1 = one has not, 2 = bad usage or a
file that is not known. ASCII output only (AGENT.md rule 12).
"""
from __future__ import annotations

import os
import sys
import tarfile
import zipfile

# The compiled Dart executable is about 8 MB; anything far smaller is not it.
SMALLEST = 1024 * 1024
MAC_STARTER = "Airclone.app/Contents/MacOS/airclone-cli"

# On a Mac airclone-cli itself is a small starter; the programs lie beside it.
CLIS: dict[str, tuple[str, ...]] = {
    "airclone-windows-x64.zip": ("airclone-cli.exe",),
    "airclone.msix": ("airclone-cli.exe",),
    "airclone-macos.zip": (
        "Airclone.app/Contents/MacOS/airclone-cli-arm64",
        "Airclone.app/Contents/MacOS/airclone-cli-x86_64",
        MAC_STARTER,
    ),
    "airclone-linux-x64.tar.gz": ("airclone-cli",),
    "airclone-linux-arm64.tar.gz": ("airclone-cli",),
}


def contents(path: str) -> dict[str, tuple[int, bool]]:
    """Every file in [path]: size and whether at least one execute bit is set."""
    if path.endswith(".tar.gz"):
        with tarfile.open(path) as t:
            return {
                m.name.removeprefix("./"): (m.size, bool(m.mode & 0o111))
                for m in t
                if m.isfile()
            }
    with zipfile.ZipFile(path) as z:
        # Zip entries from Windows tools carry no Unix mode; executability is
        # either implied by the extension or checked by running the binary.
        return {i.filename: (i.file_size, True) for i in z.infolist()}


def missing(path: str) -> list[str]:
    """What is wrong with the console program in [path]."""
    inside = contents(path)
    return [w for name in CLIS[os.path.basename(path)] for w in _wrong(path, name, inside)]


def _wrong(path: str, name: str, inside: dict[str, tuple[int, bool]]) -> list[str]:
    candidates = [name]
    if path.endswith(".tar.gz"):
        # release.yml tars the bundle as `.` (./airclone-cli); linux-runner.yml
        # tars the parent folder as `bundle/` (bundle/airclone-cli).
        candidates.append(f"bundle/{name}")
    present = [n for n in candidates if n in inside]
    if not present:
        return [f"{name} is not in it"]
    size, executable = inside[present[0]]
    wrong = []
    if size < (1 if name == MAC_STARTER else SMALLEST):
        wrong.append(f"{name} is only {size} bytes")
    if not executable:
        wrong.append(f"{name} is not executable")
    return wrong


def main(paths: list[str]) -> int:
    unknown = [p for p in paths if os.path.basename(p) not in CLIS]
    if not paths or unknown:
        print(f"::error::release_cli.py does not know {unknown or 'what to look at'}")
        return 2
    bad = 0
    for path in paths:
        name = os.path.basename(path)
        try:
            wrong = missing(path)
        except (OSError, EOFError, zipfile.BadZipFile, tarfile.TarError) as e:
            wrong = [f"cannot be read: {e}"]
        for w in wrong:
            print(f"::error::{name} has no airclone-cli: {w}")
        if not wrong:
            print(f"  cli      {name}")
        bad += bool(wrong)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
