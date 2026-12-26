#!/usr/bin/env python3
"""Documentation linter for the Airclone doc library.

Checks the three failure modes that are invisible to someone who only opens the hub:

  1. BROKEN LINKS  - a relative markdown link whose target does not exist on disk.
                     Includes links into app/ source, which rot when files move.
  2. ORPHANS       - a doc no other doc links to. Unreachable by navigation, so a
                     low-context agent can only find it by grep.
  3. DOC SHAPE     - a wiki/core/ doc missing the shape required by
                     wiki/core/17-docs-blueprint.md section 3 (H1, purpose,
                     "When to read this", "Related").

  4. PROMISES      - the security page names a test for each promise; a named
                     file or test that no longer exists.

Unlike the inline snippets this replaces, fenced code blocks are stripped first, so
link *examples* inside a doc are not reported as broken.

Usage (from the repo root):
    python tool/check-docs.py            # report; exit 1 only on broken links
    python tool/check-docs.py --strict   # exit 1 on any finding (orphans, shape too)
    python tool/check-docs.py --quiet    # totals only

Exit codes: 0 clean, 1 findings. The `docs` job in .github/workflows/ci.yml runs
the plain form on every push and pull request, so a broken link fails CI while
orphans and shape findings stay advisory - run it locally before pushing rather
than learning from a red check. Nothing here is platform-specific and it needs no
third-party packages.
"""
from __future__ import annotations

import os
import re
import sys
from urllib.parse import unquote

# Roots scanned for docs, plus individual root-level files.
DOC_ROOTS = ("wiki", "dev", "docs")
ROOT_FILES = ("AGENT.md", "README.md", "DESIGN.md", "HOW-TO.md", "PRIVACY.md",
              "CONTRIBUTING.md")

# Excluded from the ORPHAN check only: these are addressed by tag or by directory,
# not linked individually, so "nothing links to it" is expected and fine.
ORPHAN_EXEMPT = (
    "dev/releases/",
    "dev/archive-plans/",
    "docs/store/play/whats-new-",
)

# Docs required to follow the blueprint shape.
SHAPE_SCOPE = "wiki/core/"

LINK = re.compile(r"\[([^\]]*)\]\(([^)]+)\)")
FENCE = re.compile(r"```.*?```", re.S)
INLINE_CODE = re.compile(r"`[^`\n]*`")
RELATED_HEADING = re.compile(r"^#{2,3}\s.*Related", re.M)
H1 = re.compile(r"^#\s+\S", re.M)

# The page whose table ties each security promise to a test.
PROMISES_DOC = "wiki/core/15-security.md"
PROMISES_HEADING = "Promises and the tests that hold them"
DART_STRING = r"""(?:'(?:\\.|[^'\\\n])*'|"(?:\\.|[^"\\\n])*")"""
# A test's name may be written as several strings side by side.
DART_TEST = re.compile(r"\b(?:test|testWidgets)\(\s*((?:" + DART_STRING + r"\s*)+)")


def test_names(source: str) -> set[str]:
    return {
        "".join(s[1:-1] for s in re.findall(DART_STRING, m.group(1)))
        for m in DART_TEST.finditer(source)
    }


def check_promises(repo: str, text: str) -> list[str]:
    """What is wrong with the promise table. An absent or empty table is wrong."""
    _, found, section = text.partition(PROMISES_HEADING)
    section = section.split("\n## ")[0]
    rows = [l for l in section.splitlines() if l.startswith("|")][2:]
    if not found or not rows:
        return ["the table of promises and tests is missing"]
    problems = []
    for row in rows:
        cells = [c.strip() for c in row.strip("|").split("|")]
        link = LINK.search(cells[2]) if len(cells) == 4 else None
        if not link or not re.fullmatch(r"`[^`]+`", cells[3]):
            problems.append(f"unreadable row: {row[:80]}")
            continue
        path = os.path.normpath(
            os.path.join(repo, os.path.dirname(PROMISES_DOC), link.group(2))
        )
        name = cells[3][1:-1]
        if not os.path.isfile(path):
            problems.append(f"no such test file: {link.group(2)}")
        elif name not in test_names(open(path, encoding="utf-8").read()):
            problems.append(f"no test named '{name}' in {link.group(1)}")
    return problems


def strip_code(text: str) -> str:
    """Remove fenced blocks and inline code so examples are not linted as links."""
    return INLINE_CODE.sub("", FENCE.sub("", text))


