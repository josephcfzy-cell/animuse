"""Measure the signal's opaque centre in actual JS/HTML/SVG output.
The oracle in Checks.swift interpolates the authored goals independently,
without consulting the solver, skin or exported transform matrices.
"""
from pathlib import Path
import json
import math
import re
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Examples' / 'Cinema'))
import render


def run(root):
    page = root / 'Relay.html'
    reference = json.loads((root / 'expected.json').read_text())
    _, svg, data = render.extract(page)
    assert (data['w'], data['h'], data['n']) == (640, 360, 49)
    assert len(reference) == data['n']
    red = re.compile(bytes((0x57, 0x42, 0xff, 0xff)))  # cairo BGRA
    poses = {}
    for i, raw in render.frames(page, svg, 640, 360, 1, range(48)):
        points = [m.start() // 4 for m in red.finditer(raw) if not m.start() % 4]
        assert 250 < len(points) < 385, (i, len(points))
        poses[i] = (sum(p % 640 for p in points) / len(points) + 0.5,
                    sum(p // 640 for p in points) / len(points) + 0.5)
    assert len(poses) == 48
    errors = [math.dist(poses[i], reference[i]) for i in range(48)]
    assert max(errors) < 0.55, (errors.index(max(errors)), max(errors))
    for frame, target in [(0, (216, 150)), (12, (320, 174)), (21, (408, 110)),
                          (30, (447, 185)), (42, (447, 285)), (47, (447, 285))]:
        assert math.dist(poses[frame], target) < 0.55
    print(f'PASS RigGraph {len(poses)} JS/SVG raster frames; hand-off f12, '
          f'release f30, landing f42. Max centre error {max(errors):.3f} px.')


if __name__ == '__main__':
    run(Path(sys.argv[1]))
