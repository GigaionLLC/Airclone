#!/usr/bin/env python3
"""tool/check_engine_version.py, on a tiny ELF made here, and the build lines it guards."""
from __future__ import annotations

import io
import os
import struct
import sys
import tempfile
import unittest
import zipfile
from contextlib import redirect_stdout

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_engine_version as check  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VERSION = "v1.76.1"


def elf(variables: int) -> bytes:
    """A 64-bit x86 file with [variables] Go strings holding VERSION in .data."""
    text_at, data_at = 0x1000, 0x2000
    names = b"\0.rodata\0.data\0.rela.dyn\0.shstrtab\0"
    rodata = VERSION.encode()
    data = b"".join(struct.pack("<QQ", 0, len(rodata)) for _ in range(variables))
    rela = b"".join(struct.pack("<QQq", data_at + 16 * i, 8, text_at)
                    for i in range(variables))
    bodies = [rodata, data, rela, names]
    offsets, at = [], 64
    for body in bodies:
        offsets.append(at)
        at += len(body)
    sections = [(0, 0, 0, 0, 0, 0),
                (names.index(b".rodata"), 1, 2, text_at, offsets[0], len(rodata)),
                (names.index(b".data"), 1, 3, data_at, offsets[1], len(data)),
                (names.index(b".rela.dyn"), 4, 2, 0x3000, offsets[2], len(rela)),
                (names.index(b".shstrtab"), 3, 0, 0, offsets[3], len(names))]
    header = bytearray(64)
    header[:6] = b"\x7fELF\x02\x01"
    struct.pack_into("<H", header, 18, 62)
    struct.pack_into("<Q", header, 0x28, at)
    struct.pack_into("<HHH", header, 0x3A, 64, len(sections), 4)
    table = b"".join(struct.pack("<IIQQQQ", *s) + b"\0" * 24 for s in sections)
    return bytes(header) + b"".join(bodies) + table


class CheckEngineVersion(unittest.TestCase):
    def run_on(self, *variables: int) -> int:
        with tempfile.TemporaryDirectory() as d:
            apk = os.path.join(d, "a.apk")
            with zipfile.ZipFile(apk, "w") as z:
                for i, n in enumerate(variables):
                    z.writestr(f"lib/abi{i}/librclone.so", elf(n))
            with redirect_stdout(io.StringIO()):
                return check.main([VERSION, apk])

    def test_the_version_was_set(self) -> None:
        self.assertEqual(self.run_on(2, 2, 2), 0)

    def test_one_engine_would_say_dev(self) -> None:
        self.assertEqual(self.run_on(2, 1, 2), 1)

    def test_a_number_nobody_expected_is_not_waved_through(self) -> None:
        self.assertEqual(self.run_on(3), 1)

    def test_no_engine(self) -> None:
        self.assertEqual(self.run_on(), 1)

    def test_an_older_engine_says_its_own_version(self) -> None:
        older = check.engine_versions.read()["older"][0]["version"]
        digits = check.build_android_engines.series_digits(older)
        name = f"lib/abi/librclone_{digits}.so"
        self.assertEqual(check.version_of(name, VERSION), older)
        self.assertEqual(check.version_of("lib/abi/librclone.so", VERSION), VERSION)
        self.assertEqual(check.version_of("lib/abi/librclone_100.so", VERSION), "")

    def test_every_android_build_sets_it_and_the_release_checks(self) -> None:
        flag = "-X github.com/rclone/rclone/fs.Version="
        with open(os.path.join(ROOT, ".github/workflows/release.yml"), encoding="utf-8") as f:
            workflow = f.read()
        with open(os.path.join(ROOT, "dev/android/build-rclone.ps1"), encoding="utf-8") as f:
            script = f.read()
        with open(os.path.join(ROOT, "tool/build_android_engines.py"), encoding="utf-8") as f:
            builder = f.read()
        self.assertIn(f'f"-s -w -buildid= {flag}{{version}}"', builder)
        self.assertIn("tool/build_android_engines.py", workflow)
        self.assertIn(f'-ldflags "-s -w -buildid= {flag}$RcloneVersion"', script)
        self.assertIn("tool/check_engine_version.py", workflow)


if __name__ == "__main__":
    unittest.main()
