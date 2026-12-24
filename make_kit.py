"""Builds cloud-a, cloud-b and times.tsv again: make_kit.py FOLDER_WITH_THE_SIX_SOURCE_PHOTOS

The six CC0 photos are named in PROVENANCE.md. All other content is invented
here. Needs Pillow, reportlab and ffmpeg.
"""
import os
import random
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path
from xml.sax.saxutils import escape

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter
from reportlab import rl_config
from reportlab.lib.colors import HexColor
from reportlab.lib.pagesizes import A4
from reportlab.pdfgen import canvas

rl_config.invariant = 1
KIT = Path(__file__).resolve().parent
A, B = KIT / "cloud-a", KIT / "cloud-b"
TIMES = {}

# name: source photo, crop, brightness, colour, date
PHOTOS = {
    "Pink flower": (3, None, 1, 1, "2026-06-14 10:21"),
    "Flower close up": (3, (800, 440, 1800, 1440), 1.05, 1.05, "2026-06-14 10:24"),
    "Silver leaves": (3, (1570, 330, 2370, 1400), .97, 1, "2026-06-14 10:32"),
    "Harbour at noon": (5, None, 1, 1, "2026-07-10 12:04"),
    "Sailing boats": (5, (1350, 250, 2250, 1450), 1.08, 1, "2026-07-10 12:11"),
    "At the pier": (5, (350, 900, 1550, 1575), 1.12, 1, "2026-07-10 12:26"),
    "Clouds over the harbour": (5, (500, 150, 2000, 1150), 1.08, 1, "2026-07-10 13:02"),
    "Morning sky": (0, (0, 60, 1500, 904), 1.06, 1, "2026-07-12 06:02"),
    "Sunrise over the bay": (0, None, 1, 1, "2026-07-12 06:09"),
    "Sun on the water": (0, (850, 350, 1750, 1550), 1.12, 1.05, "2026-07-12 06:14"),
    "Dark cliffs": (0, (1150, 480, 2400, 1313), 1.25, 1, "2026-07-12 06:21"),
    "Low tide": (1, None, 1, 1, "2026-07-13 15:37"),
    "Village on the hill": (1, (1100, 100, 2400, 967), 1.05, 1.05, "2026-07-13 15:48"),
    "Rocks on the beach": (1, (1150, 830, 2400, 1663), 1, 1, "2026-07-13 16:05"),
    "Forest trail": (4, None, 1, 1, "2026-07-15 11:18"),
    "Path in the woods": (4, (700, 500, 1675, 1800), 1.06, 1, "2026-07-15 11:25"),
    "Golden grass": (4, (0, 1000, 1400, 1800), 1, 1.05, "2026-07-15 11:40"),
    "Under the trees": (4, (900, 0, 2400, 1000), 1.05, 1, "2026-07-15 11:52"),
    "Mountains at dusk": (2, None, 1, 1, "2026-08-08 20:41"),
    "Rock towers": (2, (400, 700, 1500, 1433), 1.1, 1.05, "2026-08-08 20:47"),
    "Last snow": (2, (1000, 550, 1765, 1570), 1.04, 1, "2026-08-08 20:55"),
}
# Boat names and numbers in photo 5: made unreadable.
SMUDGE = [(1144, 1274, 1214, 1298), (1308, 1302, 1342, 1328), (1758, 1372, 1808, 1410), (2370, 1242, 2400, 1264),
          (2106, 1344, 2166, 1370), (1868, 1228, 2120, 1249)]


def source(n):
    im = Image.open(Path(sys.argv[1]) / f"IMG_010{n}.jpg").convert("RGB")
    if n == 5:
        mask = Image.new("L", im.size, 0)
        for box in SMUDGE:
            ImageDraw.Draw(mask).rounded_rectangle(box, 6, fill=255)
        im = Image.composite(im.filter(ImageFilter.GaussianBlur(7)), im, mask.filter(ImageFilter.GaussianBlur(2)))
    return im


def photo(name, path):
    n, box, light, colour, when = PHOTOS[name]
    im = source(n)
    if box:
        assert box[2] <= im.width and box[3] <= im.height, name
        im = im.crop(box)
    assert max(im.size) >= 1000, name
    im = ImageEnhance.Color(ImageEnhance.Brightness(im).enhance(light)).enhance(colour)
    clean = Image.new("RGB", im.size)  # nothing but the pixels
    clean.paste(im)
    path.parent.mkdir(parents=True, exist_ok=True)
    clean.save(path, quality=82, optimize=True)
    TIMES[path] = when


