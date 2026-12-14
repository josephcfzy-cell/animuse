#!/usr/bin/env python3
"""Cross-check the reopened point-track project against Animuse's HTML/SVG renderer.

Trusted local fixture only. Requires Examples/Cinema/render.py's dependencies,
NumPy and Pillow. CLOTH_MOVIE=1 also encodes and decodes one reference MP4.
"""
import base64
import hashlib
import io
import json
import os
from pathlib import Path
import re
import sys
import wave
import zipfile

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Examples' / 'Cinema'))
import render


def rgb(bgra):
    return np.frombuffer(bgra, dtype=np.uint8).reshape(360, 640, 4)[:, :, 2::-1].astype(np.int16)


def initial(html):
    _, svg, _ = render.extract(html)
    (first,) = render.frames(html, svg, 640, 360, 1, [0])
    return rgb(first[1])


def verify(root):
    html = root / 'Moonrise.html'
    page, svg, data = render.extract(html)
    assert (data['w'], data['h'], data['n'], data['fps']) == (640, 360, 97, 24)
    with zipfile.ZipFile(root / 'Moonrise.animuse-pack') as z:
        assert z.testzip() is None
        p = json.loads(z.read('project.json'))
        wav = z.read('audio/' + p['audio']['fileName'])
    assert wav == (root / 'Moonrise.wav').read_bytes()
    assert wav == base64.b64decode(re.search(r'src="data:audio/wav;base64,([^"]+)"', page).group(1), validate=True)
    assert len(p['audioArrangement']['clips']) == 5
    with wave.open(io.BytesIO(wav)) as handle:
        assert (handle.getnchannels(), handle.getframerate(), handle.getnframes(), handle.getsampwidth()) == (2, 48000, 192000, 2)
        pcm = np.frombuffer(handle.readframes(192000), '<i2').astype(float).reshape(-1, 2) / 32768
    peak = abs(pcm).max()
    assert 0.03 < peak < 1 and np.min(np.sqrt((pcm.reshape(4, 48000, 2)**2).mean(axis=1))) > 0.005
    assert not np.array_equal(pcm[:, 0], pcm[:, 1])
    track = p['layers'][-1]['pointAnimation']
    assert track['clothLayout'] == dict(columns=6, rows=4, seam=3, pins=[0, 6])
    keys = track['keys']
    assert len(keys) == 96
    plate = initial(root / 'Plate.html')
    original = initial(root / 'Moonrise-Before.html')
    signatures, revealed, errors = set(), [], []
    gaps = 0
    for f, pixels in render.frames(html, svg, 640, 360, 1, range(96)):
        assert f == len(errors) and abs(keys[f]['time']*24 - f) < 1e-7
        im = rgb(pixels)
        signatures.add(hashlib.sha256(pixels).digest())
        if f == 0:
            first_error = np.abs(im - original).mean()
            assert first_error < 0.20, first_error
        shown = np.abs(im - plate).sum(axis=2) > 10
        if not shown[145, 320]:
            revealed.append(f)
        # Independent coverage: sum the signed areas of exactly the base material
        # triangles from the stored point keys. No HTML parsing for expected area.
        q = np.array([(v['x'], v['y']) for v in keys[f]['positions'][:144]])
        tri = q.reshape(48, 3, 2)
        a, b = tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]
        area = (a[:, 0]*b[:, 1] - a[:, 1]*b[:, 0]) / 2
        assert area.min() > 0
        error = abs(shown.sum()/area.sum() - 1)
        errors.append(error)
        assert error < 0.025, (f, error)
        x, y = tri.mean(axis=1).astype(int).T
        assert shown[y, x].all(), ('lost a face', f)
        # Sample through the opening between the edges of the duplicated seam
        # at mid-height of each cell, away from the antialiased contour.
        for row in range(4):
            k = row * 36
            left = (q[k+13] + q[k+16]) / 2
            right = (q[k+18] + q[k+20]) / 2
            if f <= 17:
                assert np.array_equal(left, right)
            if right[0] - left[0] > 8:
                x, y = ((left + right) / 2).astype(int)
                assert not shown[y, x], ('bridged seam', f, x, y)
                gaps += 1
    assert len(signatures) == 96 and len(errors) == 96 and gaps > 150
    assert revealed[0] > 17 and len(revealed) >= 60 and revealed[-1] == 95
    print(f'PASS Moonrise: {len(signatures)} distinct frames, {48*len(errors)} face samples, '
          f'{gaps} transparent seam probes, max area error {max(errors):.3%}, '
          f'first-frame mean RGB delta {first_error:.4f}/255, moon exposed {len(revealed)} frames; '
          f'5 stems, stereo peak {peak:.3f}')
    render.board(html, svg, data, root / 'Moonrise.png', 1, [0, 23, 34, 50, 73, 95])
    if os.getenv('CLOTH_MOVIE') == '1':
        render.movie(html, svg, page, data, root / 'Moonrise.mp4', 1, seconds=4,
                     cuts=(0, 17/24, 51/24), stem='Moonrise', title='绯幕 · 月出', dimensions=(640, 360))


if __name__ == '__main__':
    if not __debug__:
        raise SystemExit('Run without python -O: acceptance uses assertions.')
    verify(Path(sys.argv[1]).resolve())
