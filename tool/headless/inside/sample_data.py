"""Makes the sample home folder: files of many kinds, a big folder, odd names.

Everything is generated here, so nothing in it belongs to anyone else. Dates are
fixed, so pictures of two runs can be compared.
"""
import json
import os
import subprocess
import sys
import zipfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

HOME = Path(sys.argv[1])
REMOTES = HOME / "remotes"
BASE = 1767268800  # 2026-01-01 12:00 UTC
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
SCENES = [
    ("Harbour", (250, 190, 120), (40, 70, 110)),
    ("Forest", (190, 220, 190), (30, 80, 50)),
    ("Desert", (250, 220, 170), (180, 100, 50)),
    ("Night", (30, 30, 70), (10, 10, 25)),
    ("Meadow", (150, 200, 250), (90, 160, 70)),
    ("Glacier", (220, 235, 250), (110, 150, 190)),
]


def write(path, data=b""):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data.encode() if isinstance(data, str) else data)


def picture(index, size=(640, 427)):
    """A small landscape with its name on it, so thumbnails can be told apart."""
    name, sky, land = SCENES[index % len(SCENES)]
    w, h = size
    img = Image.new("RGB", size, sky)
    d = ImageDraw.Draw(img)
    r = h // 8
    x = w * (index * 37 % 80 + 10) // 100
    d.ellipse((x - r, h // 4 - r, x + r, h // 4 + r), fill=(255, 240, 200))
    ridge = [(i * w // 8, h * (55 + (i * 7 + index * 5) % 20) // 100) for i in range(9)]
    d.polygon([(0, h), *ridge, (w, h)], fill=land)
    font = ImageFont.truetype(FONT, h // 9)
    d.text((w // 20, h * 4 // 5), f"{name} {index + 1}", font=font, fill="white")
    return img


def images(folder):
    folder.mkdir(parents=True, exist_ok=True)
    for i in range(12):
        size = (427, 640) if i % 4 == 3 else (640, 427)
        picture(i, size).save(folder / f"IMG_{1001 + i}.jpg", quality=85)
    for i, ext in enumerate(["png", "webp", "bmp", "tiff", "gif", "ico"]):
        size = (256, 256) if ext == "ico" else (480, 320)
        picture(i, size).save(folder / f"Picture as {ext.upper()}.{ext}")
    frames = [picture(i, (240, 160)) for i in range(4)]
    frames[0].save(folder / "Animated.gif", save_all=True, append_images=frames[1:], duration=400, loop=0)
    write(folder / "Drawing.svg", '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
          '<rect width="100" height="100" fill="#fc6"/><circle cx="50" cy="50" r="30" fill="#36c"/></svg>')
    write(folder / "Broken photo.jpg", b"\xff\xd8\xff\xe0 this is not a real picture")


def office(path, member, kind):
    """The smallest package of that type: enough for an icon and an archive view."""
    path.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", '<?xml version="1.0"?><Types xmlns='
                   '"http://schemas.openxmlformats.org/package/2006/content-types"/>')
        z.writestr(member, f"<{kind}/>")


def documents(folder):
    write(folder / "Read me.txt", "Sample data of the headless lab.\n" * 20)
    write(folder / "Notes.md", "# Notes\n\nA list:\n\n- one\n- two\n\n**Bold** and `code`.\n")
    write(folder / "Prices.csv", "item,price\n" + "".join(f"Item {i},{i * 3}.50\n" for i in range(1, 60)))
    write(folder / "settings.json", json.dumps({"name": "sample", "list": [1, 2, 3]}, indent=2))
    write(folder / "page.html", "<!doctype html><title>Sample</title><h1>Sample</h1>")
    write(folder / "script.py", "print('hello')\n")
    write(folder / "main.dart", "void main() => print('hello');\n")
    write(folder / "setup.exe", b"MZ" + bytes(4096))
    write(folder / "server.log", "".join(f"2026-01-01 12:{i:02d}:00 INFO line {i}\n" for i in range(60)))
    write(folder / "Empty file.txt")
    write(folder / "No extension", "text\n")
    office(folder / "Letter.docx", "word/document.xml", "document")
    office(folder / "Budget 2026.xlsx", "xl/workbook.xml", "workbook")
    office(folder / "Slides.pptx", "ppt/presentation.xml", "presentation")
    pages = [picture(i, (595, 842)) for i in range(3)]
    pages[0].save(folder / "Brochure.pdf", save_all=True, append_images=pages[1:])
    with zipfile.ZipFile(folder / "Archive.zip", "w", zipfile.ZIP_DEFLATED) as z:
        for name in ("Read me.txt", "Notes.md", "Prices.csv"):
            z.write(folder / name, name)
    for i in range(1, 7):
        write(folder / f"Report {i}.txt", f"Report {i}\n" * (i * 40))
    write(folder / "Projects/Alpha/Plan.md", "# Alpha\n")
    write(folder / "Projects/Alpha/Drafts/Old/Deep file.txt", "deep\n")
    write(folder / "Projects/Beta/Plan.md", "# Beta\n")
    (folder / "Empty folder").mkdir()


def media(folder):
    folder.mkdir(parents=True, exist_ok=True)
    tone = ["-f", "lavfi", "-i", "sine=frequency=440:duration=5"]
    video = ["-f", "lavfi", "-i", "testsrc2=size=320x180:rate=15:duration=5"]
    for args in (
        [*tone, "Tone.mp3"], [*tone, "Tone.wav"], [*tone, "Tone.flac"],
        [*video, *tone, "-pix_fmt", "yuv420p", "Clip.mp4"], [*video, "-pix_fmt", "yuv420p", "Clip.mkv"],
    ):
        subprocess.run(["ffmpeg", "-v", "error", "-y", *args], cwd=folder, check=True)


def odd_names(folder):
    names = [
        "A very long name that goes on and on " + "and on " * 27 + ".txt",
        "No-spaces-" + "x" * 180 + ".txt",
        "Café Zoë naïve.txt", "Cafe\u0301 (combining).txt", "日本語のファイル名.txt", "中文文件.txt",
        "Русский файл.txt", "مرحبا بالعالم.txt", "שלום.txt", "Emoji 🎉👩‍👩‍👧 party.txt",
        " leading space.txt", "trailing space ", "two  spaces.txt", "trailing dot.",
        "100% #1 & more + plus.txt", "it's \"quoted\".txt", "semi;colon, comma.txt", "a:b*c?d|e<f>.txt",
        "back\\slash.txt", "[brackets] {braces}.txt", "README", "readme", "ReadMe", ".hidden",
        "archive.tar.gz", "UPPER.TXT", "CON.txt", "-dash.txt", "$HOME.txt", "File 2.txt", "File 10.txt", "File 1.txt",
    ]
    for name in names:
        write(folder / name, name + "\n")
    write(folder / "Folder with a name that is much longer than any column will ever be wide/x.txt", "x\n")


def set_dates():
    paths = sorted(HOME.rglob("*"), key=lambda p: (-len(p.parts), str(p)))
    for i, path in enumerate(paths):
        when = BASE - (i % 400) * 86400 // 3
        os.utime(path, (when, when))


work = REMOTES / "work"
documents(work / "Documents")
images(work / "Pictures")
media(work / "Media")
odd_names(work / "Odd names")
for i in range(5000):
    write(work / "Many files" / f"Item {i + 1:04d}.txt", f"{i + 1}\n")
write(work / "Big file.bin", bytes(range(256)) * 4096 * 24)  # 24 MB

backup = REMOTES / "backup"
write(backup / "Documents/Report 2.txt", "An older report 2, already in the backup.\n")
write(backup / "Older/Report 2025.txt", "2025\n")
images(REMOTES / "photos/Holiday")
documents(REMOTES / "slow")
documents(REMOTES / "readonly")

write(HOME / "Documents/Local note.txt", "On this computer.\n")
write(HOME / "Downloads/Download.zip", (work / "Documents/Archive.zip").read_bytes())
picture(2).save((HOME / "Pictures").mkdir() or HOME / "Pictures/Local picture.png")
for name in ("Desktop", "Music", "Videos"):
    (HOME / name).mkdir()
set_dates()