def put(path, data, when):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data.encode() if isinstance(data, str) else data)
    TIMES[path] = when


def pdf(path, title, rows, when, accent="#1f6fbf"):
    path.parent.mkdir(parents=True, exist_ok=True)
    c = canvas.Canvas(str(path), pagesize=A4)
    c.setTitle(title), c.setAuthor(""), c.setCreator(""), c.setProducer("")
    w, h = A4
    c.setFillColor(HexColor(accent)), c.rect(0, h - 110, w, 110, stroke=0, fill=1)
    c.setFillColor(HexColor("#ffffff")), c.setFont("Helvetica-Bold", 30), c.drawString(50, h - 68, title)
    y = h - 165
    for row in rows:
        c.setFillColor(HexColor("#222222"))
        if isinstance(row, tuple):
            c.setFont("Helvetica-Bold", 14), c.drawString(50, y, row[0])
            c.setFont("Helvetica", 14), c.drawString(210, y, row[1])
            c.setStrokeColor(HexColor("#dddddd")), c.line(50, y - 10, w - 50, y - 10)
        else:
            c.setFont("Helvetica", 14), c.drawString(50, y, row)
        y -= 32
    c.save()
    TIMES[path] = when


X = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
NS = "http://schemas.openxmlformats.org/"
REL = NS + "officeDocument/2006/relationships"


def office(path, main, kind, parts, when, more=()):
    """The smallest file that Office and LibreOffice open."""
    path.parent.mkdir(parents=True, exist_ok=True)
    types = "".join(f'<Override PartName="/{p}" ContentType="application/vnd.openxmlformats-officedocument.{t}+xml"/>'
                    for p, t in [(main, kind), *more])
    files = {
        "[Content_Types].xml": f'{X}<Types xmlns="{NS}package/2006/content-types"><Default Extension="rels" ContentType="'
        f'application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>{types}</Types>',
        "_rels/.rels": f'{X}<Relationships xmlns="{NS}package/2006/relationships"><Relationship Id="rId1" '
        f'Type="{REL}/officeDocument" Target="{main}"/></Relationships>', **parts}
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        for name, text in files.items():
            z.writestr(zipfile.ZipInfo(name, (2026, 7, 1, 9, 0, 0)), text)
    TIMES[path] = when


def docx(path, title, paras, when):
    def p(text, size, bold=""):
        return (f'<w:p><w:pPr><w:spacing w:after="160"/></w:pPr><w:r><w:rPr>{bold}<w:sz w:val="{size}"/></w:rPr>'
                f'<w:t xml:space="preserve">{escape(text)}</w:t></w:r></w:p>')
    body = p(title, 40, "<w:b/>") + "".join(p(t, 24) for t in paras)
    office(path, "word/document.xml", "wordprocessingml.document.main", {
        "word/document.xml": f'{X}<w:document xmlns:w="{NS}wordprocessingml/2006/main"><w:body>{body}</w:body></w:document>',
        "word/_rels/document.xml.rels": f'{X}<Relationships xmlns="{NS}package/2006/relationships"/>'}, when)


def xlsx(path, sheet, rows, when):
    def cell(r, c, v):
        at = f"{chr(65 + c)}{r}"
        return (f'<c r="{at}"><v>{v}</v></c>' if isinstance(v, (int, float)) else
                f'<c r="{at}" t="inlineStr"><is><t>{escape(v)}</t></is></c>')
    data = "".join(f'<row r="{r}">{"".join(cell(r, c, v) for c, v in enumerate(row))}</row>' for r, row in enumerate(rows, 1))
    main = NS + "spreadsheetml/2006/main"
    office(path, "xl/workbook.xml", "spreadsheetml.sheet.main", {
        "xl/workbook.xml": f'{X}<workbook xmlns="{main}" xmlns:r="{REL}"><sheets><sheet name="{sheet}" sheetId="1" r:id="rId1"/></sheets></workbook>',
        "xl/_rels/workbook.xml.rels": f'{X}<Relationships xmlns="{NS}package/2006/relationships"><Relationship Id="rId1" '
        f'Type="{REL}/worksheet" Target="worksheets/sheet1.xml"/></Relationships>',
        "xl/worksheets/sheet1.xml": f'{X}<worksheet xmlns="{main}"><cols><col min="1" max="1" width="28" customWidth="1"/></cols>'
        f'<sheetData>{data}</sheetData></worksheet>'}, when, [("xl/worksheets/sheet1.xml", "spreadsheetml.worksheet")])


