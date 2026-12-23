"""Makes the sample home for the README pictures: sample.py FOLDER

A tidy trip with photos, a film and papers on a "home server", and an archive on
S3 storage. Every photo is drawn here from random numbers, so nothing in it, and
no name, belongs to anyone. The numbers have a fixed seed and the dates are
fixed: two runs give the same pictures.
"""
import math
import os
import random
import subprocess
import sys
import zipfile
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

HOME = Path(sys.argv[1])
TRIP = HOME / "server/Photos/Summer trip"
ARCHIVE = HOME / "archive/family-photos"
W, H = 1200, 800
FONT = "/usr/share/fonts/truetype/open-sans/OpenSans-{}.ttf"


def mix(a, b, t):
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))


def gradient(size, stops):
    """Top to bottom through the colours in stops."""
    w, h = size
    column = Image.new("RGB", (1, h))
    for y in range(h):
        at = y / max(1, h - 1) * (len(stops) - 1)
        i = min(int(at), len(stops) - 2)
        column.putpixel((0, y), mix(stops[i], stops[i + 1], at - i))
    return column.resize(size)


def ridge(rnd, w, base, height, rough):
    """The line of a mountain range: halve and shift, again and again."""
    line = [rnd.uniform(-1, 1) for _ in range(4)]
    scale = 1.0
    while len(line) < w:
        scale *= rough
        line = [v for a, b in zip(line, line[1:]) for v in (a, (a + b) / 2 + rnd.uniform(-scale, scale))] + line[-1:]
    step = w / (len(line) - 1)
    return [(i * step, base - v * height) for i, v in enumerate(line)]


def glow(img, x, y, radius, colour, strength):
    light = Image.new("L", img.size, 0)
    ImageDraw.Draw(light).ellipse((x - radius, y - radius, x + radius, y + radius), fill=strength)
    light = light.filter(ImageFilter.GaussianBlur(radius * 0.6))
    img.paste(Image.new("RGB", img.size, colour), (0, 0), light)


def clouds(img, rnd, colour, count):
    w, h = img.size
    veil = Image.new("L", img.size, 0)
    d = ImageDraw.Draw(veil)
    for _ in range(count):
        x, y = rnd.uniform(0, w), rnd.uniform(0.05, 0.38) * h
        for _ in range(14):
            cx, cy = x + rnd.gauss(0, w * 0.07), y + rnd.gauss(0, h * 0.012)
            rx, ry = rnd.uniform(0.02, 0.07) * w, rnd.uniform(0.006, 0.02) * h
            d.ellipse((cx - rx, cy - ry, cx + rx, cy + ry), fill=rnd.randint(70, 170))
    img.paste(Image.new("RGB", img.size, colour), (0, 0), veil.filter(ImageFilter.GaussianBlur(w * 0.012)))


def pine(d, x, y, size, colour):
    d.rectangle((x - size * 0.03, y - size * 0.1, x + size * 0.03, y), fill=colour)
    for i in range(5):
        top, half = y - size + i * size * 0.17, size * (0.09 + i * 0.045)
        d.polygon([(x, top), (x - half, top + size * 0.27), (x + half, top + size * 0.27)], fill=colour)


