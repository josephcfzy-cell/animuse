"""Compare independent librsvg playback with original RGB and stereo PCM fixtures."""
import io
import json
import sys
import wave
from pathlib import Path
import zipfile
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
import render

def verify(root):
    html = root/'Chat.html'
    page, svg, data = render.extract(html)
    assert 'secret-hero' not in page and 'private-video' not in page
    assert data['n'] >= 144, data['n']
    project = json.loads((root/"Chat.json").read_bytes())
    cuts = [round(marker["time"] * 24) for marker in project["markers"]]
    assert cuts == [0, 41, 68, 109], cuts
    cut = cuts[2]
    yellow = []
    red = []
    for index, raw in render.frames(html, svg, 320, 180, 1, [0, 34, cut-1, cut, cut+7, cut+17, 110, 143]):
        frame = np.frombuffer(raw, dtype=np.uint8).reshape((180, 320, 4)).astype('int16')
        b, g, r, a = frame.transpose(2, 0, 1)
        pink = (r > 215) & (g < 90) & (b > 75) & (b < 150)
        red.append(int(pink.sum()))
        assert pink.sum() > 25, (index, 'missing source actor', pink.sum())
        if index < cut:
            dominant = (r < 35) & (g < 75) & (b > 95)
        else:
            dominant = (r < 59) & (g > 107) & (b < 122)
            marker = (r > 200) & (g > 140) & (b < 65)
            if marker.any():
                yellow.append(round(np.where(marker)[1].mean()))
        assert dominant.mean() > .3, (index, 'wrong source plate', dominant.mean())
    assert len(yellow) >= 2 and max(yellow)-min(yellow) > 20, ('movie did not move', yellow)
    with zipfile.ZipFile(root/'Chat.animuse-pack') as pack:
        assert pack.testzip() is None
        audio = [n for n in pack.namelist() if n.startswith('audio/')]
        sources = [n for n in pack.namelist() if n.startswith('mixer/')]
        assert len(audio) == len(sources) == 1
        assert pack.read(sources[0]) == (root/'original.wav').read_bytes()
        def pcm(file):
            with wave.open(file, 'rb') as f:
                assert f.getframerate() == 48000 and f.getnchannels() == f.getsampwidth() == 2
                return np.frombuffer(f.readframes(f.getnframes()), dtype='<i2').astype('int32')
        reference = pcm(str(root/'original.wav'))
        actual = pcm(io.BytesIO(pack.read(audio[0])))
        assert len(actual) == 6*48000*2
        error = np.max(np.abs(actual[:len(reference)]-reference))
        assert error <= 2 and np.max(np.abs(actual[len(reference):])) == 0, error
    print('Independent playback: 8 HTML frames, minimum actor pixels', min(red),
          'moving marker centroids', yellow, 'stereo sample values', len(actual), 'peak error', error)

def verify_profile(root):
    # Independent player/rasterizer on the exact editable project. The two
    # shoes have diagnostic source colors, not added geometry or markers.
    html = root/'Profile.html'
    page, svg, data = render.extract(html)
    assert 'profile.png' not in page
    assert data['n'] == 145
    samples = [8, 11, 15, 19, 22, 25, 30, 34, 38]
    counts, floor, lifts = [], [], []
    for index, raw in render.frames(html, svg, 480, 270, 1, samples):
        crop = np.frombuffer(raw, dtype=np.uint8).reshape((270, 480, 4))[180:226, 88:202].astype('int16')
        b, g, r, a = crop.transpose(2, 0, 1)
        cyan = (r < 95) & (g > 180) & (b > 177) & (np.abs(g-b) < 20)
        gold = (r > 220) & (g > 166) & (g < 235) & (b < 100)
        cy, _ = np.where(cyan)
        go, _ = np.where(gold)
        assert len(cy) > 14 and len(go) > 14, (index, 'real source shoe texels missing', len(cy), len(go))
        counts.extend([len(cy),len(go)])
        floor.append(max(cy.max(),go.max())+180)
        lifts.append(float(np.median(cy)-np.median(go)))
    assert max(floor)-min(floor) <= 8 and min(floor) >= 209 and max(floor) <= 225, floor
    assert min(lifts) < -1 and max(lifts) > 1, ('non-alternating visible shoe swing', lifts)
    print('Independent profile:', len(samples), 'HTML frames; minimum real shoe texels', min(counts),
          'floor rows', (min(floor),max(floor)), 'opposed lift range', (round(min(lifts),2),round(max(lifts),2)))


if __name__ == '__main__':
    root = Path(sys.argv[1])
    verify(root)
    if (root/'Profile.html').exists():
        verify_profile(root)