def pack(path, files, when):
    path.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(path, "w") as z:
        for name, data in files.items():
            z.writestr(zipfile.ZipInfo(name, (2026, 7, 1, 9, 0, 0)), data)
    TIMES[path] = when


def noise(seed, size):
    return random.Random(seed).randbytes(size)


def tone(path, seconds, notes, when):
    path.parent.mkdir(parents=True, exist_ok=True)
    wave = "+".join(f"0.09*sin(2*PI*{f}*t)" for f in notes)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", f"aevalsrc='{wave}':d={seconds}:s=44100",
                    "-af", f"afade=t=in:d=2,afade=t=out:st={seconds - 3}:d=3", "-b:a", "128k", "-fflags", "+bitexact",
                    "-map_metadata", "-1", str(path)], check=True)
    TIMES[path] = when


def home_server():
    trip = A / "Photos/Summer trip"
    for name, (*_, when) in PHOTOS.items():
        if when[:7] == "2026-07":
            photo(name, trip / f"{name}.jpg")
        elif when[:7] == "2026-06":
            photo(name, A / "Photos/Garden" / f"{name}.jpg")
        else:
            photo(name, A / "Photos/Mountain weekend" / f"{name}.jpg")
    pdf(trip / "Maps and tickets/Ferry timetable.pdf", "Ferry timetable",
        [("Harbour", "09:15   11:45   14:15   17:00"), ("Old lighthouse", "09:50   12:20   14:50   17:35"),
         ("Sandy bay", "10:20   12:50   15:20   18:05"), "", "Bicycles travel free of charge."], "2026-07-08 18:30", "#0f7a8a")
    pdf(trip / "Maps and tickets/Route.pdf", "Route", [("Day 1", "Harbour and old town"), ("Day 3", "Along the cliffs"),
        ("Day 4", "Beach and village"), ("Day 6", "Forest trail")], "2026-07-08 18:42", "#2d7a50")
    put(trip / "Postcards/Addresses.txt", "Grandma\nThe neighbours\nThe book club\n", "2026-07-14 19:05")
    pdf(trip / "Cabin booking.pdf", "Cabin booking", [("Arrival", "Friday, 10 July, from 3 pm"), ("Departure", "Friday, 17 July, until 11 am"),
        ("Rooms", "Two, with a view of the bay"), "", "The key is in the box by the door.", "Please bring your own towels."], "2026-06-22 09:14")
    docx(trip / "Travel diary.docx", "Travel diary", ["Friday. We reached the harbour at noon. Not a breath of wind, and all the boats at home.",
         "Sunday. Up before six to see the sun rise over the bay. Worth every yawn.",
         "Monday. Low tide. We walked all the way to the rocks and back with dry feet.",
         "Wednesday. The forest trail is longer than the map says. Golden grass everywhere."], "2026-07-16 21:20")
    xlsx(trip / "Trip budget.xlsx", "Budget", [["What", "Planned", "Spent"], ["Cabin", 640, 640], ["Ferry", 48, 52],
         ["Food", 300, 281], ["Bicycles", 60, 45], ["Postcards", 12, 15]], "2026-07-17 18:02")
    put(trip / "Packing list.txt", "Rain jackets\nWalking shoes\nCamera and charger\nMap of the coast\nCoffee\nCards for rainy evenings\n", "2026-07-07 20:15")
    tone(trip / "Campfire song.mp3", 24, (196, 246.94, 293.66, 392), "2026-07-15 22:10")

    docs = A / "Documents"
    pdf(docs / "House/Heating manual.pdf", "Heating manual", [("Summer", "Hot water only"), ("Winter", "20 degrees by day, 17 at night"),
        ("Service", "Once a year, in September")], "2026-06-03 17:12", "#a3541d")
    xlsx(docs / "House/Meter readings.xlsx", "Readings", [["Month", "Water", "Power"], ["June", 412, 8120], ["July", 419, 8291], ["August", 431, 8477]], "2026-08-31 08:05")
    docx(docs / "Letters/To the book club.docx", "Next meeting", ["Dear readers,", "we meet on the first Tuesday in September, at seven, in the library.", "Bring a book that made you laugh."], "2026-08-24 19:33")
    docx(docs / "Letters/Thank you.docx", "Thank you", ["Thank you for looking after the garden while we were away. The tomatoes have never looked better."], "2026-07-19 10:48")
    put(docs / "Recipes/Pancakes.md", "# Pancakes\n\n- 250 g flour\n- 500 ml milk\n- 3 eggs\n- a pinch of salt\n\nLet it rest for 20 minutes.\n", "2026-06-28 09:40")
    put(docs / "Recipes/Tomato soup.md", "# Tomato soup\n\n- 1 kg ripe tomatoes\n- 2 onions\n- basil\n\nCook slowly, blend, enjoy.\n", "2026-08-16 17:25")
    pdf(docs / "Library card.pdf", "Library card", [("Reader", "Sample Reader"), ("Valid until", "December 2027")], "2026-06-09 15:00", "#6a3d9a")
    xlsx(docs / "Household budget.xlsx", "2026", [["Month", "Income", "Expenses"], ["June", 3200, 2710], ["July", 3200, 3055], ["August", 3200, 2640]], "2026-08-30 20:11")
    put(docs / "Shopping list.txt", "Bread\nOlive oil\nLemons\nLight bulbs\nBird seed\n", "2026-08-29 08:52")

    shed = A / "Projects/Garden shed"
    pdf(shed / "Floor plan.pdf", "Garden shed", [("Size", "3.0 m x 2.4 m"), ("Door", "0.9 m, facing south"), ("Window", "1.0 m x 0.6 m"), ("Roof", "Green, with sedum")], "2026-06-18 21:07", "#2d7a50")
    xlsx(shed / "Material.xlsx", "Material", [["Item", "Pieces", "Price"], ["Beams", 14, 168], ["Boards", 62, 310], ["Window", 1, 85], ["Screws", 400, 24]], "2026-06-20 11:30")
    put(shed / "Next steps.md", "# Next steps\n\n1. Paint the door\n2. Plant the roof\n3. Shelves for the tools\n", "2026-08-02 14:44")
    club = A / "Projects/Book club"
    docx(club / "Reading list.docx", "Reading list", ["September: something funny", "October: something old", "November: something about the sea"], "2026-08-20 18:18")
    put(club / "Notes.txt", "Room is booked until December.\nAsk about more chairs.\n", "2026-08-21 09:09")

    for i, day in enumerate(("2026-07-01", "2026-08-01", "2026-08-31")):
        pack(A / f"Backups/Laptop {day}.zip", {"Documents.bak": noise(i, 380_000 + i * 45_000), "Settings.bak": noise(9 + i, 21_000)}, f"{day} 02:0{i + 3}")
    tone(A / "Music/Evening by the lake.mp3", 20, (174.61, 220, 261.63, 349.23), "2026-08-09 21:30")
    tone(A / "Music/Rain on the roof.mp3", 16, (146.83, 220, 293.66), "2026-07-02 16:00")


