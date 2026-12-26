#!/usr/bin/env python3
"""Byte-exact stdin/stdout probe for the proof-stdio workflow (macOS runner)."""
import os, subprocess, sys, tempfile, time

exe, label = sys.argv[1], sys.argv[2]
text = (
    "line one\n"
    "utf8: caf\u00e9 / \u65e5\u672c\u8a9e / \U0001f600\n"
    "\n"
    "no trailing newline"
)
expected = text.encode("utf-8")

def check(name, got, rc, err, ms):
    ok = (got == expected)
    print(f"  {label}/{name}: exit={rc} elapsed={ms:.0f}ms bytes={len(got)} match={ok} stderr={len(err)}b")
    if not ok:
        print("    want:", expected.hex())
        print("    got :", got.hex())
        raise SystemExit(f"byte mismatch: {label}/{name}")
    if rc != 0:
        raise SystemExit(f"nonzero exit: {label}/{name} rc={rc}")

with tempfile.TemporaryDirectory() as d:
    inp = os.path.join(d, "in.bin")
    out = os.path.join(d, "out.bin")
    err = os.path.join(d, "err.bin")
    with open(inp, "wb") as f:
        f.write(expected)

    # 1. parent process with redirected handles (stdin/stdout files, inherited handles)
    t0 = time.perf_counter()
    try:
        with open(inp, "rb") as fi, open(out, "wb") as fo, open(err, "wb") as fe:
            rc = subprocess.run([exe, "--stdio-echo"], stdin=fi, stdout=fo, stderr=fe, timeout=30).returncode
    except subprocess.TimeoutExpired:
        raise SystemExit(f"TIMEOUT {label}/redirected-file-handles after 30s")
    ms = (time.perf_counter() - t0) * 1000
    check("redirected-file-handles", open(out, "rb").read(), rc, open(err, "rb").read(), ms)

    # 2. parent process with pipes
    t0 = time.perf_counter()
    try:
        r = subprocess.run([exe, "--stdio-echo"], input=expected, stdout=subprocess.PIPE,
                           stderr=subprocess.PIPE, timeout=30)
    except subprocess.TimeoutExpired:
        raise SystemExit(f"TIMEOUT {label}/parent-pipes after 30s")
    ms = (time.perf_counter() - t0) * 1000
    check("parent-pipes", r.stdout, r.returncode, r.stderr, ms)

    # 3. shell pipeline: cat in | exe --stdio-echo > out
    t0 = time.perf_counter()
    try:
        r = subprocess.run(
            f'cat "{inp}" | "{exe}" --stdio-echo > "{out}" 2> "{err}"',
            shell=True, timeout=30,
        )
    except subprocess.TimeoutExpired:
        raise SystemExit(f"TIMEOUT {label}/shell-pipe after 30s")
    ms = (time.perf_counter() - t0) * 1000
    check("shell-pipe", open(out, "rb").read(), r.returncode, open(err, "rb").read(), ms)

    # 4. shell redirection: exe --stdio-echo < in > out
    t0 = time.perf_counter()
    try:
        r = subprocess.run(f'"{exe}" --stdio-echo < "{inp}" > "{out}" 2> "{err}"', shell=True, timeout=30)
    except subprocess.TimeoutExpired:
        raise SystemExit(f"TIMEOUT {label}/shell-redirect after 30s")
    ms = (time.perf_counter() - t0) * 1000
    check("shell-redirect", open(out, "rb").read(), r.returncode, open(err, "rb").read(), ms)

print(f"OK {label}: all four byte-exact, exit 0 on EOF")
