"""Reads the virtual display from memory: save a picture, or wait for a still one.

  pictures.py save W H FILE            W and H: the part of the screen, from 0,0
  pictures.py still W H QUIET TIMEOUT ALLOW

"still" ends once, for QUIET seconds, nothing has changed on screen and the app
and its engine have had nothing to do. The second half matters: without a GPU the
app can stop drawing for a second while it compiles shaders. ALLOW is how many
pixels may change all the same (a blinking text cursor). Exit 1 when TIMEOUT
seconds pass first.
"""
import mmap
import struct
import sys
import time
from pathlib import Path

from PIL import Image, ImageChops


class Screen:
    """The XWD file Xvfb keeps up to date (-fbdir)."""

    def __init__(self, width, height):
        with open("/tmp/fb/Xvfb_screen0", "rb") as f:
            self.memory = mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ)
        header = struct.unpack(">25I", self.memory[:100])
        self.size = header[4], header[5]
        self.stride = header[12]
        self.start = header[0] + header[19] * 12  # after the header and the colours
        self.crop = 0, 0, min(width, self.size[0]), min(height, self.size[1])

    def grab(self):
        w, h = self.size[0], self.crop[3]
        data = self.memory[self.start:self.start + self.stride * h]
        image = Image.frombuffer("RGB", (w, h), data, "raw", "BGRX", self.stride, 1)
        return image.crop(self.crop)


def changed(a, b):
    box = ImageChops.difference(a, b).getbbox()
    if box is None:
        return 0
    grey = ImageChops.difference(a.crop(box), b.crop(box)).convert("L")
    return grey.width * grey.height - grey.histogram()[0]


def app_processes():
    found = []
    for path in Path("/proc").glob("[0-9]*"):
        try:
            args = (path / "cmdline").read_bytes().split(b"\0")
        except OSError:
            continue
        if args[0].endswith(b"/bundle/airclone") or b"rcd" in args:
            found.append(path / "stat")
    return found


def cpu_seconds(processes):
    ticks = 0
    for stat in processes:
        try:
            fields = stat.read_text().rpartition(")")[2].split()
        except OSError:
            continue
        ticks += int(fields[11]) + int(fields[12])
    return ticks / 100


def still(screen, quiet, timeout, allow):
    processes = app_processes()
    began = time.monotonic()
    last, since = screen.grab(), began
    checked, used = began, cpu_seconds(processes)
    while True:
        time.sleep(0.05)
        now = time.monotonic()
        busy = False
        if now - checked >= 0.1:
            cpu = cpu_seconds(processes)
            busy = cpu - used > 0.4 * (now - checked)
            checked, used = now, cpu
        picture = screen.grab()
        # Against the picture the quiet time began with, so that a slow fade adds up.
        if busy or changed(last, picture) > allow:
            last, since = picture, now
        elif now - since >= quiet:
            return 0
        if now - began > timeout:
            print(f"still changing after {timeout:g} s", file=sys.stderr)
            return 1


command, width, height, *rest = sys.argv[1:]
display = Screen(int(width), int(height))
if command == "save":
    display.grab().save(rest[0], compress_level=3)
else:
    sys.exit(still(display, float(rest[0]), float(rest[1]), int(rest[2])))
