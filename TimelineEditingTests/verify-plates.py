#!/usr/bin/env python3
"""Independent frame check for StudioChatTests/Timeline.swift fixture output.

Run on the directory produced by ANIMUSE_TIMELINE_EVIDENCE only. Inkscape and
Pillow are optional dependencies for this additional check, not for the app.
"""
import io
import json
from pathlib import Path
import subprocess
import sys

from PIL import Image


def centroid(image, color):
    coords = [
        (x + 0.5, y + 0.5)
        for y in range(image.height)
        for x in range(image.width)
        if image.getpixel((x, y)) == color
    ]
    assert len(coords) > 200, ("missing colored shape", color, len(coords))
    return [sum(col) / len(col) for col in zip(*coords)]


cases = [
    ("1-area", ["timeline_range", "timeline_loop"], 44),
    ("2-add", ["column_add"] * 3, 44),
    ("3-copy", ["column_copy"], 38),
    ("4-move", ["column_move"], 24),
    ("5-delete", ["column_delete"] * 3, 44),
    ("6-full", ["timeline_full", "timeline_loop"], 44),
]
root = Path(sys.argv[1])
plates = []
for index, (stem, tools, offset) in enumerate(cases, start=1):
    receipt = json.loads((root / (stem + ".receipt.json")).read_text())
    assert receipt["tools"] == tools and receipt["revision"] == index
    assert receipt["state"] == "committed_in_document" and not receipt["providerVerified"]
    source = root / (stem + "-frame22.svg")
    assert 'data-frame="22" data-fps="24000/1001"' in source.read_text()
    png = subprocess.check_output(["inkscape", str(source), "--export-type=png", "--export-filename=-"])
    plate = Image.open(io.BytesIO(png)).convert("RGBA")
    assert plate.size == (320, 180)
    star = centroid(plate, (244, 181, 82, 255))
    moon = centroid(plate, (93, 152, 241, 255))
    for actual, expected in zip(star + moon, [60 + offset, 72, 231 - offset, 93]):
        assert abs(actual - expected) < 0.4, (source, actual, expected)
    plates.append(plate.tobytes())
    print(f"{stem}: frame 22, gold x={star[0]:.2f}, blue x={moon[0]:.2f}")

assert plates[0] == plates[1] == plates[4] == plates[5]
assert len(set(plates)) == 3
print("PASS: 6 reviewed states; distinct copy/move plates; original restored pixel for pixel.")
