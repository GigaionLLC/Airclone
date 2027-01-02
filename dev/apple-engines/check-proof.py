#!/usr/bin/env python3
"""Check the lines tool/engine_proof_main.dart wrote: one per start of the app.

Usage: check-proof.py results.jsonl [platform]

Both Apple platforms carry the same two engines and therefore three starts in
their proof (current, older, current). `platform` is still accepted for older
logs and defaults to macos.
"""

import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tool"))
import engine_versions  # noqa: E402

data = engine_versions.read()
platform = sys.argv[2] if len(sys.argv) > 2 else "macos"
current = data["current"]["version"]
older = [data["older"]["version"]]
want = [current, *older, current]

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
