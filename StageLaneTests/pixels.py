"""Check *rendered* geometry, sampled video, timing and published stereo PCM."""
from pathlib import Path
import base64, io, json, re, struct, sys, wave, zipfile
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Examples' / 'Cinema'))
import render

folder = Path(sys.argv[1])
html = folder / "Five-Lanes.html"
page, svg, info = render.extract(html)
assert (info['w'], info['h'], info['fps'], info['n']) == (360, 144, 12, 25)
audio = base64.b64decode(re.search(r'src="data:audio/wav;base64,([^"]+)"', page).group(1), validate=True)
with zipfile.ZipFile(folder / "Five-Lanes.animuse-pack") as archive:
    doc = json.loads(archive.read("project.json"))
    assert audio == archive.read('audio/mix.wav')
    assert archive.read('mixer/tone.wav') == (folder / "tone.wav").read_bytes()
    assert {next(iter(l['stageLane'])) for l in doc['layers'] if 'stageLane' in l} == {'audio', 'mesh', 'note', 'video', 'bone'}
with wave.open(io.BytesIO(audio), 'rb') as stream:
    assert (stream.getframerate(), stream.getnchannels(), stream.getnframes()) == (48000, 2, 96000)
    pcm = struct.unpack('<192000h', stream.readframes(96000))
    assert not any(pcm[:48000]) and not any(pcm[144000:168000])
    assert 12000 < max(pcm[48000:144000]) < 15000
    assert 4400 < max(pcm[168000:]) < 4800

colors = [(38,83,168,255), (223,78,104,255), (107,217,166,255), (255,211,97,255)]
def sample(pixels,x,y):
    i = 4 * (y*360+x)
    b,g,r,a = pixels[i:i+4]
    return r,g,b,a

shots = {}
for frame, pixels in render.frames(html, svg, 360, 144, 1, list(range(24))):
    enabled = 3 <= frame < 21
    assert sample(pixels,43,20) == (254,205,80,255), ('witness', frame, sample(pixels,43,20))
    assert sample(pixels,43,72) == ((240,120,82,255) if 6 <= frame < 18 else (0,0,0,0)), ('rig',frame)
    expected = colors[(1 + (frame-3)*2//3) % 4] if enabled else (0,0,0,0)
    assert sample(pixels,300,72) == expected, ('reel', frame, sample(pixels,300,72), expected)
    assert sample(pixels,180,72)[3] == (255 if enabled else 0), ('mesh', frame, sample(pixels,180,72))
    if enabled:
        key = (frame-3)//2 % 4
        crop = b''.join(pixels[(y*360+125)*4:(y*360+235)*4] for y in range(12,132))
        assert shots.setdefault(key,crop) == crop, ('loop',frame)
assert len(set(shots.values())) == 4, "mesh did not rotate"
print('PASS stereo PCM/pack identity, 24 HTML runtime raster frames: gated skeleton, video speed/offset/wrap and four mesh views.')