def photo(seed, sky, land, sun=None, water=None, trees=0, cloud=None, stars=0, layers=4, size=(W, H), sand=None):
    """One landscape. land: the farthest and the nearest colour of the hills."""
    rnd = random.Random(seed)
    w, h = size
    img = gradient(size, sky)
    d = ImageDraw.Draw(img)
    for _ in range(stars):
        x, y, r = rnd.uniform(0, w), rnd.uniform(0, h * 0.6), rnd.choice([0.8, 1, 1, 1.6])
        d.ellipse((x - r, y - r, x + r, y + r), fill=mix(sky[0], (255, 255, 245), rnd.uniform(0.4, 1)))
    if sun:
        x, y, r, colour = sun[0] * w, sun[1] * h, sun[2] * h, sun[3]
        glow(img, x, y, r * 5, colour, 120)
        glow(img, x, y, r * 2, colour, 190)
        ImageDraw.Draw(img).ellipse((x - r, y - r, x + r, y + r), fill=mix(colour, (255, 255, 255), 0.6))
    if cloud:
        clouds(img, rnd, cloud, 6)
    shore = round(h * (0.62 if water else 1.0))
    for i in range(layers):
        near = i / max(1, layers - 1)
        base = h * (0.44 + near * (0.16 if water else 0.36))
        line = ridge(rnd, w, base, h * (0.13 - near * 0.07), 0.52)
        mask = Image.new("L", size, 0)
        ImageDraw.Draw(mask).polygon([(0, h), *line, (w, h)], fill=255)
        colour = mix(land[0], land[1], near)
        shade = gradient(size, [mix(colour, sky[-1], 0.05), colour, mix(colour, sky[-1], 0.45 - near * 0.4)])
        img.paste(shade, (0, 0), mask.filter(ImageFilter.GaussianBlur(0.7)))
        if trees and near > 0.5:
            d = ImageDraw.Draw(img)
            for _ in range(trees):
                x, y = line[rnd.randrange(len(line))]
                pine(d, x, y + h * 0.03, h * rnd.uniform(0.05, 0.08) * (0.7 + near), mix(colour, (5, 20, 20), 0.35))
    if water:
        below = h - shore
        mirror = img.crop((0, shore - below, w, shore)).transpose(Image.Transpose.FLIP_TOP_BOTTOM)
        mirror = mirror.filter(ImageFilter.GaussianBlur(2.5))
        mirror = Image.blend(mirror, gradient(mirror.size, [mix(water, sky[-1], 0.4), water]), 0.42)
        d = ImageDraw.Draw(mirror)
        for _ in range(170):
            y = below * rnd.random() ** 0.6
            length, x = rnd.uniform(0.01, 0.08) * w * (0.4 + y / below), rnd.uniform(0, w)
            d.line((x, y, x + length, y), fill=mix(mirror.getpixel((min(w - 1, int(x)), int(y))), (255, 255, 255), 0.16),
                   width=1 + int(2 * y / below))
        img.paste(mirror.filter(ImageFilter.GaussianBlur(0.8)), (0, shore))
    if sand:
        line = [(x, h * (0.86 + 0.05 * math.sin(x / w * 3 + seed))) for x in range(0, w + 1, 8)]
        ImageDraw.Draw(img).polygon([(0, h), *line, (w, h)], fill=sand)
        ImageDraw.Draw(img).line(line, fill=mix(sand, (255, 255, 255), 0.7), width=6)
    grain = Image.frombytes("L", size, rnd.randbytes(w * h)).point(lambda v: 123 + v // 24).convert("RGB")
    return ImageChops.overlay(img, grain)


def save(img, path, megabytes=0.0):
    """As a JPEG, with empty bytes behind it up to the size a camera's file has."""
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path, quality=88)
    if megabytes:
        os.truncate(path, round(megabytes * 1_000_000))


def page(title, lines, size=(595, 842), accent=(40, 90, 160)):
    """A sheet of paper, for the PDF files."""
    img = Image.new("RGB", (size[0] * 2, size[1] * 2), "white")
    d = ImageDraw.Draw(img)
    d.rectangle((0, 0, img.width, 150), fill=accent)
    d.text((80, 45), title, font=ImageFont.truetype(FONT.format("Bold"), 52), fill="white")
    for i, line in enumerate(lines):
        d.text((80, 230 + i * 62), line, font=ImageFont.truetype(FONT.format("Regular"), 34), fill=(50, 50, 50))
    return img


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data.encode() if isinstance(data, str) else data)


def office(path, member, kind):
    path.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(path, "w", zipfile.ZIP_STORED) as z:
        z.writestr("[Content_Types].xml", '<?xml version="1.0"?><Types xmlns='
                   '"http://schemas.openxmlformats.org/package/2006/content-types"/>')
        z.writestr(member, f"<{kind}/>")
        z.writestr("docProps/thumbnail.bin", bytes(18000 + len(path.name) * 700))


