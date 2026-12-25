"""Make the website's home-page WebPs from the original guide screenshots."""

import argparse
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
RECIPES = {
    "style-windows": ((0, 0, 1280, 652), (1100, 560)),
    "two-folders": (None, (800, 500)),
    "any-browser": (None, (1932, 1176)),
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("subjects", nargs="*", choices=tuple(RECIPES))
    parser.add_argument("--source", type=Path, default=ROOT / "docs/screenshots")
    parser.add_argument("--out", type=Path, default=ROOT / "website/assets")
    args = parser.parse_args()

    args.out.mkdir(parents=True, exist_ok=True)
    for subject in args.subjects or RECIPES:
        crop, size = RECIPES[subject]
        for theme in ("light", "dark"):
            name = f"{subject}-{theme}"
            with Image.open(args.source / f"{name}.png") as original:
                picture = original.convert("RGBA" if "A" in original.getbands() else "RGB")
                if crop:
                    picture = picture.crop(crop)
                picture = picture.resize(size, Image.Resampling.LANCZOS)
                picture.save(args.out / f"{name}.webp", quality=84, method=6)


if __name__ == "__main__":
    main()
