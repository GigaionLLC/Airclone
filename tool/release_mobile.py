#!/usr/bin/env python3
"""Look into the phone and TV apps: is the desktop-only part really left out?

    python tool/release_mobile.py airclone-android-*.apk airclone-ios-unsigned.ipa

The command line (airclone-cli) and Assistant access are for computers. The
compiler drops them from the apps for Android, iPhone and iPad, because
`assistantPossibleHere` (app/lib/src/assistant/host.dart) is false there. A
place that asks something else instead would bring them back without anybody
seeing it, so the finished apps are asked here when they are made.

Exit code: 0 = none has them, 1 = one has, 2 = bad usage or no app code found.
ASCII output only (AGENT.md rule 12).
"""
from __future__ import annotations

import sys
import zipfile

WORDS = ("Assistant access", "airclone-cli", "AI assistant", "Claude Desktop", "assistant.json", "--mcp")
# The compiled Dart code: Android (.apk, .aab) and iOS (.ipa).
CODE = ("/libapp.so", "/App.framework/App")


def found(data: bytes) -> list[str]:
    """The words of the desktop-only part that are in this compiled code."""
    return [w for w in WORDS if w.encode() in data or w.encode("utf-16-le") in data]


def check(path: str) -> int:
    with zipfile.ZipFile(path) as z:
        code = [n for n in z.namelist() if n.endswith(CODE)]
        bad = {n: words for n in code if (words := found(z.read(n)))}
    if not code:
        print(f"::error::{path}: no compiled app code found, so nothing was checked")
        return 2
    for name, words in bad.items():
        print(f"::error::{path}: {name} has the desktop-only part: {', '.join(words)}")
    if not bad:
        print(f"{path}: no command line and no Assistant access ({len(code)} looked at)")
    return 1 if bad else 0


def main(paths: list[str]) -> int:
    if not paths:
        print(__doc__)
        return 2
    return max(check(p) for p in paths)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
