#!/usr/bin/env python3
"""Put one app picture on the brand-blue store canvas, with a short caption.

    python dev/store/frame.py --device windows --caption "Two clouds, side by side" IN.png OUT.png
    python dev/store/frame.py --device tv IN.png OUT.png     (no frame: TV pictures stay raw)
    python dev/store/frame.py --device mac --check OUT.png
    python dev/store/frame.py --sizes                        (which window size fits which canvas)

Every store and every device gets the same look: gradient, caption, round
corners, soft shadow. The app picture is never enlarged. One that is too big is
scaled down, and the output says so: take it at the size of --sizes to keep its
pixels 1:1.

Needs Pillow only. The font (Roboto Bold, Apache 2.0) is in fonts/, so Windows,
mac and Linux give the same picture.
"""

from __future__ import annotations

import argparse
import os
import sys
from dataclasses import dataclass

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

FONT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fonts", "Roboto-Bold.ttf")

# The brand gradient of gen_store_shots.py (top-left -> bottom-right).
GRADIENT_FROM = (35, 140, 228)
GRADIENT_TO = (11, 60, 140)

# Shares of the canvas, the same for every device.
CAPTION_ZONE = 0.145  # of the height: the caption is in here, never the app
BOTTOM = 0.040  # of the height, at least free below the app
APP_WIDTH = 0.90  # of the width, at most for the app
CAPTION_WIDTH = 0.88  # of the width, at most for the caption
LINE = 1.18  # from line to line, in font sizes

MAX_BYTES = 8 * 1024 * 1024  # Google Play's limit, the lowest of the stores


@dataclass(frozen=True)
class Device:
    canvas: tuple[int, int]
    fits: str  # what to give to it
    corner: int = 0  # radius of the app picture, in canvas pixels

    @property
    def portrait(self) -> bool:
        return self.canvas[1] > self.canvas[0]

    @property
    def zone(self) -> int:
        return round(self.canvas[1] * CAPTION_ZONE)

    @property
    def box(self) -> tuple[int, int]:
        """The biggest app picture that goes in 1:1."""
        w, h = self.canvas
        return round(w * APP_WIDTH), h - self.zone - round(h * BOTTOM)

    @property
    def font_size(self) -> int:
        # A tall canvas has room for two lines, a wide one for one bigger one.
        return round(self.zone * (0.25 if self.portrait else 0.37))


DEVICES = {
    "windows": Device((1920, 1080), "a 1600x880 window at 100% scaling, 1:1", 12),
    "mac": Device((2560, 1600), "a 2080x1240 window, 1:1 (on a 1920x1080 display: 1840x1000)", 18),
    "phone": Device((1080, 1920), "a 864x1560 screen, 1:1 (wm size 864x1560, wm density 336); "
                    "a 1080x2400 capture is scaled to 65%", 28),
    "tablet7": Device((1920, 1080), "a 1560x880 screen, 1:1 (wm size 1560x880, wm density 213)", 16),
    "tablet10": Device((2560, 1440), "a 2080x1172 screen, 1:1 (wm size 2080x1172, wm density 240)", 20),
    "tv": Device((1920, 1080), "the raw 1920x1080 capture, without a frame"),
    "iphone": Device((1320, 2868), "the native 1320x2868 capture, scaled to 81%", 72),
    "ipad": Device((2064, 2752), "the native 2064x2752 capture, scaled to 81%", 40),
}


def fail(message: str) -> None:
    raise SystemExit(f"frame.py: {message}")


def gradient(size: tuple[int, int]) -> Image.Image:
    """Diagonal: GRADIENT_FROM top-left, GRADIENT_TO bottom-right. Each row is a
    piece of one long strip, moved a little further."""
    w, h = size
    long = 2 * w - 1
    strip = Image.new("RGB", (long, 1))
    strip.putdata([
        tuple(round(a + (b - a) * i / (long - 1)) for a, b in zip(GRADIENT_FROM, GRADIENT_TO))
        for i in range(long)
    ])
    out = Image.new("RGB", size)
    for y in range(h):
        x = round(y / (h - 1) * (w - 1))
        out.paste(strip.crop((x, 0, x + w, 1)), (0, y))
    return out


def caption_lines(text: str, device: Device, font: ImageFont.FreeTypeFont) -> list[str]:
    """One line, or two of about the same length on a tall canvas."""
    text = " ".join(text.split())
    if not text:
        fail("the caption is empty")
    if text.endswith("."):
        fail("a caption has no full stop at its end")
    room = device.canvas[0] * CAPTION_WIDTH
    if font.getlength(text) <= room:
        return [text]
    words = text.split(" ")
    if device.portrait and len(words) > 1:
        pairs = [(" ".join(words[:i]), " ".join(words[i:])) for i in range(1, len(words))]
        best = min(pairs, key=lambda p: max(font.getlength(line) for line in p))
        if max(font.getlength(line) for line in best) <= room:
            return list(best)
    fits = int(len(text) * room / font.getlength(text)) * (2 if device.portrait else 1)
    fail(f"the caption is too long: {len(text)} letters, about {fits} fit: {text!r}")
    return []


