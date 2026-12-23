"""Makes the README pictures small: save.py RUNS TO

RUNS has a folder per picture; its last numbered PNG is the one. A picture is
saved with 256 colours of its own, which keeps text sharp and halves the file, and
with a thin line around it, so that a white window ends somewhere on a white page.
"""
import subprocess
import sys
from pathlib import Path

MOST = 250_000
runs, to = map(Path, sys.argv[1:])
too_big = False
for folder in sorted(p for p in runs.iterdir() if p.is_dir()):
    shots = sorted(p for p in folder.glob("[0-9][0-9]-*.png") if "-failed" not in p.name)
    if not shots:
        continue
    file = to / f"{folder.name}.png"
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", shots[-1], "-lavfi",
                    "drawbox=color=gray@0.5:t=1,split[a][b];[a]palettegen=stats_mode=single:reserve_transparent=0[p];"
                    "[b][p]paletteuse=dither=sierra2_4a", "-compression_level", "9", "-pred", "none", "-frames:v", "1",
                    file], check=True)
    size = file.stat().st_size
    too_big |= size > MOST
    print(f"  {file.name}  {size // 1000} KB{'  TOO BIG' if size > MOST else ''}")
sys.exit(too_big)