def collect(repo: str) -> list[str]:
    found: list[str] = []
    for root in DOC_ROOTS:
        base = os.path.join(repo, root)
        if not os.path.isdir(base):
            continue
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = [d for d in dirnames if d not in (".git", "node_modules")]
            for fn in filenames:
                if fn.endswith(".md"):
                    rel = os.path.relpath(os.path.join(dirpath, fn), repo)
                    found.append(rel.replace("\\", "/"))
    for fn in ROOT_FILES:
        if os.path.isfile(os.path.join(repo, fn)):
            found.append(fn)
    return sorted(set(found))


def main() -> int:
    strict = "--strict" in sys.argv
    quiet = "--quiet" in sys.argv
    repo = os.path.abspath(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

    docs = collect(repo)
    broken: list[tuple[str, str, str]] = []
    inbound: dict[str, set[str]] = {}
    shape: list[tuple[str, list[str]]] = []

    for rel in docs:
        path = os.path.join(repo, rel)
        try:
            raw = open(path, encoding="utf-8").read()
        except OSError as exc:
            broken.append((rel, "<unreadable>", str(exc)))
            continue

        body = strip_code(raw)
        for label, target in LINK.findall(body):
            t = target.strip()
            if t.startswith(("http://", "https://", "mailto:", "#")):
                continue
            t = unquote(t.split("#")[0].split("?")[0]).strip()
            if not t:
                continue
            resolved = os.path.normpath(os.path.join(os.path.dirname(path), t))
            key = os.path.relpath(resolved, repo).replace("\\", "/")
            inbound.setdefault(key, set()).add(rel)
            if not os.path.exists(resolved):
                broken.append((rel, t, label[:40]))

        if rel.startswith(SHAPE_SCOPE):
            missing = []
            if not H1.search(raw):
                missing.append("H1 title")
            if "When to read this" not in raw:
                missing.append('"When to read this"')
            if not RELATED_HEADING.search(raw):
                missing.append("Related section")
            if missing:
                shape.append((rel, missing))

    try:
        with open(os.path.join(repo, PROMISES_DOC), encoding="utf-8") as f:
            promises = check_promises(repo, f.read())
    except OSError as exc:
        promises = [f"{PROMISES_DOC} cannot be read: {exc}"]

    orphans = [
        d for d in docs
        if d not in inbound
        and not d.startswith(ORPHAN_EXEMPT)
        and d not in ROOT_FILES
    ]

    # Control bytes. A single NUL inside a .md makes git and grep treat the
    # whole file as BINARY: `git diff` stops showing changes, `grep -rn` stops
    # matching it, and reviewing that file silently becomes impossible. It has
    # happened twice here - once in a Dart string used as a cache-key
    # separator, then in the changelog sentence describing that fix, written
    # the same way. Both times the author meant an escape and typed the byte.
    control = []
    for d in docs:
        data = open(os.path.join(repo, d), "rb").read()
        bad = sorted({b for b in data if b < 9 or b in (11, 12) or 13 < b < 32})
        if bad:
            control.append((d, ", ".join("0x%02X" % b for b in bad)))

    if not quiet:
        print("=== BROKEN LINKS ===")
        print("  none" if not broken else "")
        for src, target, label in broken:
            print(f"  {src}  ->  {target}   [{label}]")

        print("\n=== ORPHANS (no doc links to these) ===")
        print("  none" if not orphans else "")
        for o in orphans:
            print(f"  {o}")

        print("\n=== SECURITY PROMISES (a named test must exist) ===")
        print("  none" if not promises else "")
        for problem in promises:
            print(f"  {problem}")

        print("")
        print("=== CONTROL BYTES (make a file binary to git and grep) ===")
        print("  none" if not control else "")
        for rel, bad in control:
            print(f"  {rel}  contains {bad}  - write the escape, not the byte")

        print(f"\n=== DOC SHAPE ({SHAPE_SCOPE}, see 17-docs-blueprint.md section 3) ===")
        print("  all conform" if not shape else "")
        for rel, missing in shape:
            print(f"  {rel}  missing: {', '.join(missing)}")

    print(
        f"\ndocs {len(docs)} | broken {len(broken)} | orphans {len(orphans)} "
        f"| control-byte files {len(control)} | shape violations {len(shape)} "
        f"| broken promises {len(promises)}"
    )

    # Hard gate, like a broken link: these make a file wrong for everyone
    # downstream, and neither is visible to whoever introduced it.
    if broken or control or promises:
        return 1
    if strict and (orphans or shape):
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