BLUE, PALE = (70, 130, 200), (205, 228, 244)
PHOTOS = {
    "Above the clouds": dict(sky=[(60, 110, 180), (190, 215, 235)], land=[(200, 215, 230), (90, 115, 150)], cloud=(255, 255, 255), layers=5),
    "Autumn hills": dict(sky=[(120, 170, 215), (245, 225, 190)], land=[(215, 170, 110), (150, 70, 30)], sun=(0.75, 0.22, 0.04, (255, 235, 190)), trees=14),
    "Blue hour": dict(sky=[(20, 35, 85), (110, 120, 180), (240, 170, 140)], land=[(70, 80, 130), (15, 22, 50)], water=(25, 40, 85), layers=3),
    "Campsite at night": dict(sky=[(8, 10, 35), (30, 45, 95), (80, 80, 130)], land=[(35, 45, 85), (6, 10, 20)], stars=380, trees=16),
    "Dunes": dict(sky=[(95, 160, 215), (245, 230, 200)], land=[(240, 205, 150), (195, 125, 65)], sun=(0.2, 0.18, 0.045, (255, 245, 215)), layers=4),
    "Forest path": dict(sky=[(190, 215, 215), (230, 238, 225)], land=[(150, 185, 170), (25, 65, 45)], trees=34, layers=5),
    "Lake at sunrise": dict(sky=[(75, 95, 160), (240, 150, 120), (255, 215, 150)], land=[(150, 105, 135), (50, 40, 75)], sun=(0.62, 0.36, 0.04, (255, 225, 160)), water=(80, 70, 115), trees=8),
    "Mountain lake": dict(sky=[BLUE, PALE], land=[(150, 175, 205), (30, 80, 65)], cloud=(255, 255, 255), water=(30, 95, 120), trees=14),
    "Quiet beach": dict(sky=[(55, 145, 210), (200, 235, 245)], land=[(130, 175, 195), (70, 125, 135)], cloud=(255, 255, 255), water=(20, 130, 150), layers=2, sand=(238, 215, 170)),
    "Snowy peaks": dict(sky=[(40, 95, 170), (180, 210, 235)], land=[(235, 242, 250), (130, 160, 195)], cloud=(255, 255, 255), layers=4),
    "Sunset": dict(sky=[(70, 40, 100), (225, 85, 75), (255, 190, 90)], land=[(150, 65, 85), (35, 15, 40)], sun=(0.4, 0.4, 0.06, (255, 220, 130)), water=(110, 45, 75), layers=3),
    "Valley in spring": dict(sky=[BLUE, (225, 238, 240)], land=[(165, 200, 190), (75, 140, 50)], cloud=(255, 255, 255), trees=10),
}


# More photos of the same places: the name, the scene it is, and its own changes.
MORE = {
    "Boat ride": ("Quiet beach", dict(sand=None, layers=3)),
    "Cliffs": ("Autumn hills", dict(land=[(190, 180, 170), (95, 80, 75)], trees=0, water=(45, 90, 110))),
    "Evening swim": ("Sunset", dict(sun=(0.7, 0.42, 0.05, (255, 210, 120)), sky=[(60, 60, 130), (235, 130, 110), (255, 205, 130)])),
    "First light": ("Snowy peaks", dict(sky=[(90, 100, 170), (250, 200, 185)], land=[(245, 205, 200), (120, 110, 160)])),
    "Fog in the valley": ("Forest path", dict(sky=[(225, 230, 232), (240, 240, 236)], land=[(205, 215, 215), (85, 110, 110)], trees=18)),
    "High pass": ("Above the clouds", dict(land=[(165, 175, 185), (80, 85, 90)], layers=4)),
    "Moonrise": ("Campsite at night", dict(sun=(0.3, 0.2, 0.035, (225, 230, 245)), stars=160, water=(15, 22, 55))),
    "River bend": ("Mountain lake", dict(land=[(140, 180, 150), (60, 120, 50)], water=(50, 120, 130), trees=22)),
    "Wheat fields": ("Valley in spring", dict(land=[(225, 205, 130), (205, 160, 60)], trees=4)),
}


def photos():
    TRIP.mkdir(parents=True)
    for i, (name, how) in enumerate(PHOTOS.items()):
        save(photo(i + 3, **how), TRIP / f"{name}.jpg", 1.9 + i * 7 % 12 * 0.17)
    for i, (name, (scene, changes)) in enumerate(MORE.items()):
        save(photo(20 + i, **PHOTOS[scene] | changes), TRIP / f"{name}.jpg", 2.0 + i * 5 % 9 * 0.2)
    for folder, names in {"Day 1 - Harbour": ["Quiet beach", "Blue hour"], "Day 2 - Mountains": ["Snowy peaks", "Mountain lake"]}.items():
        for i, name in enumerate(names):
            save(photo(40 + i, **PHOTOS[name]), TRIP / folder / f"{name} {i + 1}.jpg", 2.4)


