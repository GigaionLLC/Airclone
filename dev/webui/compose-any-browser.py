"""Frame fresh desktop and phone Web UI pictures for the README.

Usage: python compose-any-browser.py CAPTURES OUT
CAPTURES contains light/ and dark/, with webui-desktop.png and webui-phone.png
in each. Requires Pillow.
"""

import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ADDRESS = "192.168.1.50:5799"
COLORS = {
    "light": ("#e9ecf1", "#ffffff", "#323b48", "#9ba4b1", "#1d2129"),
    "dark": ("#2b2f37", "#1c1f25", "#e0e4eb", "#737b87", "#5a606c"),
}


def screenshot(path, width):
    with Image.open(path) as image:
        height = round(image.height * width / image.width)
        return image.convert("RGB").resize((width, height), Image.Resampling.LANCZOS)


def rounded(image, radius):
    width, height = image.size
    scale = 4
    mask = Image.new("L", (width * scale, height * scale))
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, mask.width - 1, mask.height - 1), radius * scale, fill=255,
    )
    image.putalpha(mask.resize((width, height), Image.Resampling.LANCZOS))
    return image


def address_field(draw, bounds, field, ink, centered=False):
    left, top, right, bottom = bounds
    draw.rounded_rectangle(bounds, radius=(bottom - top) // 2, fill=field)
    draw.text(
        ((left + right) // 2 if centered else left + 17, (top + bottom) // 2),
        ADDRESS if centered else f"https://{ADDRESS}",
        anchor="mm" if centered else "lm", fill=ink,
        font=ImageFont.load_default(size=20 if centered else 23),
    )


def browser_frame(picture, colors):
    bar, field, ink, muted, _ = colors
    header = 66
    width = picture.width
    browser = Image.new("RGBA", (width, header + picture.height), bar)
    browser.paste(picture, (0, header))
    draw = ImageDraw.Draw(browser)
    address_field(draw, (144, 12, width - 22, 54), field, ink)
    y = 33
    for x, direction, color in ((31, -1, ink), (73, 1, muted)):
        tip = x + direction * 8
        draw.line((x - 8, y, x + 8, y), fill=color, width=3)
        draw.line((tip - direction * 7, y - 7, tip, y,
                   tip - direction * 7, y + 7), fill=color, width=3)
    draw.arc((105, y - 9, 123, y + 9), -40, 275, fill=ink, width=3)
    draw.polygon(((123, y - 8), (123, y), (115, y - 1)), fill=ink)
    return rounded(browser, radius=15)


def phone_frame(picture, colors):
    bar, field, ink, _, rim = colors
    bezel = 13
    radius = 49
    header = 57
    width = picture.width
    screen = Image.new("RGBA", (width, header + picture.height), bar)
    screen.paste(picture, (0, header))
    address_field(ImageDraw.Draw(screen), (24, 12, width - 25, 48), field, ink, centered=True)
    phone = Image.new("RGBA", (screen.width + 2 * bezel, screen.height + 2 * bezel), rim)
    phone.alpha_composite(rounded(screen, radius - bezel), (bezel, bezel))
    return rounded(phone, radius)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("captures", type=Path)
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)

    for theme, colors in COLORS.items():
        source = args.captures / theme
        browser = browser_frame(screenshot(source / "webui-desktop.png", 1795), colors)
        phone = phone_frame(screenshot(source / "webui-phone.png", 418), colors)
        canvas = Image.new("RGBA", (1932, 1176))
        canvas.alpha_composite(browser)
        canvas.alpha_composite(phone, (canvas.width - phone.width, 1172 - phone.height))
        canvas.save(args.out / f"any-browser-{theme}.png", optimize=True)


if __name__ == "__main__":
    main()
