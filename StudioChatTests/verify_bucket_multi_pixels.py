"""Inspect independently rasterized, round-tripped Animuse SVG files."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import subprocess
import sys
from PIL import Image


PICKED = (166, 50, 206, 255)
LEFT_PICKED = (0, 157, 124, 255)


def load(folder, name):
    svg = folder / (name + ".svg")
    png = svg.with_suffix(".png")
    subprocess.run(
        ["inkscape", str(svg), "--export-type=png", "--export-filename=" + str(png)],
        check=True,
        capture_output=True,
    )
    image = Image.open(png).convert("RGBA")
    assert image.size == (300, 136), (name, image.size)
    return image


def sample_frame(folder, frame):
    image = load(folder, "F" + str(frame))
    if frame < 12:
        left, right = -frame * 0.5, frame * 16 / 12
    elif frame < 24:
        left, right = -6 + (frame - 12) * 100 / 12, 16 + (frame - 12) * 67 / 12
    elif frame < 48:
        left, right = 94, 83
    else:
        left, right = 35, 42
    active = not 36 <= frame < 48
    count = 0
    for i in range(-16, 17, 4):
        for y in range(46, 81, 4):
            lxy = (round(48 + left) + i, y)
            rxy = (round(148 + right) + i, y)
            lp, rp = image.getpixel(lxy), image.getpixel(rxy)
            assert lp[3] == 0, (frame, lxy, lp)
            assert (rp == PICKED if active else rp[3] == 0), (frame, rxy, rp)
            count += 2
    if 24 <= frame < 36:
        # Original right-hand tap now falls in the moving, unpainted left loop.
        assert image.getpixel((148, 60))[3] == 0, frame
        count += 1
    return count


if __name__ == "__main__":
    folder = Path(sys.argv[1])
    with ThreadPoolExecutor(max_workers=4) as workers:
        n = sum(workers.map(lambda f: sample_frame(folder, f), range(60)))
    left = load(folder, "L")
    for i in range(-16, 17, 4):
        for y in range(46, 81, 4):
            assert left.getpixel((48 + i, y)) == LEFT_PICKED
            assert left.getpixel((148 + i, y))[3] == 0
            n += 2
    print("PASS:", n, "independently decoded RGBA probes across 61 Animuse SVGs")
