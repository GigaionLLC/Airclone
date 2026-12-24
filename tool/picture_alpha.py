#!/usr/bin/env python3
"""Is a PNG see-through anywhere? Used by tool/play_images.py and asc_screenshots.py.

Both stores refuse transparency in screenshots. An alpha channel in which every
pixel is solid is a different thing: iPhone and iPad pictures come out of the
simulator that way, and Apple has taken them. So this looks at the pixels, not only
at the header.

It needs no picture library, and it undoes no filters, which would take minutes in
Python. In a picture that is solid everywhere, the alpha bytes of a stored line can
only have one content for each kind of filter. A line that differs has a pixel that
isn't solid.
"""

from __future__ import annotations

import struct
import zlib

CHANNELS = {4: 2, 6: 4}  # the colour types with alpha: grey, and red green blue


def solid(kind: int, width: int, first: bool) -> bytes:
    """One alpha byte of every pixel of a line, as filter `kind` stores solid ones."""
    start, rest = {
        0: (255, 255),                         # none
        1: (255, 0),                           # minus the pixel to the left
        2: (255, 255) if first else (0, 0),    # minus the pixel above
        3: (255, 128) if first else (128, 0),  # minus the average of the two
        4: (255, 0) if first else (0, 0),      # minus the closest of three (Paeth)
    }[kind]
    return bytes([start]) + bytes([rest]) * (width - 1)


def see_through(data: bytes) -> bool:
    """True when a pixel of this PNG isn't solid. ValueError when it can't be read."""
    width, height, depth, colour, _, _, interlaced = struct.unpack(">IIBBBBB", data[16:29])
    at, packed, table = 8, [], None
    while at + 8 <= len(data):
        size, kind = struct.unpack(">I4s", data[at:at + 8])
        if kind == b"IDAT":
            packed.append(data[at + 8:at + 8 + size])
        elif kind == b"tRNS":
            table = data[at + 8:at + 8 + size]
        at += 12 + size
    if table is not None:
        # With a palette it is one value per colour, otherwise one see-through colour.
        return colour != 3 or any(b != 255 for b in table)
    if colour not in CHANNELS:
        return False
    if interlaced:
        raise ValueError("it has an alpha channel and is interlaced; save it without either")
    step = CHANNELS[colour] * depth // 8  # bytes of one pixel
    alpha = range(step - depth // 8, step)
    line = 1 + width * step
    try:
        raw = zlib.decompress(b"".join(packed))
    except zlib.error as e:
        raise ValueError("the picture is damaged (%s)" % e) from None
    if len(raw) != line * height or any(raw[y * line] > 4 for y in range(height)):
        raise ValueError("the picture is damaged")
    want = {(k, first): solid(k, width, first) for k in range(5) for first in (True, False)}
    return any(raw[y * line + 1 + a:(y + 1) * line:step] != want[raw[y * line], y == 0]
               for y in range(height) for a in alpha)
