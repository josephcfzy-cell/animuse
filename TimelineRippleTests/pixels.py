"""Independent checks against the delivered runtime and signed PCM, not pose metadata."""
import base64, hashlib, io, json, re, sys, wave, zipfile
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Examples' / 'Cinema'))
import render

folder = Path(sys.argv[1])
clips, stereo, frames = {}, {}, {}
for name, number in [('Before', 24), ('Insert', 30), ('Delete', 18)]:
    html = folder / (name + '.html')
    page, svg, info = render.extract(html)
    assert (info['w'], info['h'],info['fps'],info['n']) == (360,144,12,number+1)
    audio = base64.b64decode(re.search(r'src="data:audio/wav;base64,([^"]+)"',page).group(1), validate=True)
    with zipfile.ZipFile(folder / (name+'.animuse-pack')) as pack:
        assert audio == pack.read('audio/'+name+'.wav') == (folder / (name+'.wav')).read_bytes()
        assert pack.read('mixer/source.wav') == (folder/'source.wav').read_bytes()
        clips[name] = json.loads(pack.read('project.json'))['audioArrangement']['clips']
    with wave.open(io.BytesIO(audio), 'rb') as snd:
        assert (snd.getframerate(),snd.getnchannels(),snd.getsampwidth(),snd.getnframes()) == (48000,2,2,number*4000)
        stereo[name] = snd.readframes(snd.getnframes())
    frames[name] = dict(render.frames(html,svg,360,144,1,list(range(number))))
    assert len(frames[name]) == number
assert list(map(lambda n: len(clips[n]), ('Before','Insert','Delete'))) == [2,3,3]
before = stereo['Before']
assert any(before[:192000]) and any(before[288000:])
assert stereo['Insert'] == before[:192000] + bytes(96000) + before[192000:]
assert stereo['Delete'] == before[:192000] + before[288000:]
assert len(set(frames['Before'].values())) >= 21
for name in ('Insert','Delete'):
    for index, pixels in frames[name].items():
        source = index if index < 12 else max(index-6,12) if name == 'Insert' else index+6
        reference = frames['Before'][source]
        assert pixels == reference, (name,index,source,sum(x!=y for x,y in zip(pixels, reference)))
print('PASS 72 real HTML/SVG runtime raster frames including 48 pixel-exact remaps and 288000 stereo sample frames; mix, source and pack WAVs byte-checked.')