def film(path, seconds=8, padding=120):
    """A slow pan over one photo, padded to the size a real film has."""
    still = path.with_suffix(".still.png")
    photo(77, size=(1800, 1000), **PHOTOS["Mountain lake"]).save(still)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-loop", "1", "-t", str(seconds), "-i", still, "-vf",
                    "crop=1280:720:x='(iw-1280)*t/8':y=140,format=yuv420p", "-r", "25", "-c:v", "mpeg4", "-q:v", "5",
                    "-movflags", "+faststart", path], check=True)
    still.unlink()
    with path.open("ab") as f:  # an empty "free" box: players skip it
        size = padding * 1024 * 1024
        f.write(size.to_bytes(4, "big") + b"free" + os.urandom(1024 * 1024) * padding)
        f.truncate(f.tell() - 8)


def papers():
    page("Cabin booking", ["Three nights, two rooms", "", "Arrival: Friday, from 3 pm", "Departure: Monday, until 11 am", "",
                           "Bring your own towels.", "The key is in the box by the door."]).save(TRIP / "Cabin booking.pdf", resolution=144)
    page("Route", ["1  Harbour and old town", "2  Coast road to the lake", "3  Up to the mountain hut", "4  Back through the forest"],
         accent=(45, 120, 80)).save(TRIP / "Maps and tickets.tmp.pdf", resolution=144)
    page("Bus times", [f"{h:02d}:15   Harbour - Lake - Mountain hut" for h in range(7, 20)],
         accent=(170, 70, 50)).save(TRIP / "Bus times.pdf", resolution=144)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "sine=frequency=330:duration=90", "-b:a", "192k",
                    TRIP / "Campfire song.mp3"], check=True)
    with zipfile.ZipFile(TRIP / "Hiking maps.zip", "w") as z:
        z.writestr("North.txt", "north " * 90000)
    office(TRIP / "Postcard addresses.docx", "word/document.xml", "document")
    (TRIP / "Maps and tickets").mkdir()
    (TRIP / "Maps and tickets.tmp.pdf").rename(TRIP / "Maps and tickets/Route.pdf")
    office(TRIP / "Travel diary.docx", "word/document.xml", "document")
    office(TRIP / "Trip budget.xlsx", "xl/workbook.xml", "workbook")
    write(TRIP / "Packing list.txt", "Tent\nSleeping bags\nRain jackets\nCamera and charger\nMap\nCoffee\n")


def the_rest():
    for folder in ("Birthday party", "Garden", "Winter walk"):
        save(photo(len(folder), **PHOTOS["Autumn hills"]), TRIP.parent / folder / "One.jpg")
    for name in ("Documents/Letters", "Documents/Taxes", "Films", "Music"):
        (HOME / "server" / name).mkdir(parents=True)
    write(HOME / "server/Documents/Recipes.md", "# Pancakes\n\nFlour, milk, eggs.\n")
    for i, name in enumerate(PHOTOS):
        save(photo(100 + i, **PHOTOS[name]), ARCHIVE / str(2023 + i % 3) / f"{name}.jpg")
    for i, name in enumerate(("Sunset", "Forest path", "Dunes", "Snowy peaks", "Lake at sunrise")):
        save(photo(200 + i, **PHOTOS[name]), ARCHIVE / f"Best of {2021 + i}.jpg", 2.2 + i * 0.3)
    for i, name in enumerate(("Valley in spring", "Quiet beach")):
        save(photo(300 + i, **PHOTOS[name]), ARCHIVE / "2026" / ("Spring walk.jpg", "First swim.jpg")[i], 2.6)
    office(ARCHIVE / "List of albums.xlsx", "xl/workbook.xml", "workbook")
    (HOME / "archive/documents").mkdir()
    write(HOME / "archive/documents/Read me.txt", "Papers, by year.\n")


def set_dates():
    noon = 1783684800  # 2026-07-10 12:00 UTC
    # Deepest first: a new file changes the time of its folder.
    for i, path in enumerate(sorted(HOME.rglob("*"), key=lambda p: (-len(p.parts), str(p)))):
        when = noon + i % 9 * 86400 + i * 1740 % 28800
        os.utime(path, (when, when))


for name in ("Desktop", "Documents", "Downloads", "Music", "Pictures", "Videos"):
    (HOME / "home" / name).mkdir(parents=True)
photos()
film(TRIP / "Drone flight.mp4")
papers()
the_rest()
set_dates()
