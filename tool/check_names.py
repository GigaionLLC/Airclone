#!/usr/bin/env python3
"""No real names of people, computers or remotes in this public repository.

Examples in comments, tests and docs tend to start as a paste from a real
session: a home folder, a log line, the name of a remote. This has happened
several times (AGENT.md rule 21). So examples use invented names, and what has
the shape of a real one fails here:

1. a home folder of somebody who is not on the list of invented people;
2. the name that Windows gives a computer (DESKTOP-..., LAPTOP-..., WIN-...);
3. the remote in a line of rclone's log, unless it is an invented one.

A shape is all this can know. A list of the real names would publish them, so
that check is a git hook which reads a private file: .githooks/names.sh.

The finding names the place, not what stands there: the log of CI is public.

    python tool/check_names.py            every file that git knows
    python tool/check_names.py FILE...    these files

Exit 1 = found something. Standard library only, ASCII output only (rule 12).
"""
from __future__ import annotations

import re
import subprocess
import sys

# Invented people. Add one only if it is nobody's account name.
PEOPLE = {
    "a", "alice", "bob", "docs", "example", "jo", "lab", "m", "me", "meg",
    "name", "public", "runner", "runneradmin", "sam", "sample", "shared",
    "someone", "test", "u", "user", "username", "x", "you", "yourname",
}
# A remote in a log line is invented when one of these is a part of its name.
REMOTES = {"example", "home", "sample", "test"}

HOME = re.compile(r"(?:[a-z]:(?:\\{1,2}|/)users(?:\\{1,2}|/)|(?<![\w.~-])/home/|(?<![\w.~-])/users/)"
                  r"([a-z0-9][\w.-]*)", re.I)
COMPUTER = re.compile(r"\b(?:DESKTOP|LAPTOP|WIN)-(?=[A-Z0-9]*\d)(?=[A-Z0-9]*[A-Z])[A-Z0-9]{7,}\b")
LOG_REMOTE = re.compile(r"\b(?:NOTICE|ERROR|INFO|DEBUG) *: *([A-Z0-9]+(?:[-_][A-Z0-9]+)+):"
                        r"|\b(?:drive|remote|root) '([\w.-]{2,}):")


def findings(text: str) -> list[tuple[int, str]]:
    """(line, what it looks like) for each place in a file."""
    out = []
    for n, line in enumerate(text.splitlines(), 1):
        for m in HOME.finditer(line):
            if m[1].rstrip(".").lower() not in PEOPLE:
                out.append((n, "the home folder of a real person"))
        if COMPUTER.search(line):
            out.append((n, "the name of a real computer"))
        for m in LOG_REMOTE.finditer(line):
            if not REMOTES & set(re.split(r"[-_.]", (m[1] or m[2]).lower())):
                out.append((n, "the name of a real remote"))
    return out


def tracked() -> list[str]:
    return subprocess.run(["git", "ls-files", "-z"], check=True, capture_output=True
                          ).stdout.decode("utf-8").split("\0")[:-1]


def main(paths: list[str]) -> int:
    found = 0
    for path in paths or tracked():
        try:
            with open(path, "rb") as f:
                data = f.read()
        except OSError:
            continue  # a link, a submodule, or gone from the working tree
        if b"\0" in data[:8192]:
            continue
        for line, what in findings(data.decode("utf-8", "replace")):
            found += 1
            print("%s:%d: looks like %s" % (path.encode("ascii", "replace").decode(), line, what))
    if found:
        print("\n%d found. Use an invented name (AGENT.md rule 21), or add it to the lists in"
              "\ntool/check_names.py when it is one." % found)
        return 1
    print("names: 0 findings")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
