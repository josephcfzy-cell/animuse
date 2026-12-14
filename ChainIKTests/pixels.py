"""Trace the exported, skinned endpoint in the real JS -> SVG raster output."""
from pathlib import Path
import json
import math
import re
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Examples' / 'Cinema'))
import render


def main(root):
    page = root / 'Five-Link.html'
    expected = json.loads((root / 'expected.json').read_text())
    _, svg, data = render.extract(page)
    assert data['n'] == len(expected) == 49
    assert data['w'] == 640 and data['h'] == 360
    # BGRA bytes in the exported marker's opaque interior. Do not infer
    # anything about a marker from its affine matrix or SVG coordinates.
    red = re.compile(bytes((0x57, 0x42, 0xFF, 0xFF)))
    locations = {}
    for i, raw in render.frames(page, svg, data['w'], data['h'], 1, range(len(expected) - 1)):
        occupied = [m.start() // 4 for m in red.finditer(raw) if m.start() % 4 == 0]
        assert 170 < len(occupied) < 300, (i, len(occupied))
        x = sum(p % data['w'] for p in occupied) / len(occupied) + 0.5
        y = sum(p // data['w'] for p in occupied) / len(occupied) + 0.5
        locations[i] = x, y
    errors = [math.dist(locations[i], expected[i]) for i in range(len(expected) - 1)]
    assert max(errors) < 0.65, max(errors)
    assert math.dist(locations[23], locations[24]) > 100
    assert math.dist(locations[0], locations[47]) < 0.75
    print(f'PASS ChainIK {len(locations)} rendered HTML/SVG frames; largest endpoint error '
          f'{max(errors):.3f} px, target cut on frame 24 and return toward FK on frame 47')


if __name__ == '__main__':
    main(Path(sys.argv[1]))
