#!/usr/bin/env python3
"""Check the lines tool/engine_proof_main.dart wrote: one per start of the app.

Usage: check-proof.py results.jsonl
"""

import json
from pathlib import Path
import sys

pin = json.loads((Path(__file__).resolve().parents[1] / "rclone-versions.json").read_text())
older = [v["version"] for v in pin["older"]]
want = [pin["current"]["version"], *older, pin["current"]["version"]]

lines = [json.loads(x.removeprefix("ENGINE-PROOF "))
         for x in Path(sys.argv[1]).read_text().splitlines() if x.strip()]
for line in lines:
    print(json.dumps(line))
errors = [x["error"] for x in lines if "error" in x]
assert not errors, errors
got = [x["version"] for x in lines]
assert got == want, f"versions by start: {got}, expected {want}"
for before, after in zip(lines, lines[1:]):
    assert after["chosen"] == before["next"], "the choice did not survive the restart"
assert all(x["listed"] == 20 and x["copiedEqual"] for x in lines), "list or copy failed"
print(f"OK: {len(lines)} starts, {' -> '.join(got)}")