def photo_archive():
    for name in PHOTOS:
        photo(name, B / "Best of summer" / f"{name}.jpg")
    for name in ("At the pier", "Clouds over the harbour", "Morning sky", "Sun on the water"):
        photo(name, B / "Summer trip" / f"{name}.jpg")
    pdf(B / "Prints/Order form.pdf", "Print order", [("Sunrise over the bay", "30 x 20 cm, 2 copies"), ("Pink flower", "13 x 18 cm, 4 copies")], "2026-08-22 12:12")
    put(B / "Prints/Frames.txt", "Two oak frames, 30 x 20\nOne white frame, 13 x 18\n", "2026-08-22 12:20")
    pack(B / "Backups/Photos June.zip", {"Garden.bak": noise(21, 240_000)}, "2026-07-01 03:00")
    pack(B / "Backups/Photos July.zip", {"Summer trip.bak": noise(22, 610_000)}, "2026-08-01 03:00")
    xlsx(B / "List of albums.xlsx", "Albums", [["Album", "Photos"], ["Garden", 3], ["Summer trip", 15], ["Mountain weekend", 3]], "2026-08-23 10:00")
    put(B / "Read me.txt", "The best photos of each year.\nThe originals are on the home server.\n", "2026-06-01 10:00")


def times():
    for top in (A, B):  # a folder is as new as the newest thing in it
        for folder in [p for p in top.rglob("*") if p.is_dir()]:
            TIMES[folder] = max(t for p, t in TIMES.items() if folder in p.parents)
    rows = sorted(TIMES.items(), key=lambda x: (-len(x[0].parts), str(x[0])))
    text = "".join(f"{t.replace('-', '').replace(' ', '').replace(':', '')}\t{p.relative_to(KIT).as_posix()}\n" for p, t in rows)
    (KIT / "times.tsv").write_bytes(text.encode())


for top in (A, B):
    shutil.rmtree(top, ignore_errors=True)
home_server()
photo_archive()
times()