def compose(shot: Image.Image, caption: str, device: Device) -> tuple[Image.Image, float]:
    font = ImageFont.truetype(FONT, device.font_size, layout_engine=ImageFont.Layout.BASIC)
    lines = caption_lines(caption, device, font)

    shot = shot.convert("RGBA")
    scale = min(1.0, device.box[0] / shot.width, device.box[1] / shot.height)
    if scale < 1:
        shot = shot.resize((round(shot.width * scale), round(shot.height * scale)), Image.LANCZOS)

    # Round corners, drawn four times as big so that their edge is smooth. What
    # is transparent in the capture (a window's own corners) stays so.
    big = Image.new("L", (shot.width * 4, shot.height * 4), 0)
    ImageDraw.Draw(big).rounded_rectangle((0, 0, big.width - 1, big.height - 1), device.corner * 4, fill=255)
    mask = ImageChops.multiply(big.resize(shot.size, Image.LANCZOS), shot.getchannel("A"))

    w, h = device.canvas
    x = (w - shot.width) // 2
    y = device.zone + (device.box[1] - shot.height) // 2

    canvas = gradient(device.canvas)
    unit = min(w, h) / 1080
    shadow = Image.new("L", canvas.size, 0)
    shadow.paste(mask.point(lambda v: v * 95 // 255), (x, y + round(10 * unit)))
    canvas.paste((0, 0, 0), (0, 0), shadow.filter(ImageFilter.GaussianBlur(18 * unit)))
    canvas.paste(shot.convert("RGB"), (x, y), mask)

    # In the middle between the top edge and the app; 0.71 is the height of
    # Roboto's capitals.
    size = device.font_size
    baseline = y / 2 + 0.71 * size / 2 - (len(lines) - 1) * LINE * size / 2
    draw = ImageDraw.Draw(canvas)
    for i, line in enumerate(lines):
        draw.text((w / 2, round(baseline + i * LINE * size)), line, font=font, fill="white", anchor="ms")
    return canvas, scale


def check(path: str, device: Device | None) -> tuple[int, int]:
    """What the stores refuse: a wrong size, an alpha channel, too many bytes."""
    if not os.path.isfile(path):
        fail(f"{path}: no such file")
    with Image.open(path) as im:
        size, mode, kind = im.size, im.mode, im.format
    known = {d.canvas for d in DEVICES.values()}
    if device and size != device.canvas:
        fail(f"{path}: {size[0]}x{size[1]}, expected {device.canvas[0]}x{device.canvas[1]}")
    if size not in known:
        fail(f"{path}: {size[0]}x{size[1]} is the canvas of no device")
    if kind != "PNG" or mode != "RGB":
        fail(f"{path}: {kind} {mode}, expected PNG RGB (no alpha)")
    if os.path.getsize(path) > MAX_BYTES:
        fail(f"{path}: {os.path.getsize(path)} bytes, more than Google Play's 8 MB")
    return size


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--device", choices=DEVICES)
    ap.add_argument("--caption")
    ap.add_argument("--check", metavar="FILE", nargs="+", help="only check finished pictures")
    ap.add_argument("--sizes", action="store_true", help="show which app picture fits which canvas")
    ap.add_argument("source", nargs="?", metavar="IN")
    ap.add_argument("out", nargs="?", metavar="OUT")
    args = ap.parse_args()
    device = DEVICES[args.device] if args.device else None

    if args.sizes:
        for name, d in DEVICES.items():
            box = d.canvas if name == "tv" else d.box
            print(f"{name:<9} canvas {d.canvas[0]}x{d.canvas[1]}, app at most {box[0]}x{box[1]}: {d.fits}")
        return 0
    if args.check:
        for path in args.check:
            w, h = check(path, device)
            print(f"ok {w}x{h} {path}")
        return 0

    if not (device and args.source and args.out):
        ap.error("give --device, IN and OUT (or --check FILE, or --sizes)")
    if not os.path.isfile(args.source):
        fail(f"{args.source}: no such file")
    if os.path.abspath(args.source) == os.path.abspath(args.out):
        fail("IN and OUT are the same file")
    with Image.open(args.source) as im:
        shot = im.copy()

    if args.device == "tv":
        if args.caption:
            fail("TV pictures have no caption")
        if shot.size != device.canvas:
            fail(f"a TV capture must be 1920x1080, this one is {shot.width}x{shot.height}")
        picture, note = shot.convert("RGB"), "raw"
    else:
        if not args.caption:
            ap.error("--caption is missing")
        if len(args.caption.split()) > 6:
            print("note: more than 6 words in the caption", file=sys.stderr)
        picture, scale = compose(shot, args.caption, device)
        note = "app 1:1" if scale == 1 else f"app scaled to {scale:.0%}"
        if scale == 1 and shot.width < 0.7 * device.box[0] and shot.height < 0.7 * device.box[1]:
            print(f"note: a small app picture ({shot.width}x{shot.height}); best is {device.fits}", file=sys.stderr)

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    picture.save(args.out, "PNG", optimize=True)
    check(args.out, device)
    print(f"wrote {args.out} ({device.canvas[0]}x{device.canvas[1]}, {note})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
