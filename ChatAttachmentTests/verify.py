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

if __name__ == '__main__':
    verify(Path(sys.argv[1]))
