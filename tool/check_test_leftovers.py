#!/usr/bin/env python3
"""Runs the tests with empty home, config and temp folders and fails when they
leave a file or folder behind.

Usage, from app/:
    python3 ../tool/check_test_leftovers.py flutter test

Exit codes: the command's own when it fails, else 1 for leftovers, else 0.
"""
from __future__ import annotations

import fnmatch
import os
import shutil
import subprocess
import sys
import tempfile

# Where programs look for the folders that are swapped for empty ones.
FOLDERS = {
    "HOME": "home",
    "XDG_CONFIG_HOME": "config",
    "XDG_CACHE_HOME": "cache",
    "XDG_DATA_HOME": "data",
    "XDG_STATE_HOME": "state",
    "TMPDIR": "tmp",
}

# What is not a test's doing, or is meant to stay.
KEPT = (
    # The toolchain's own.
    "home/.dart*", "home/.flutter*", "home/.pub-cache", "config/dart*",
    "config/flutter*", "config/tool_state", "tmp/flutter_tools.*",
    "tmp/dart_*",
    # A made folder for settings with nothing in it.
    "config/rclone",
    # The engine keeps its lock file, by design.
    "tmp/*_rcd.lock",
)


def leftovers(root: str) -> list[str]:
    """What is under the swapped folders, but for [KEPT]."""
    found: list[str] = []
    for top in FOLDERS.values():
        for dirpath, dirnames, filenames in os.walk(os.path.join(root, top)):
            for name in sorted(dirnames + filenames):
                path = os.path.join(dirpath, name)
                rel = os.path.relpath(path, root).replace("\\", "/")
                if any(fnmatch.fnmatchcase(rel, k) for k in KEPT):
                    if name in dirnames:
                        dirnames.remove(name)
                    continue
                found.append(rel)
    return found


def main() -> int:
    command = sys.argv[1:]
    if not command:
        print(__doc__)
        return 2
    # Short: the path of a socket may not be longer than about 100 bytes.
    root = tempfile.mkdtemp(prefix="left-")
    try:
        env = dict(os.environ)
        # The packages stay where they are.
        env.setdefault("PUB_CACHE", os.path.expanduser("~/.pub-cache"))
        for variable, name in FOLDERS.items():
            path = os.path.join(root, name)
            os.mkdir(path)
            env[variable] = path
        code = subprocess.call(command, env=env)
        found = leftovers(root)
        for path in found:
            print(f"left behind: {path}")
        print(f"leftovers: {len(found)}")
        return code or (1 if found else 0)
    finally:
        # Only ever the folder made above.
        shutil.rmtree(root, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
