#!/usr/bin/env python3
"""Test native SVG and the app's HTML JavaScript playback after an approved edit.

Run only on local StudioChatTests fixtures. Expected coordinates come from the
source brief and frame clock, never from animation keys or transform metadata.
"""
import json
import math
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Examples' / 'Cinema'))
import render

W, H = 320, 180
# Opaque interior colors in Cairo BGRA order.
INK = dict(leg='3068ffff', hand='ffe141ff', other='51cbf1ff')


def measure(raw, state, index):
    assert len(raw) == W * H * 4
    # Left foot advances 40 pixels by F20. With Auto Freeze the hand waits
    # until F20, then rises 60 px by F40. Only hold pauses it during F24..33.
    frame = 24 if state == 'hold' and 24 <= index <= 33 else index
    rise = 1.5 * min(frame, 40) if state == 'off' else 3 * min(20, max(0, frame - 20))
    expected = dict(leg=(70 + 2 * min(index, 20), 136), hand=(213, 106 - rise), other=(280, 55))
    positions = {}
    for part, color in INK.items():
        mask = re.escape(bytes.fromhex(color))
        pixels = [m.start() // 4 for m in re.finditer(mask, raw) if m.start() % 4 == 0]
        assert 235 < len(pixels) < 341, (state, index, part, len(pixels))
        x = sum(k % W for k in pixels) / len(pixels) + .5
        y = sum(k // W for k in pixels) / len(pixels) + .5
        positions[part] = x, y
    errors = [math.dist(pos, expected[part]) for part, pos in positions.items()]
    assert max(errors) < .35, (state, index, expected, positions)
    return positions, max(errors)


def raster_svg(file, index):
    # Use the same librsvg decoder without any pose override. render.frame
    # requires a camera node, so wrap the opaque exported document in an
    # identity viewport; no element inside the original file is changed.
    source = ET.fromstring(file.read_bytes())
    assert not any(e.tag.endswith('script') for e in source.iter())
    wrapped = ET.fromstring('<svg xmlns="http://www.w3.org/2000/svg" width="320" height="180"><g id="cam"/></svg>')
    wrapped[0].append(source)
    render.setup(ET.tostring(wrapped), W, H)
    return render.frame(json.dumps([index, {}]))[1]


def main(root):
    largest = 0
    samples = {}
    for state in ('off', 'on', 'hold'):
        assert (root / (state + '.animuse-pack')).stat().st_size > 150
        receipt = (root / (state + '.receipt.json')).read_text()
        json.loads(receipt)
        assert ('pose_hold' if state == 'hold' else 'pose_key') in receipt
        page = root / (state + '.html')
        _, svg, data = render.extract(page)
        assert (data['w'], data['h'], data['n']) == (W, H, 49)
        for i, html_raw in render.frames(page, svg, W, H, 1, range(48)):
            assert 0 <= i < 48 and (state, i) not in samples
            html, he = measure(html_raw, state, i)
            static, se = measure(raster_svg(root / f'{state}-{i}.svg', i), state, i)
            assert max(math.dist(html[k], static[k]) for k in INK) < .35
            largest = max(largest, he, se)
            samples[state, i] = html['hand'][1]
    assert len(samples) == 3 * 48
    assert samples['on', 20] - samples['off', 20] > 29
    assert samples['hold', 33] - samples['on', 33] > 26
    assert samples['hold', 34] == samples['on', 34]
    print('PASS T05 pixels: 144 HTML/JS + 144 standalone SVG decoded; '
          f'864 marker centroids, max error {largest:.4f} px; F20 hand Y off/on '
          f'{samples["off",20]:.2f}/{samples["on",20]:.2f}, '
          f'F33/F34 hold Y {samples["hold",33]:.2f}/{samples["hold",34]:.2f}.')


if __name__ == '__main__':
    if not __debug__:
        raise RuntimeError("Assertions are required.")
    main(Path(sys.argv[1]))
