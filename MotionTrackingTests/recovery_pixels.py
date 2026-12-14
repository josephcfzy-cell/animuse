#!/usr/bin/env python3
"""Independent Animuse HTML/Node/librsvg checks, not screenshots of Apple UI.

Only pass the trusted exports created by MotionTrackingTests/run.sh. No
expected coordinates are read from the project or the serialized transforms.
"""
import argparse
import hashlib
import json
from pathlib import Path
import sys
import zipfile
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render


def verify(root, name):
    html = root / (name + "-pin.html")
    _, svg, data = render.extract(html)
    assert (data["w"], data["h"], data["fps"]) == (320, 180, 24)
    checked = []
    for index, rgba in render.frames(html, svg, 320, 180, 1, list(range(48))):
        image = Image.frombytes("RGBA", (320, 180), rgba, "raw", "BGRA")
        i = index // 2
        # Compare green/magenta centroids. Gray video pixels cannot satisfy
        # either predicate. The two detours are never simultaneous.
        zones = [[], []]
        for y in range(50, 145):
            for x in range(90, 245):
                r, g, b, a = image.getpixel((x, y))
                if a > 220 and g > 210 and r < 50 and b < 125:
                    zones[0].append((x + .5, y + .5))
                if a > 220 and r > 210 and g < 50 and 75 < b < 190:
                    zones[1].append((x + .5, y + .5))
        expected = [(112+3*i, 64+i+(3 if i == 12 else 0)),
                    (160+3*i, 84+2*i-(3 if i == 5 else 0))]
        deltas = []
        for point, pixels in zip(expected, zones):
            assert len(pixels) >= 24, (name, index, point, len(pixels))
            center = [sum(c)/len(c) for c in zip(*pixels)]
            error = sum((v - u)**2 for v, u in zip(point, center)) ** .5
            assert error < .5, (name, index, point, center, error)
            deltas.append(error)
        checked.append((index, max(deltas)))
    assert [i for i, _ in checked] == list(range(48))
    archives = []
    for kind in ("Before", "follow", "pin", "stabilize"):
        path = root / (name + "-" + kind + ".animuse-pack")
        with zipfile.ZipFile(path) as z:
            assert z.testzip() is None
            project = json.loads(z.read("project.json"))
            assert len(project["assets"]) == 24
        archives.append(dict(name=path.name, sha256=hashlib.sha256(path.read_bytes()).hexdigest()))
    worst = max(e for _, e in checked)
    print(f"PASS {name} Node/librsvg: {len(checked)} frames, {2 * len(checked)} centroids, worst {worst:.6f} px; 4 packs CRC OK.")
    return dict(input=name, frames=len(checked), worst_pixels=worst, archives=archives)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("root", type=Path)
    cli.add_argument("--require-mov", action="store_true")
    opts = cli.parse_args()
    results = [verify(opts.root, "OcclusionPNG")]
    if opts.require_mov or (opts.root / "OcclusionMOV-pin.html").exists():
        results.append(verify(opts.root, "OcclusionMOV"))
    (opts.root / "TrackingPixels.json").write_text(json.dumps(results, indent=2) + "\n")
