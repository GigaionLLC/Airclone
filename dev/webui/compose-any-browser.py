"""Frame fresh desktop and phone Web UI pictures for the README.

Usage: python compose-any-browser.py CAPTURES OUT
CAPTURES contains light/ and dark/, with webui-desktop.png and webui-phone.png
in each. Requires Pillow.
"""

import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont, ImageOps

ADDRESS = "https://airclone.example"
COLORS = {
    "light": ("#e7ebf1", "#ffffff", "#323b48", "#303743"),
    "dark": ("#272b33", "#191d24", "#e0e4eb", "#535c6d"),
}


def screenshot(path, size):
    with Image.open(path) as image:
        return ImageOps.contain(image.convert("RGB"), size, Image.Resampling.LANCZOS)


def frame(picture, padding, header, radius, colors, desktop):
    bar, field, ink, rim = colors
    width, height = picture.size
    width += 2 * padding
    height += header + (padding if desktop else 27)
    case = Image.new("RGBA", (width, height), rim)
    draw = ImageDraw.Draw(case)
    draw.rectangle((padding, padding, width - padding - 1, header), fill=bar)
    case.paste(picture, (padding, header))
    left = 139 if desktop else 27
    top = padding + 7
    bottom = header - 10
    draw.rounded_rectangle((left, top, width - 27, bottom), radius=16, fill=field)
    draw.text(
        (left + 17 if desktop else width // 2, (top + bottom) // 2), ADDRESS,
        anchor="lm" if desktop else "mm", fill=ink, font=ImageFont.load_default(size=21),
    )
    if desktop:
        y = (top + bottom) // 2
        for x, direction in ((33, -1), (74, 1)):
            tip = x + direction * 8
            draw.line((x - 8, y, x + 8, y), fill=ink, width=2)
            draw.line((tip - direction * 6, y - 6, tip, y,
                       tip - direction * 6, y + 6), fill=ink, width=2)
        draw.arc((103, y - 8, 119, y + 8), -40, 275, fill=ink, width=2)
        draw.polygon(((119, y - 7), (119, y), (112, y - 1)), fill=ink)
    mask = Image.new("L", case.size)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, width - 1, height - 1), radius, fill=255)
    case.putalpha(mask)
    return case


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("captures", type=Path)
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)

    for theme, colors in COLORS.items():
        source = args.captures / theme
        desktop = screenshot(source / "webui-desktop.png", (1784, 1140))
        phone = screenshot(source / "webui-phone.png", (418, 820))
        browser = frame(desktop, 2, 67, 16, colors, desktop=True)
        handset = frame(phone, 13, 70, 49, colors, desktop=False)
        canvas = Image.new("RGBA", (1932, 1176))
        canvas.alpha_composite(browser)
        canvas.alpha_composite(handset, (canvas.width - handset.width, canvas.height - handset.height))
        canvas.save(args.out / f"any-browser-{theme}.png", optimize=True)


if __name__ == "__main__":
    main()
