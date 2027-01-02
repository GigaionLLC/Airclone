#!/usr/bin/env python3
"""Fails when an Android engine would call itself `vX.Y.Z-DEV`.

    python tool/check_engine_version.py v1.76.1 app.apk app.aab librclone.so

rclone only drops the `-DEV` when the build sets fs.Version
(-X github.com/rclone/rclone/fs.Version=vX.Y.Z). The version given is the current
engine's (librclone.so); an older one (librclone_175.so) must say the version
dev/rclone-versions.json has for that series. The program cannot be run on a
build machine, the version's text is in it either way, and with -trimpath Go does
not record the flags. What does differ: the Go string variables whose value is
exactly the version. Without the flag there is one (fs.VersionTag), with it two
(and fs.Version). Any other number fails, so that a change in rclone or the linker
is noticed and not waved through. Standard library only, ASCII output only.
"""
from __future__ import annotations

import os
import re
import struct
import sys
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_android_engines  # noqa: E402
import engine_versions  # noqa: E402

ENGINE = re.compile(r"(?:^|/)librclone(?:_(\d+))?\.so$")

EXPECTED = 2
# e_machine -> the relocation type "base address plus addend"
RELATIVE = {62: 8, 183: 1027, 40: 23}  # x86_64, aarch64, arm
SHT_PROGBITS, SHT_RELA, SHT_NOBITS, SHT_REL, SHF_ALLOC = 1, 4, 8, 9, 2


class Unreadable(Exception):
    """Not a file this check understands."""


def variables_saying(elf: bytes, text: bytes) -> int:
    """How many Go string variables in .data of [elf] hold exactly [text]."""
    if elf[:4] != b"\x7fELF" or elf[5] != 1:
        raise Unreadable("not a little-endian ELF file")
    wide = elf[4] == 2
    word = 8 if wide else 4
    machine = struct.unpack_from("<H", elf, 18)[0]
    if machine not in RELATIVE:
        raise Unreadable(f"unknown machine {machine}")

    def number(at: int) -> int:
        return int.from_bytes(elf[at:at + word], "little")

    table = number(0x28 if wide else 0x20)
    size, count, names = struct.unpack_from("<HHH", elf, 0x3A if wide else 0x2E)
    layout = "<IIQQQQ" if wide else "<IIIIII"
    # name, type, flags, address, offset, size
    sections = [struct.unpack_from(layout, elf, table + i * size) for i in range(count)]
    strings = sections[names][4]

    def name(section) -> bytes:
        start = strings + section[0]
        return elf[start:elf.index(b"\0", start)]

    def offset(address: int, length: int) -> int | None:
        for _, kind, flags, start, at, span in sections:
            if (kind != SHT_NOBITS and flags & SHF_ALLOC
                    and start <= address and address + length <= start + span):
                return at + address - start
        return None

    data = [(s[3], s[3] + s[5]) for s in sections
            if s[1] == SHT_PROGBITS and name(s) == b".data"]
    found = 0
    for _, kind, _, _, at, span in sections:
        if kind not in (SHT_RELA, SHT_REL):
            continue
        step = word * (3 if kind == SHT_RELA else 2)
        for entry in range(at, at + span, step):
            where = number(entry)
            if number(entry + word) & (0xFFFFFFFF if wide else 0xFF) != RELATIVE[machine]:
                continue
            if not any(low <= where < high for low, high in data):
                continue
            # A Go string is a pointer (relocated) and then its length.
            here = offset(where, 2 * word)
            if here is None or number(here + word) != len(text):
                continue
            target = number(entry + 2 * word) if kind == SHT_RELA else number(here)
            there = offset(target, len(text))
            if there is not None and elf[there:there + len(text)] == text:
                found += 1
    return found


def engines(path: str):
    """(name, bytes) of every engine at [path]: a .so itself, or an .apk/.aab."""
    if path.endswith(".so"):
        with open(path, "rb") as f:
            yield path, f.read()
        return
    with zipfile.ZipFile(path) as z:
        for entry in z.namelist():
            if ENGINE.search(entry):
                yield f"{path}:{entry}", z.read(entry)


def version_of(label: str, current: str) -> str:
    """The version the engine called [label] has to say; "" if not offered."""
    found = ENGINE.search(label)
    digits = found.group(1) if found else None
    if digits is None:
        return current
    for item in [engine_versions.read()["older"]]:
        if build_android_engines.series_digits(item["version"]) == digits:
            return item["version"]
    return ""


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        print("usage: check_engine_version.py vX.Y.Z FILE...")
        return 2
    version, paths = argv[0], argv[1:]
    bad = 0
    for path in paths:
        seen = 0
        try:
            for label, elf in engines(path):
                seen += 1
                wanted = version_of(label, version)
                if not wanted:
                    bad += 1
                    print(f"::error::{label}: its series is not in the version list")
                    continue
                found = variables_saying(elf, wanted.encode("ascii"))
                if found == EXPECTED:
                    print(f"  says {wanted}   {label}")
                    continue
                bad += 1
                why = ("it would say -DEV: fs.Version was not set" if found < EXPECTED
                       else "rclone or the linker changed: look, then update this check")
                print(f"::error::{label}: {found} variables hold {wanted}, "
                      f"expected {EXPECTED} ({why})")
        except (OSError, Unreadable, ValueError, IndexError, struct.error,
                zipfile.BadZipFile) as e:
            print(f"::error::{path} cannot be read: {e}")
            bad += 1
            continue
        if not seen:
            print(f"::error::{path} has no librclone.so")
            bad += 1
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
