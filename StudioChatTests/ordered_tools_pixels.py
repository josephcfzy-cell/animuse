#!/usr/bin/env python3
"""Independent SVG pixel readback of the confirmed, reopened A05 outputs."""
import subprocess
import sys
from pathlib import Path

directory = Path(sys.argv[1])
width, height = 320, 180
pictures = []
for stem in ("Chat", "Panel"):
    path = directory / (stem + ".svg")
    assert path.is_file(), path
    image = subprocess.check_output([
        "ffmpeg", "-hide_banner", "-loglevel", "error", "-c:v", "librsvg", "-i", str(path),
        "-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "rgba", "-"
    ])
    assert len(image) == width * height * 4
    pixels = [image[4 * (y * width + x):4 * (y * width + x + 1)]
              for y in range(48, 121) for x in range(48, 151)]
    assert set(pixels) == {bytes((250, 117, 52, 255))}, (stem, set(pixels))
    pictures.append(image)
assert pictures[0] == pictures[1]
print("PASS A05 OUTPUT: 7,519 interior pixels per output have the requested #FA7534; all 57,600 RGBA pixels match between both reopened entry-point outputs.")
